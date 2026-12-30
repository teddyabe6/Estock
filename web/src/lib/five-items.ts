/**
 * Five items a day, counted on the shelf (docs/five-items.md): the same as
 * the phone's lib/models/five_items.dart.
 */

import type { BranchCount, CountedItem, FiveItems } from "@/lib/api";
import { quantity, unitLabel } from "@/lib/format";
import { countOf, currentLanguage, tr } from "@/lib/i18n";

type Can = (permission: string) => boolean;

/** Whoever sells, or counts stock, counts the day's items. */
export function mayCountFive(can: Can, canWrite: boolean): boolean {
  return canWrite && can("stock:view") && (can("stock:count") || can("sale:create"));
}

/** Days gone by are for whoever answers for the shop, or for its stock. */
export function mayLookBack(can: Can): boolean {
  return can("stock:view") && (can("report:sales") || can("stock:adjust"));
}

/** Whether there is anything about them that this person may see. */
export function seesFiveItems(can: Can, canWrite: boolean): boolean {
  return mayCountFive(can, canWrite) || mayLookBack(can);
}

/** Something is still to be counted. */
export function isOpen(item: CountedItem): boolean {
  return item.state === "to_count" || item.state === "again";
}

export function isWrong(item: CountedItem): boolean {
  return item.state === "missing" || item.state === "more";
}

/** What the books say is known here, and it is not what was counted. */
export function isTold(item: CountedItem): boolean {
  return item.difference !== null;
}

const ETHIOPIC = /[\u1200-\u137f]/;

/**
 * Of its two names the one in the page's own letters, for a shop types ስኳር in
 * either box and "Sugar" in the other; with its kind where it has several.
 */
export function nameOf(item: CountedItem): string {
  const inAmharic = currentLanguage() === "am";
  const name =
    [item.name, item.local_name].find((one) => one && ETHIOPIC.test(one) === inAmharic) ??
    item.name;
  return item.variant_name ? `${name} — ${item.variant_name}` : name;
}

/**
 * "2 Carton + 3 pcs": so many, the way they stand on the shelf. Null for what
 * comes in no pack, and for less than one.
 */
export function inPacks(item: CountedItem, count: number): string | null {
  const units = Number(item.pack?.units);
  if (!item.pack || !(units > 0) || count < units) return null;
  const rest = count % units;
  return [
    `${quantity(Math.floor(count / units))} ${item.pack.name}`,
    rest > 0 ? `${quantity(rest)} ${unitLabel(item.unit)}` : null,
  ]
    .filter(Boolean)
    .join(" + ");
}

export const leftOf = (branch: BranchCount) => branch.items.filter(isOpen).length;
export const wrongOf = (branch: BranchCount) => branch.items.filter(isWrong).length;

/** What to count after the item `id`: the next one down, or one left out before it. */
export function nextAfter(branch: BranchCount, id: string): CountedItem | undefined {
  const at = branch.items.findIndex((item) => item.id === id);
  return [...branch.items.slice(at + 1), ...branch.items.slice(0, Math.max(at, 0))].find(isOpen);
}

/** "One item does not fit", "2 items do not fit". */
export function sayWrong(count: number): string {
  return countOf(count, "One item does not fit", "{count} items do not fit");
}

/** "Right", or "All 5 are right". */
export function sayRight(count: number): string {
  return countOf(count, "Right", "All {count} are right");
}

/** "3 items left to count". */
export function sayLeft(count: number): string {
  return tr("{items} left to count", { items: countOf(count, "1 item", "{count} items") });
}

/**
 * How they stand, for the page that closes the day. Null where there is
 * nothing to show: a day gone by on which nobody counted.
 */
export function howTheyStand(
  data: FiveItems,
): { tone: "ok" | "warn" | "muted"; lines: string[] } | null {
  const begun = data.branches.filter((branch) => branch.is_started);
  if (data.branches.length === 0 || (begun.length === 0 && !data.may_count)) return null;
  const sum = (of: (branch: BranchCount) => number) =>
    begun.reduce((total, branch) => total + of(branch), 0);
  const [wrong, left] = [sum(wrongOf), sum(leftOf)];
  const lines: string[] = [];
  if (wrong > 0) lines.push(sayWrong(wrong));
  if (left > 0) lines.push(sayLeft(left));
  if (begun.length === 0) lines.push(tr("Two minutes a day. The app picks them."));
  else {
    if (wrong === 0 && left === 0) lines.push(sayRight(sum((branch) => branch.items.length)));
    if (begun.length < data.branches.length) {
      const names = data.branches.filter((branch) => !branch.is_started).map((one) => one.name);
      lines.push(tr("Not counted: {branches}", { branches: names.join(", ") }));
    }
  }
  return { tone: wrong > 0 ? "warn" : begun.length > 0 && left === 0 ? "ok" : "muted", lines };
}
