import { FrequencyType } from '@prisma/client';
import { DateTime, IANAZone } from 'luxon';

export const validRecurringZone = (zone: string) => IANAZone.isValidZone(zone);

// Calendar arithmetic always starts from the original local anchor, so a clipped
// February date or a DST gap does not shift every later occurrence.
export function occurrenceAt(
  start: Date,
  frequency: FrequencyType,
  index: number,
  zone: string,
): Date {
  if (index === 0) return new Date(start);
  const anchor = DateTime.fromJSDate(start, { zone });
  let date = anchor.startOf('day');
  if (frequency === 'MONTHLY') {
    date = date.startOf('month').plus({ months: index });
    date = date.set({ day: Math.min(anchor.day, date.daysInMonth!) });
  } else if (frequency === 'YEARLY') {
    date = date.set({ day: 1 }).plus({ years: index });
    date = date.set({ day: Math.min(anchor.day, date.daysInMonth!) });
  } else {
    date = date.plus({ days: index * (frequency === 'WEEKLY' ? 7 : 1) });
  }
  const local = date.set({
    hour: anchor.hour,
    minute: anchor.minute,
    second: anchor.second,
    millisecond: anchor.millisecond,
  });
  const candidates = local
    .getPossibleOffsets()
    .sort((a, b) => a.toMillis() - b.toMillis());
  return candidates[0].toJSDate();
}

export function nextOccurrence(
  start: Date,
  frequency: FrequencyType,
  after: Date,
  zone: string,
  inclusive = false,
): Date {
  const anchor = DateTime.fromJSDate(start, { zone }),
    from = DateTime.fromJSDate(after, { zone });
  let index =
    frequency === 'MONTHLY'
      ? (from.year - anchor.year) * 12 + from.month - anchor.month
      : frequency === 'YEARLY'
        ? from.year - anchor.year
        : Math.floor(
            from.startOf('day').diff(anchor.startOf('day'), 'days').days /
              (frequency === 'WEEKLY' ? 7 : 1),
          );
  index = Math.max(0, index);
  let result = occurrenceAt(start, frequency, index, zone);
  while (inclusive ? result < after : result <= after)
    result = occurrenceAt(start, frequency, ++index, zone);
  return result;
}
