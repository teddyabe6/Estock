/**
 * How a day went, and the hour its message comes (docs/evening-message.md):
 * the same as the phone's lib/models/evening.dart.
 */

import type { DayAnswer, DayLine } from "@/lib/api";
import { shortDate, timeOfDay } from "@/lib/format";
import { tr } from "@/lib/i18n";

const KINDS: DayLine["kind"][] = [
  "answer",
  "shop",
  "look",
  "good",
  "unchecked",
  "figure",
  "waiting",
  "note",
];

/** What a line is. One this version does not know is still read. */
export function kindOf(line: DayLine): DayLine["kind"] {
  return KINDS.includes(line.kind) ? line.kind : "note";
}

/** The one answer, and which shop it is about. */
export function headline(answer: DayAnswer): { said: string; shop: string | null } {
  const first = (kind: DayLine["kind"]) => answer.lines.find((line) => line.kind === kind)?.text;
  return { said: first("answer") ?? "", shop: first("shop") ?? null };
}

/**
 * The rest, in the groups a message has: what to look at, what was looked at,
 * what the day came to, and who waits.
 */
export function groupsOf(answer: DayAnswer): DayLine[][] {
  const groups: DayLine["kind"][][] = [
    ["look", "note"],
    ["good", "unchecked"],
    ["figure"],
    ["waiting"],
  ];
  return groups
    .map((kinds) => answer.lines.filter((line) => kinds.includes(kindOf(line))))
    .filter((group) => group.length > 0);
}

/**
 * The page where a line about `day` is looked into; null for one that is only
 * read, as what is right is, and what the day came to.
 */
export function whereTo(line: DayLine, day: string): string | null {
  const asksForMore =
    ["look", "unchecked", "waiting"].includes(line.kind) || line.place === "restock";
  if (!asksForMore) return null;
  switch (line.place) {
    case "cash":
      return `/cash?day=${day}`;
    case "money_in":
      return `/cash/money-in?day=${day}`;
    case "sales":
      return `/sales?date_from=${day}&date_to=${day}`;
    case "cancelled":
      return `/sales?cancelled_on=${day}`;
    case "stock":
      return `/stock?tab=movements&by_hand=1&since=${day}&until=${day}`;
    case "debts":
      return "/credit";
    case "orders":
      return "/shop?tab=proformas";
    case "restock":
      return "/stock?view=low";
    case "shelf":
      return `/stock/five?day=${day}`;
    case "prices":
      return "/products/prices";
    default:
      return null;
  }
}

/** A day of the calendar as a number, to count from. */
const daysOf = (day: string) => Math.round(Date.parse(`${day}T00:00:00Z`) / 86_400_000);

/** The day so many after `day`, or before it. */
export function dayFrom(day: string, by: number): string {
  return new Date((daysOf(day) + by) * 86_400_000).toISOString().slice(0, 10);
}

/** "Today", "Yesterday", or the date. `today` is the shop's, not the computer's. */
export function sayDay(day: string, today: string): string {
  switch (daysOf(day) - daysOf(today)) {
    case 0:
      return tr("Today");
    case -1:
      return tr("Yesterday");
    case 1:
      return tr("Tomorrow");
    default:
      return shortDate(day);
  }
}

/** "20:00", or "ማታ 2:00", from minutes after midnight. */
export function sayTime(minutes: number): string {
  const two = (part: number) => String(part).padStart(2, "0");
  return timeOfDay(`2000-01-01T${two(Math.floor(minutes / 60))}:${two(minutes % 60)}:00`);
}
