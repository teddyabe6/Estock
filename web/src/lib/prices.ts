/**
 * What the shop sells too cheaply since it last bought it, and raising prices
 * (docs/price-warning.md): the same words as the phone's
 * lib/widgets/price_card.dart and lib/screens/raise_prices_screen.dart.
 */

import type { NewPrice, PriceRaise, Priced, RaiseScope, TooCheap } from "@/lib/api";
import { price, quantity } from "@/lib/format";
import { nameOf } from "@/lib/goods";
import { countOf, tr } from "@/lib/i18n";
import { oneOf } from "@/lib/units";

type Can = (permission: string) => boolean;

/** Whoever may see what goods cost sees which of them sell too cheaply. */
export function seesPrices(can: Can): boolean {
  return can("cost:view") && can("product:view");
}

/** Tells one price from every other. */
export function keyOf(of: { variant_id: string; pack_id: string | null }): string {
  return of.pack_id ? `${of.variant_id}/${of.pack_id}` : of.variant_id;
}

/** "Soap · Carton". */
export function titleOf(
  of: Pick<Priced, "name" | "local_name" | "variant_name" | "pack_name">,
): string {
  return of.pack_name ? `${nameOf(of)} · ${of.pack_name}` : nameOf(of);
}

/** What one of it is called: its pack, or a piece of it. */
export function unitOf(of: Pick<Priced, "pack_name" | "unit_of_measure">): string {
  return of.pack_name ?? oneOf(of.unit_of_measure);
}

/** Why it is here, in a sentence. */
export function whyOf(item: TooCheap, currency: string): string {
  const unit = unitOf(item);
  const left = Number(item.price) - Number(item.cost);
  if (item.reason === "loss") {
    return left >= 0
      ? tr("You make nothing on it.")
      : tr("When you buy it again, you are {amount} short on each {unit}.", {
          amount: price(-left, currency),
          unit,
        });
  }
  const now = price(left, currency);
  return item.earned === null
    ? tr("Now you make only {now} on each {unit}.", { now, unit })
    : tr("You used to make {before} on each {unit}. Now it is {now}.", {
        before: price(item.earned, currency),
        now,
        unit,
      });
}

/** What selling one at `sells` leaves after what it `costs`, while either is typed. */
export function marginOf(
  of: Priced,
  sells: number,
  costs: number,
  currency: string,
): { words: string; isLoss: boolean } | null {
  if (!(sells > 0) || !(costs > 0)) return null;
  const isLoss = sells < costs;
  const said = { amount: price(Math.abs(sells - costs), currency), unit: unitOf(of) };
  return {
    isLoss,
    words: isLoss
      ? tr("That is less than it costs you: you lose {amount} on each {unit}.", said)
      : tr("You make {amount} on each {unit}.", said),
  };
}

/** "+5%", "+12.5%", from the server's 0.05. */
export function percentUp(rate: string | number): string {
  return `+${quantity(Number(rate) * 100)}%`;
}

/** What a kind of goods is called; those of none, and all of them, have words. */
export function nameOfKind(kind: { scope: RaiseScope; name: string | null }): string {
  if (kind.scope === "no_kind") return tr("No category");
  if (kind.scope === "all") return tr("All goods");
  return kind.name ?? "";
}

/** "Cement PPC", "Building: 12 prices", "All goods: 80 prices". */
export function nameOfRaise(raise: PriceRaise): string {
  if (raise.only) return titleOf(raise.only);
  const many = countOf(raise.count, "1 price", "{count} prices");
  const kind = nameOfKind(raise);
  return kind ? `${kind}: ${many}` : many;
}

/** A price as it is and as it will be, the way the server takes it. */
export function newPrice(
  of: { variant_id: string; pack_id: string | null; price: string },
  to: string | number,
): NewPrice {
  return {
    variant_id: of.variant_id,
    pack_id: of.pack_id,
    // What it was on the screen: one that somebody else has changed since is
    // not changed over their head.
    price: of.price,
    to: Number(to).toFixed(2),
  };
}

/** How many wait on the first page, and how bad it is. */
export function sayToLookAt({ loss, less }: { loss: number; less: number }): {
  title: string;
  line: string;
} {
  const count = loss + less;
  return {
    title: countOf(count, "1 price to look at", "{count} prices to look at"),
    line:
      loss === 0
        ? tr("You earn much less than before.")
        : count === 1
          ? tr("It earns you nothing.")
          : countOf(loss, "1 of them earns you nothing.", "{count} of them earn you nothing."),
  };
}
