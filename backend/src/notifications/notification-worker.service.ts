import { Injectable, Logger } from '@nestjs/common';
import { Cron, CronExpression } from '@nestjs/schedule';
import { NotificationsService } from './notifications.service';
import { PushService } from './push.service';
import { categoryEnabled, localNotificationId } from './notification-planner';
import { MonitoringService, RunMetrics } from '../monitoring/monitoring.service';

@Injectable()
export class NotificationWorker {
  private running = false;
  private readonly logger = new Logger(NotificationWorker.name);
  constructor(private notifications: NotificationsService, private push: PushService, private monitoring: MonitoringService) {}

  @Cron(CronExpression.EVERY_MINUTE)
  async tick(now = new Date()) {
    if (this.running) return;
    this.running = true;
    const runId = await this.monitoring.start('NOTIFICATIONS');
    const metrics: RunMetrics = { processed: 0, skipped: 0, failed: 0 };
    try {
      // An ambiguous in-flight provider request is never retried: its OS notification might already exist.
      await this.notifications.prisma.notificationDelivery.updateMany({ where: { status: 'SENDING', attemptedAt: { lt: new Date(now.getTime() - 5 * 60000) } }, data: { status: 'UNKNOWN' } });
      let cursor: string | undefined;
      do {
        const users = await this.notifications.prisma.user.findMany({ select: { id: true }, orderBy: { id: 'asc' }, take: 100, ...(cursor ? { cursor: { id: cursor }, skip: 1 } : {}) });
        for (const user of users) {
          try { await this.processUser(user.id, now); metrics.processed++; }
          catch {
            metrics.failed++;
            metrics.errorCode = 'NOTIFICATION_SYNC_FAILED';
            this.logger.warn('Không thể đồng bộ một lượt thông báo; sẽ thử lại.');
          }
        }
        cursor = users.length === 100 ? users[users.length - 1].id : undefined;
      } while (cursor);
    } catch (error) {
      metrics.failed++;
      metrics.errorCode = 'NOTIFICATION_SYNC_FAILED';
      throw error;
    } finally {
      await this.monitoring.finish(runId, metrics);
      this.running = false;
    }
  }

  async processUser(userId: string, now = new Date()) {
    const prisma = this.notifications.prisma;
    const context = await this.notifications.syncUser(userId, now);
    if (!context.settings.enabled) return;
    const events = await prisma.notificationEvent.findMany({ where: { userId, readAt: null, cancelledAt: null, scheduledFor: { gte: new Date(now.getTime() - 86400000), lte: now }, deliverAt: { lte: now } }, orderBy: { deliverAt: 'asc' }, take: 200 });
    const devices = await prisma.notificationDevice.findMany({ where: { userId, enabled: true, permission: { in: ['granted', 'provisional'] }, session: { revokedAt: null, expiresAt: { gt: now } } }, include: { session: { select: { userVersion: true, user: { select: { sessionVersion: true } } } } } });
    for (const event of events) {
      if (!categoryEnabled(context.settings, event.category)) continue;
      if (!context.eligibleKeys.has(event.eventKey)) continue;
      if (event.category === 'BUDGET' && !await this.validBudget(event.userId, event.sourceId!, event.sourceRevision)) continue;
      for (const device of devices) {
        if (device.session.userVersion !== device.session.user.sessionVersion) continue;
        const local = device.planRevision === context.settings.revision && device.localEventKeys.includes(event.eventKey);
        if (!local && (!device.token || !this.push.configured)) continue;
        await prisma.notificationDelivery.createMany({ data: [{ eventId: event.id, deviceId: device.id, status: local ? 'LOCAL' : 'PENDING' }], skipDuplicates: true });
        if (local) {
          await prisma.notificationDelivery.updateMany({ where: { eventId: event.id, deviceId: device.id, status: 'PENDING' }, data: { status: 'LOCAL' } });
          continue;
        }
        const delivery = await prisma.notificationDelivery.findUniqueOrThrow({ where: { eventId_deviceId: { eventId: event.id, deviceId: device.id } } });
        const claimed = await prisma.notificationDelivery.updateMany({ where: { id: delivery.id, status: 'PENDING', nextAttemptAt: { lte: now }, attempts: { lt: 5 } }, data: { status: 'SENDING', attempts: { increment: 1 }, attemptedAt: now } });
        if (!claimed.count) continue;
        // Recheck settings/session after claiming, before the external side effect.
        const current = await this.notifications.getSettings(userId);
        const session = await prisma.authSession.findUnique({ where: { id: device.sessionId }, include: { user: { select: { sessionVersion: true } } } });
        if (!categoryEnabled(current, event.category) || current.revision !== context.settings.revision || !session || session.revokedAt || session.expiresAt <= now || session.userVersion !== session.user.sessionVersion) {
          await prisma.notificationDelivery.update({ where: { id: delivery.id }, data: { status: 'SKIPPED' } });
          continue;
        }
        const result = await this.push.send(device.token!, { eventKey: event.eventKey, userId, category: event.category, localId: localNotificationId(event.eventKey) });
        if (result === 'EXPIRED') await prisma.notificationDevice.update({ where: { id: device.id }, data: { enabled: false, token: null, localEventKeys: [] } });
        await prisma.notificationDelivery.update({ where: { id: delivery.id }, data: {
          status: result === 'RETRY' && delivery.attempts + 1 < 5 ? 'PENDING' : result,
          ...(result === 'RETRY' ? { nextAttemptAt: new Date(now.getTime() + Math.min(3600000, 60000 * 2 ** delivery.attempts)) } : {}),
        } });
      }
    }
  }

  private async validBudget(userId: string, id: string, threshold: number) {
    const budget = await this.notifications.prisma.budget.findFirst({ where: { id, userId } });
    return !!budget && (threshold === 100 ? budget.notifyAt100 : budget.notifyAt80);
  }
}
