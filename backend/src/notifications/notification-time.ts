import { DateTime, IANAZone } from 'luxon';

export interface QuietSettings { timeZone: string; quietEnabled: boolean; quietStart: number; quietEnd: number; }
export function validZone(zone: string) { return IANAZone.isValidZone(zone); }

/** Nonexistent wall times move forward by the DST gap; ambiguous times fire once, at the earlier instant. */
export function wallTime(date: string, minute: number, zone: string): DateTime {
  const time = DateTime.fromISO(date, { zone }).set({ hour: Math.floor(minute / 60), minute: minute % 60, second: 0, millisecond: 0 });
  if (!time.isValid) throw new Error('Invalid reminder date or time zone');
  return time.getPossibleOffsets().sort((a, b) => a.toMillis() - b.toMillis())[0] ?? time;
}

export function afterQuietHours(instant: Date, settings: QuietSettings): Date {
  if (!settings.quietEnabled) return instant;
  const time = DateTime.fromJSDate(instant, { zone: settings.timeZone });
  const minute = time.hour * 60 + time.minute;
  const overnight = settings.quietStart > settings.quietEnd;
  const quiet = overnight ? minute >= settings.quietStart || minute < settings.quietEnd : minute >= settings.quietStart && minute < settings.quietEnd;
  if (!quiet) return instant;
  const endDate = overnight && minute >= settings.quietStart ? time.plus({ days: 1 }) : time;
  return wallTime(endDate.toISODate()!, settings.quietEnd, settings.timeZone).toJSDate();
}

export type ReminderFrequency = 'ONCE' | 'DAILY' | 'WEEKLY' | 'MONTHLY' | 'YEARLY';
export function occurrenceDates(anchor: string, frequency: ReminderFrequency, from: DateTime, until: DateTime): string[] {
  const start = DateTime.fromISO(anchor, { zone: from.zoneName! }).startOf('day');
  if (!start.isValid) return [];
  const dates: string[] = [];
  // Iterate days in the bounded planning window, rather than catching up every missed occurrence.
  for (let day = from.startOf('day'); day <= until; day = day.plus({ days: 1 })) {
    if (day < start) continue;
    const sameDay = day.toISODate() === anchor;
    let matches = sameDay;
    if (frequency === 'DAILY') matches = true;
    if (frequency === 'WEEKLY') matches = day.weekday === start.weekday;
    if (frequency === 'MONTHLY') matches = day.day === Math.min(start.day, day.daysInMonth!);
    if (frequency === 'YEARLY') matches = day.month === start.month && day.day === Math.min(start.day, day.daysInMonth!);
    if (matches) dates.push(day.toISODate()!);
  }
  return dates;
}
