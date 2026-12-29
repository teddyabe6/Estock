/**
 * Reading a day's money that came in (docs/payment-check.md), for the pages
 * that show it.
 */

import type { BookedPayment, LikelyPayer, MoneyArrival, MoneyDay } from "@/lib/api";
import { paymentMethodLabel } from "@/lib/format";
import { tr } from "@/lib/i18n";

/** The ways of paying that a bank's message can show. */
export const TRANSFERS = ["telebirr", "cbe_birr", "bank_transfer"];

/** Who paid, as well as the bank said it. */
export function payerOf(arrival: MoneyArrival): string {
  const number = arrival.payer_number ? `…${arrival.payer_number}` : null;
  return [arrival.payer_name, number].filter(Boolean).join(" · ") || tr("No name");
}

/** The bank a payment came through, by the name the shop knows it by. */
export function bankOf(arrival: MoneyArrival): string {
  return arrival.bank_name ?? paymentMethodLabel(arrival.method);
}

/**
 * What a payment was for: the sale's number, or whose debt. One that went to
 * several debts has no number of its own.
 */
export function whatFor(payment: BookedPayment): string {
  if (!payment.is_debt) return payment.sale_number ?? tr("Sale");
  return tr("Debt paid · {number}", {
    number: payment.customer_name ?? payment.debt_reference ?? payment.sale_number ?? "",
  }).trim();
}

/** Why somebody who owes may be the one who sent some money. */
export function whyThem(payer: LikelyPayer): string {
  return payer.why
    .map((why) => {
      switch (why) {
        case "paid_before":
          return tr("paid like this before");
        case "phone":
          return tr("the same phone");
        case "name":
          return tr("the same name");
        case "amount":
          return tr("owes just this");
      }
    })
    .filter(Boolean)
    .join(", ");
}

/** A day with nothing to put right, in a sentence. */
export function howItStands(day: MoneyDay): string {
  const isLookedFor =
    day.payments.length > 0 || day.arrivals.some((one) => one.state === "new" || one.state === "alone");
  if (isLookedFor) return tr("The last payments are still being looked for.");
  return day.with_sale.count + day.seen_by_hand.count > 0
    ? tr("Every payment has its money.")
    : tr("No money came in on this day, and no sale is waiting for any.");
}
