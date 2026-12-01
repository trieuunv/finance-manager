import { BadRequestException, ConflictException, GoneException, Injectable, NotFoundException } from '@nestjs/common';
import { DateTime } from 'luxon';
import { NotificationCategory, NotificationSettings, Prisma } from '@prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { CreateReminderDto, LocalCoverageDto, NotificationDeviceDto, NotificationSettingsDto, UpdateReminderDto } from './dto/notification.dto';
import { afterQuietHours, validZone, wallTime } from './notification-time';
import { categoryEnabled, eventKey, localNotificationId, planEvents, PlannedEvent, reminderBody } from './notification-planner';

export const notificationDeviceSelect = { id: true, installationId: true, platform: true, permission: true, enabled: true, lastSeenAt: true } as const;
type BudgetSummary = { id: string; month: number; year: number; percentage: number; notifyAt80: boolean; notifyAt100: boolean };

@Injectable()
export class NotificationsService {
  constructor(readonly prisma: PrismaService) {}

  getSettings(userId: string) { return this.prisma.notificationSettings.upsert({ where: { userId }, create: { userId }, update: {} }); }

  async updateSettings(userId: string, dto: NotificationSettingsDto) {
    if (Object.values(dto).some(value => value === null)) throw new BadRequestException('Cài đặt không được để null');
    const previous = await this.getSettings(userId);
    const { revision, ...data } = dto;
    const next = { ...previous, ...data };
    if (!validZone(next.timeZone)) throw new BadRequestException('Múi giờ IANA không hợp lệ');
    if (next.quietEnabled && next.quietStart === next.quietEnd) throw new BadRequestException('Giờ bắt đầu và kết thúc yên lặng phải khác nhau');
    await this.prisma.$transaction(async tx => {
      const changed = await tx.notificationSettings.updateMany({ where: { userId, revision }, data: { ...data, revision: { increment: 1 } } });
      if (!changed.count) throw new ConflictException('Cài đặt đã thay đổi trên thiết bị khác. Vui lòng tải lại');
      await tx.notificationDevice.updateMany({ where: { userId }, data: { localEventKeys: [], planRevision: -1 } });
      await tx.notificationEvent.updateMany({ where: { userId, deliverAt: { gt: new Date() } }, data: { cancelledAt: new Date() } });
    });
    return this.getSettings(userId);
  }

  async reminders(userId: string) {
    const data = await this.prisma.notificationReminder.findMany({ where: { userId, deletedAt: null }, orderBy: [{ startDate: 'asc' }, { minute: 'asc' }] });
    return data.map(item => ({ ...item, amount: item.amount === null ? null : Number(item.amount) }));
  }

  private async validateReminderDate(userId: string, value: { frequency: string; startDate: string; minute: number }) {
    const settings = await this.getSettings(userId);
    if (!DateTime.fromISO(value.startDate, { zone: settings.timeZone }).isValid) throw new BadRequestException('Ngày không hợp lệ');
    if (value.frequency === 'ONCE' && wallTime(value.startDate, value.minute, settings.timeZone).toMillis() <= Date.now()) throw new BadRequestException('Thời điểm nhắc một lần phải ở tương lai');
  }

  async createReminder(userId: string, dto: CreateReminderDto) {
    const existing = await this.prisma.notificationReminder.findUnique({ where: { id: dto.id } });
    if (existing) {
      if (existing.userId !== userId || existing.deletedAt) throw new NotFoundException('Không tìm thấy lời nhắc');
      return { ...existing, amount: existing.amount === null ? null : Number(existing.amount) };
    }
    if (!dto.title.trim()) throw new BadRequestException('Tên lời nhắc không được để trống');
    if (await this.prisma.notificationReminder.count({ where: { userId, deletedAt: null } }) >= 100) throw new BadRequestException('Tối đa 100 lời nhắc đang lưu');
    await this.validateReminderDate(userId, dto);
    try {
      const result = await this.prisma.notificationReminder.create({ data: { ...dto, title: dto.title.trim(), userId } });
      return { ...result, amount: result.amount === null ? null : Number(result.amount) };
    } catch (error) {
      if ((error as { code?: string }).code === 'P2002') return this.createReminder(userId, dto);
      throw error;
    }
  }

  async updateReminder(userId: string, id: string, dto: UpdateReminderDto) {
    const old = await this.prisma.notificationReminder.findFirst({ where: { id, userId, deletedAt: null } });
    if (!old) throw new NotFoundException('Không tìm thấy lời nhắc');
    const { revision, ...data } = dto;
    if (data.title !== undefined && !data.title?.trim()) throw new BadRequestException('Tên lời nhắc không được để trống');
    if (Object.entries(data).some(([key, value]) => key !== 'amount' && value === null)) throw new BadRequestException('Lịch nhắc không hợp lệ');
    await this.validateReminderDate(userId, { ...old, ...data });
    await this.prisma.$transaction(async tx => {
      const changed = await tx.notificationReminder.updateMany({ where: { id, userId, revision, deletedAt: null }, data: { ...data, ...(data.title ? { title: data.title.trim() } : {}), revision: { increment: 1 } } });
      if (!changed.count) throw new ConflictException('Lời nhắc đã được sửa. Vui lòng tải lại');
      await tx.notificationEvent.updateMany({ where: { userId, category: 'BILL', sourceId: id, deliverAt: { gt: new Date() } }, data: { cancelledAt: new Date() } });
      await tx.notificationDevice.updateMany({ where: { userId }, data: { localEventKeys: [], planRevision: -1 } });
    });
    return { success: true };
  }

  async removeReminder(userId: string, id: string) {
    await this.prisma.$transaction(async tx => {
      const changed = await tx.notificationReminder.updateMany({ where: { id, userId, deletedAt: null }, data: { deletedAt: new Date(), enabled: false, revision: { increment: 1 } } });
      if (!changed.count) throw new NotFoundException('Không tìm thấy lời nhắc');
      await tx.notificationEvent.updateMany({ where: { userId, category: 'BILL', sourceId: id, deliverAt: { gt: new Date() } }, data: { cancelledAt: new Date() } });
      await tx.notificationDevice.updateMany({ where: { userId }, data: { localEventKeys: [], planRevision: -1 } });
    });
    return { success: true };
  }

  async candidates(userId: string, now: Date, days = 30) {
    const settings = await this.getSettings(userId);
    if (!settings.enabled) return { settings, events: [] as PlannedEvent[] };
    const range = { gte: new Date(now.getTime() - 2 * 86400000), lte: new Date(now.getTime() + (days + 1) * 86400000) };
    const [reminders, debts, recurring, transactions] = await Promise.all([
      this.prisma.notificationReminder.findMany({ where: { userId, enabled: true, deletedAt: null }, take: 100 }),
      this.prisma.debtLoan.findMany({ where: { userId, status: 'ACTIVE', remainingAmount: { gt: 0 }, dueDate: range } }),
      this.prisma.recurringTransaction.findMany({ where: { userId, isActive: true, nextExecutionDate: range } }),
      settings.entryEnabled ? this.prisma.transaction.findMany({ where: { userId, transactionDate: range }, select: { transactionDate: true } }) : Promise.resolve([]),
    ]);
    const daysWithEntries = new Set(transactions.map(row => DateTime.fromJSDate(row.transactionDate, { zone: settings.timeZone }).toISODate()!));
    return { settings, events: planEvents(settings, reminders, debts, recurring, daysWithEntries, now, days) };
  }

  async persist(events: PlannedEvent[]) {
    if (!events.length) return;
    await this.prisma.notificationEvent.createMany({ data: events, skipDuplicates: true });
    // A settings/source edit may move an unsent occurrence while its business key remains unchanged.
    await this.prisma.$transaction(events.map(event => this.prisma.notificationEvent.updateMany({ where: { eventKey: event.eventKey, readAt: null }, data: { deliverAt: event.deliverAt, sourceRevision: event.sourceRevision, cancelledAt: null } })));
  }

  async getPlan(userId: string, now = new Date()) {
    const { settings, events } = await this.candidates(userId, now);
    const upcoming = events.filter(event => event.deliverAt > now).slice(0, 128);
    const read = await this.prisma.notificationEvent.findMany({ where: { userId, eventKey: { in: upcoming.map(event => event.eventKey) }, readAt: { not: null } }, select: { eventKey: true } });
    const seen = new Set(read.map(event => event.eventKey));
    const selected = upcoming.filter(event => !seen.has(event.eventKey)).slice(0, 48);
    await this.persist(selected);
    // Resolve the very unlikely integer ID collision deterministically within the OS pending limit.
    const ids = new Set<number>();
    return { revision: settings.revision, timeZone: settings.timeZone, generatedAt: now, horizonDays: 30, items: selected.map(event => {
      let id = localNotificationId(event.eventKey);
      while (ids.has(id)) id = (id + 1) & 0x7fffffff;
      ids.add(id);
      return { ...event, localId: id };
    }) };
  }

  async budgetEvents(userId: string, settings: NotificationSettings, now: Date) {
    if (!categoryEnabled(settings, 'BUDGET')) return new Set<string>();
    const local = DateTime.fromJSDate(now, { zone: settings.timeZone });
    const budgets = await this.prisma.budget.findMany({ where: { userId, month: local.month, year: local.year }, select: { id: true, categoryId: true, limitAmount: true, notifyAt80: true, notifyAt100: true } });
    const start = local.startOf('month').toJSDate();
    const nextMonth = local.plus({ months: 1 }).startOf('month').toJSDate();
    const rows: BudgetSummary[] = await Promise.all(budgets.map(async budget => {
      const aggregate = await this.prisma.transaction.aggregate({ where: { userId, categoryId: budget.categoryId, type: 'EXPENSE', transactionDate: { gte: start, lt: nextMonth } }, _sum: { amount: true } });
      const limit = Number(budget.limitAmount);
      const spent = Number(aggregate._sum.amount ?? 0);
      return { id: budget.id, month: local.month, year: local.year, notifyAt80: budget.notifyAt80, notifyAt100: budget.notifyAt100, percentage: limit > 0 ? Math.round((spent / limit) * 10000) / 100 : 0 };
    }));
    const events: PlannedEvent[] = [];
    for (const budget of rows) {
      const threshold = budget.percentage >= 100 && budget.notifyAt100 ? 100 : budget.percentage >= 80 && budget.notifyAt80 ? 80 : 0;
      if (!threshold) continue;
      const prefix = `${userId}:BUDGET:${budget.id}:${budget.year}-${budget.month}`;
      if (threshold === 80 && await this.prisma.notificationEvent.findUnique({ where: { eventKey: eventKey(`${prefix}:100`) }, select: { id: true } })) continue;
      events.push({ userId, category: 'BUDGET', sourceId: budget.id, sourceRevision: threshold, eventKey: eventKey(`${prefix}:${threshold}`), scheduledFor: now, deliverAt: afterQuietHours(now, settings), title: `Ngân sách đã chạm mốc ${threshold}%`, body: reminderBody });
    }
    // Do not move a quiet-hour event forward on each poll, or recreate an already-issued threshold.
    if (events.length) await this.prisma.notificationEvent.createMany({ data: events, skipDuplicates: true });
    return new Set(events.map(event => event.eventKey));
  }

  async syncUser(userId: string, now = new Date()) {
    const { settings, events } = await this.candidates(userId, now, 1);
    await this.persist(events.filter(event => event.scheduledFor <= now && event.deliverAt >= new Date(now.getTime() - 86400000)));
    const budgetKeys = await this.budgetEvents(userId, settings, now);
    return { settings, eligibleKeys: new Set([...events.map(event => event.eventKey), ...budgetKeys]) };
  }

  async inbox(userId: string, cursor?: string) {
    const context = await this.syncUser(userId);
    const where: Prisma.NotificationEventWhereInput = { userId, scheduledFor: { lte: new Date() }, cancelledAt: null };
    const [items, unreadCount] = await Promise.all([
      this.prisma.notificationEvent.findMany({ where, orderBy: [{ scheduledFor: 'desc' }, { id: 'desc' }], take: 50, ...(cursor ? { cursor: { id: cursor }, skip: 1 } : {}) }),
      this.prisma.notificationEvent.count({ where: { ...where, readAt: null } }),
    ]);
    return { items: items.map(item => ({ ...item, localId: localNotificationId(item.eventKey), canNotify: context.eligibleKeys.has(item.eventKey) && categoryEnabled(context.settings, item.category) })), unreadCount, nextCursor: items.length === 50 ? items[items.length - 1].id : null };
  }

  async claimDisplay(userId: string, sessionId: string, installationId: string, key: string) {
    const now = new Date();
    const context = await this.syncUser(userId, now);
    if (!context.eligibleKeys.has(key)) return { claimed: false };
    const [event, device] = await Promise.all([
      this.prisma.notificationEvent.findFirst({ where: { userId, eventKey: key, cancelledAt: null, readAt: null, deliverAt: { lte: now } } }),
      this.prisma.notificationDevice.findFirst({ where: { userId, sessionId, installationId, enabled: true, permission: { in: ['granted', 'provisional'] } } }),
    ]);
    if (!event || !device) return { claimed: false };
    const created = await this.prisma.notificationDelivery.createMany({ data: [{ eventId: event.id, deviceId: device.id, status: 'DISPLAYED' }], skipDuplicates: true });
    if (created.count) return { claimed: true };
    const claimed = await this.prisma.notificationDelivery.updateMany({ where: { eventId: event.id, deviceId: device.id, status: 'PENDING' }, data: { status: 'DISPLAYED' } });
    return { claimed: claimed.count === 1 };
  }

  async readAll(userId: string) {
    await this.prisma.notificationEvent.updateMany({ where: { userId, scheduledFor: { lte: new Date() }, readAt: null }, data: { readAt: new Date() } });
    return { success: true };
  }

  async registerDevice(userId: string, sessionId: string, dto: NotificationDeviceDto) {
    const token = ['granted', 'provisional'].includes(dto.permission) ? dto.token ?? null : null;
    try {
      if (token) await this.prisma.notificationDevice.updateMany({ where: { token, userId: { not: userId } }, data: { enabled: false, token: null, localEventKeys: [], planRevision: -1 } });
      return await this.prisma.notificationDevice.upsert({ where: { userId_installationId: { userId, installationId: dto.installationId } },
        create: { userId, sessionId, installationId: dto.installationId, platform: dto.platform, permission: dto.permission, token },
        update: { sessionId, platform: dto.platform, permission: dto.permission, token, enabled: true, lastSeenAt: new Date() }, select: notificationDeviceSelect });
    } catch (error) {
      if ((error as { code?: string }).code === 'P2002') throw new ConflictException('Push token đã thuộc một phiên khác. Vui lòng đăng ký lại token trên thiết bị');
      throw error;
    }
  }

  async disableDevice(userId: string, installationId: string) {
    await this.prisma.notificationDevice.updateMany({ where: { userId, installationId }, data: { enabled: false, token: null, localEventKeys: [] } });
    return { success: true };
  }

  async acknowledgeCoverage(userId: string, sessionId: string, dto: LocalCoverageDto) {
    if (dto.eventKeys.length > 48) throw new BadRequestException('Lịch local vượt giới hạn');
    const plan = await this.getPlan(userId);
    if (plan.revision !== dto.revision) throw new ConflictException('Cài đặt đã đổi. Cần đồng bộ lại lịch nhắc');
    const keys = new Set(plan.items.map(item => item.eventKey));
    if (dto.eventKeys.some(key => !keys.has(key))) throw new BadRequestException('Lịch không thuộc kế hoạch hiện tại');
    const changed = await this.prisma.notificationDevice.updateMany({ where: { userId, sessionId, installationId: dto.installationId, enabled: true, permission: { in: ['granted', 'provisional'] } }, data: { localEventKeys: [...new Set(dto.eventKeys)], planRevision: dto.revision, lastSeenAt: new Date() } });
    if (!changed.count) throw new NotFoundException('Thiết bị chưa có quyền thông báo');
    return { success: true };
  }

  async open(userId: string, key: string) {
    const event = await this.prisma.notificationEvent.findFirst({ where: { userId, eventKey: key } });
    if (!event) throw new NotFoundException('Không tìm thấy thông báo');
    if (event.cancelledAt) throw new GoneException('Lời nhắc này đã thay đổi hoặc ngừng nhắc');
    const id = event.sourceId;
    let details: Record<string, unknown> | null = null;
    if (event.category === 'BILL') {
      const source = await this.prisma.notificationReminder.findFirst({ where: { id: id!, userId, deletedAt: null } });
      if (source) details = { ...source, amount: source.amount === null ? null : Number(source.amount) };
    }
    if (event.category === 'DEBT') {
      const source = await this.prisma.debtLoan.findFirst({ where: { id: id!, userId }, include: { payments: { orderBy: { paymentDate: 'desc' }, take: 30 } } });
      if (source) details = { ...source, totalAmount: Number(source.totalAmount), remainingAmount: Number(source.remainingAmount), interestRate: Number(source.interestRate), payments: source.payments.map(payment => ({ ...payment, amount: Number(payment.amount) })) };
    }
    if (event.category === 'RECURRING') {
      const source = await this.prisma.recurringTransaction.findFirst({ where: { id: id!, userId }, include: { wallet: { select: { currency: true, name: true } }, category: { select: { name: true } } } });
      if (source) details = { ...source, amount: Number(source.amount) };
    }
    if (event.category === 'BUDGET') {
      const source = await this.prisma.budget.findFirst({ where: { id: id!, userId } });
      if (source) details = { id: source.id, month: source.month, year: source.year };
    }
    if (event.category !== 'ENTRY' && !details) throw new GoneException('Dữ liệu liên quan không còn tồn tại');
    await this.prisma.notificationEvent.update({ where: { id: event.id }, data: { readAt: new Date() } });
    return { category: event.category, sourceId: id, eventKey: event.eventKey, details };
  }
}
