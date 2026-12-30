/**
 * Packs and what is weighed or measured, the same as the phone's
 * lib/core/units.dart and the server's rounding.
 *
 * Stock is always counted in the product's own unit — pieces, kg, litres,
 * metres — and a pack is just so many of it: a carton of 24, a 50 kg sack.
 */

import { tr } from "./i18n";
import { quantity, unitLabel } from "./format";
import type { Pack } from "./api";

const MEASURED = new Set(["kg", "g", "gram", "grams", "l", "litre", "liter", "ml", "m", "metre", "meter", "cm"]);

/** Whether a unit is weighed or measured, so sold in parts: 1.5 kg, 2.25 m. */
export function isMeasured(unit: string | null | undefined): boolean {
  return MEASURED.has((unit ?? "").trim().toLowerCase());
}

/** A quantity as the server keeps it: three decimals, a gram in a kilo. */
export function roundQuantity(value: number): number {
  return Math.round(value * 1000) / 1000;
}

/**
 * What a quantity at a price comes to, rounded to the cent the way the server
 * rounds it — half up — in whole numbers, so 1.111 kg at 45 is 50.00 here as
 * it is there, not 49.99 from a float that fell short.
 */
export function lineTotal(quantityOf: number, price: number): number {
  const thousandths = Math.round(quantityOf * 1000);
  const cents = Math.round(price * 100);
  const product = thousandths * cents; // hundred-thousandths of the currency
  return Math.floor((product + 500) / 1000) / 100;
}

/**
 * The tax a line adds, to the cent, as the server works it out.
 *
 * ``rate`` is a share - 0.15 for 15% - and the server keeps four decimals of
 * it.  The line's amount times the rate is rounded half up in whole numbers,
 * so 33.33 at 15% is 5.00 here as it is there.
 */
export function lineTax(lineAmount: number, rate: number | null | undefined): number {
  if (!rate || rate <= 0) return 0;
  const cents = Math.round(lineAmount * 100);
  const tenThousandths = Math.round(rate * 10000);
  return Math.floor((cents * tenThousandths + 5000) / 10000) / 100;
}

/** What one of them is called: a "piece", where many are "pcs". */
export function oneOf(unit: string | null | undefined): string {
  const own = (unit ?? "").trim().toLowerCase();
  return unitLabel(!own || own === "pcs" || own === "pc" ? "piece" : unit);
}

/** "Carton (24 pcs)", "Sack (50 kg)": the pack and what is in it. */
export function packLabel(pack: Pick<Pack, "name" | "units">, unit: string | null | undefined): string {
  const own = unitLabel(unit ?? "");
  return `${pack.name} (${quantity(pack.units)}${own ? ` ${own}` : ""})`;
}

/** Amounts most often asked for, as one-click choices. */
export function commonAmounts(unit: string | null | undefined): number[] {
  switch ((unit ?? "").trim().toLowerCase()) {
    case "kg":
      return [0.25, 0.5, 1, 2, 5];
    case "g":
    case "gram":
    case "grams":
      return [100, 250, 500];
    case "l":
    case "litre":
    case "liter":
      return [0.5, 1, 2, 3, 5];
    case "ml":
      return [250, 500, 1000];
    case "m":
    case "metre":
    case "meter":
      return [0.5, 1, 1.5, 2, 3];
    default:
      return [0.5, 1, 2, 5];
  }
}

/** A pack's name to start from, in the shop's language: "Carton", ካርቶን. */
export function packWord(unit: "carton" | "pack" | "dozen" | "sack" | "box"): string {
  const word = unitLabel(unit);
  return word ? word.charAt(0).toUpperCase() + word.slice(1) : word;
}

/** Said for check-amharic: the hint under a weighed line in the till. */
export function weighHint(unit: string | null | undefined): string {
  return tr("Type the {unit}, or the money", { unit: unitLabel(unit ?? "") });
}

/**
 * A line's quantity with what it counts, where that is not plain pieces:
 * "2 Carton (24 pcs)", "1.5 kg", or just "3".
 */
export function saidQuantity(
  value: string | number,
  line: { pack_name?: string | null; units_per_pack?: string | null; unit?: string | null },
): string {
  const count = quantity(value);
  if (line.pack_name) {
    const own = line.unit ? ` ${unitLabel(line.unit)}` : "";
    return `${count} ${line.pack_name} (${quantity(line.units_per_pack ?? "1")}${own})`;
  }
  if (isMeasured(line.unit)) return `${count} ${unitLabel(line.unit ?? "")}`;
  return count;
}
