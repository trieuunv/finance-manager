import { createHash } from 'node:crypto';
import { DateTime } from 'luxon';
import { NotificationCategory, NotificationSettings, NotificationReminder, DebtLoan, RecurringTransaction } from '@prisma/client';
import { afterQuietHours, occurrenceDates, ReminderFrequency, wallTime } from './notification-time';

export const reminderBody = 'Mở Finance Manager để xem chi tiết lời nhắc của bạn.';
const titles: Record<NotificationCategory, string> = { ENTRY: 'Nhắc ghi chép thu chi', BILL: 'Nhắc hóa đơn / đăng ký', DEBT: 'Khoản nợ / cho vay sắp đến hạn', RECURRING: 'Giao dịch định kỳ sắp đến hạn', BUDGET: 'Cảnh báo ngân sách' };
export const eventKey = (value: string) => createHash('sha256').update(value).digest('hex');
export const localNotificationId = (key: string) => Buffer.from(key, 'hex').readUInt32BE(0) & 0x7fffffff;
export interface PlannedEvent {
  eventKey: string; userId: string; category: NotificationCategory; sourceId: string | null;
  sourceRevision: number; scheduledFor: Date; deliverAt: Date; title: string; body: string;
}
export function categoryEnabled(settings: NotificationSettings, category: NotificationCategory) {
  return settings.enabled && ({ ENTRY: settings.entryEnabled, BILL: settings.billsEnabled, DEBT: settings.debtsEnabled, RECURRING: settings.recurringEnabled, BUDGET: settings.budgetEnabled })[category];
}

export function planEvents(settings: NotificationSettings, reminders: NotificationReminder[], debts: DebtLoan[], recurring: RecurringTransaction[], transactionDays: Set<string>, now: Date, days = 30): PlannedEvent[] {
  if (!settings.enabled) return [];
  const localNow = DateTime.fromJSDate(now, { zone: settings.timeZone });
  const from = localNow.minus({ days: 1 }).startOf('day');
  const until = localNow.plus({ days });
  const lowerBound = Math.max(now.getTime() - 86400000, settings.updatedAt.getTime());
  const result: PlannedEvent[] = [];
  const add = (category: NotificationCategory, id: string | null, revision: number, when: Date, key: string, createdAt?: Date) => {
    if (!categoryEnabled(settings, category) || when.getTime() < Math.max(lowerBound, createdAt?.getTime() ?? 0) || when > until.toJSDate()) return;
    result.push({ eventKey: eventKey(`${settings.userId}:${category}:${id ?? 'daily'}:${key}`), userId: settings.userId, category, sourceId: id, sourceRevision: revision, scheduledFor: when, deliverAt: afterQuietHours(when, settings), title: titles[category], body: reminderBody });
  };
  if (settings.entryEnabled) {
    for (const date of occurrenceDates(from.toISODate()!, 'DAILY', from, until)) {
      if (!transactionDays.has(date)) add('ENTRY', null, 0, wallTime(date, settings.entryMinute, settings.timeZone).toJSDate(), date);
    }
  }
  for (const reminder of reminders) {
    if (!reminder.enabled || reminder.deletedAt) continue;
    for (const date of occurrenceDates(reminder.startDate, reminder.frequency as ReminderFrequency, from, until)) {
      add('BILL', reminder.id, reminder.revision, wallTime(date, reminder.minute, settings.timeZone).toJSDate(), `${date}:${reminder.minute}`, reminder.createdAt);
    }
  }
  for (const debt of debts) {
    if (debt.status !== 'ACTIVE' || Number(debt.remainingAmount) <= 0 || !debt.dueDate) continue;
    const date = DateTime.fromJSDate(debt.dueDate, { zone: settings.timeZone }).toISODate()!;
    add('DEBT', debt.id, 0, wallTime(date, 9 * 60, settings.timeZone).toJSDate(), debt.dueDate.toISOString(), debt.createdAt);
  }
  for (const item of recurring) {
    if (!item.isActive || (item.endDate && item.nextExecutionDate > item.endDate)) continue;
    // Notify one hour before the already-existing execution, without creating or booking any transaction.
    add('RECURRING', item.id, 0, new Date(item.nextExecutionDate.getTime() - 3600000), item.nextExecutionDate.toISOString(), item.createdAt);
  }
  return result.sort((a, b) => a.deliverAt.getTime() - b.deliverAt.getTime() || a.eventKey.localeCompare(b.eventKey));
}
