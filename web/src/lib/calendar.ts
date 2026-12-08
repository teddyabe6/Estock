/**
 * Dates and times the way most people in Ethiopia count them (PRD 16), the
 * same as the phone's lib/core/calendar.dart.
 *
 * The Ethiopian calendar has twelve months of thirty days and a thirteenth,
 * ጳጉሜ, of five days — six in a leap year, one whose number leaves 3 when
 * divided by 4. Its year starts on 11 September (12 September after a leap
 * year) and is seven or eight years behind the Gregorian one.
 *
 * The clock counts twelve hours from dawn and twelve from dusk, so 7 in the
 * morning is ጠዋት 1:00 and 8 in the evening is ማታ 2:00.
 */

import { tr } from "./i18n";

export type EthiopianDate = { year: number; month: number; day: number };

/** The Julian day number the Ethiopian year count starts from. */
const EPOCH = 1723856;

const AMHARIC_MONTHS = [
  "መስከረም",
  "ጥቅምት",
  "ህዳር",
  "ታህሳስ",
  "ጥር",
  "የካቲት",
  "መጋቢት",
  "ሚያዝያ",
  "ግንቦት",
  "ሰኔ",
  "ሐምሌ",
  "ነሐሴ",
  "ጳጉሜ",
];

function julianDay(year: number, month: number, day: number): number {
  const a = Math.floor((14 - month) / 12);
  const y = year + 4800 - a;
  const m = month + 12 * a - 3;
  return (
    day +
    Math.floor((153 * m + 2) / 5) +
    365 * y +
    Math.floor(y / 4) -
    Math.floor(y / 100) +
    Math.floor(y / 400) -
    32045
  );
}

/** The Ethiopian day a Gregorian one falls on, by its local calendar date. */
export function toEthiopian(date: Date): EthiopianDate {
  const days = julianDay(date.getFullYear(), date.getMonth() + 1, date.getDate()) - EPOCH;
  const r = days % 1461;
  const n = (r % 365) + 365 * Math.floor(r / 1460);
  return {
    year: 4 * Math.floor(days / 1461) + Math.floor(r / 365) - Math.floor(r / 1460),
    month: Math.floor(n / 30) + 1,
    day: (n % 30) + 1,
  };
}

/** መስከረም … ጳጉሜ. */
export function ethiopianMonth(month: number): string {
  return AMHARIC_MONTHS[month - 1] ?? "";
}

/** The time on the Ethiopian clock: "ጠዋት 3:56" for 09:56, "ማታ 2:00" for 20:00. */
export function ethiopianClock(date: Date): string {
  const hour = date.getHours();
  const counted = (hour - 6 + 12) % 12 === 0 ? 12 : (hour - 6 + 12) % 12;
  const minutes = String(date.getMinutes()).padStart(2, "0");
  let part: string;
  if (hour >= 6 && hour < 12) part = tr("morning|clock");
  else if (hour === 12) part = tr("midday|clock");
  else if (hour > 12 && hour < 18) part = tr("afternoon|clock");
  else if (hour >= 18) part = tr("evening|clock");
  else part = tr("night|clock");
  return `${part} ${counted}:${minutes}`;
}
