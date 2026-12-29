/**
 * The page a customer has of what they owe, and what the shop does with it
 * (docs/debt-page.md): the types, the calls, and how its lines are said.
 */

import { request, type ShopAccount } from "@/lib/api";
import { paymentMethodLabel } from "@/lib/format";
import { tr } from "@/lib/i18n";
import type { Language } from "@/lib/language";

/** One line of the page: goods taken, or money and goods that came back. */
export type DebtEntry = {
  kind: "took" | "old" | "paid" | "returned" | "given_back" | "let_go";
  on: string;
  amount: string;
  /** Whether it makes what is left smaller. */
  takes_off: boolean;
  items: Array<{
    name: string;
    quantity: string;
    unit: string | null;
    pack_name: string | null;
    units_per_pack: string | null;
    /** Null where a discount or tax on the whole would make the sum wrong. */
    total: string | null;
  }>;
  more_items: number;
  what_for: string | null;
  method: string | null;
};

export type DebtPage = {
  /** The language the shop last wrote to them in. */
  language: Language | null;
  today: string;
  currency: string;
  shop: {
    name: string;
    logo_url: string | null;
    phone: string | null;
    telegram_username: string | null;
    address: string | null;
    /** Where its online shop is, when it has one. */
    slug: string | null;
  };
  customer: { name: string };
  /** Below zero when the shop owes them. */
  left: string;
  due: {
    on: string;
    /** How much is to be paid by then, which may not be all of it. */
    amount: string;
    is_all: boolean;
    state: "past" | "today" | "coming";
  } | null;
  /** Since they last owed nothing, the newest first. */
  entries: DebtEntry[];
  earlier: DebtEntry[];
  /** What is too old to be listed: how many lines, and what was left after them. */
  before: { count: number; left: string } | null;
  accounts: ShopAccount[];
  claims: Array<{ amount: string; number: string; state: "waiting" | "refused"; on: string }>;
  can_say_paid: boolean;
};

export const debtPageApi = {
  /** `byShop`: somebody in the shop looks at what their customer sees. */
  page: (token: string, byShop = false) =>
    request<DebtPage>(`/public/debts/${encodeURIComponent(token)}${byShop ? "?shop=1" : ""}`, {
      anonymous: true,
    }),
  sayPaid: (token: string, body: { number: string; amount: string }) =>
    request<{ state: "taken" | "waiting"; page: DebtPage }>(
      `/public/debts/${encodeURIComponent(token)}/paid`,
      { method: "POST", anonymous: true, body },
    ),
};

/** What one line of the page is, as its reader would say it. */
export function entryTitle(entry: DebtEntry): string {
  switch (entry.kind) {
    case "took":
      return tr("You took goods");
    case "old":
      return entry.what_for || tr("From before");
    case "paid":
      return tr("You paid");
    case "returned":
      return tr("You brought goods back");
    case "given_back":
      return tr("The shop gave you money back");
    case "let_go":
      return tr("The shop let it go");
  }
}

/** How it was paid: telebirr, cash.  Never the payment's number. */
export function entryWay(entry: DebtEntry): string | null {
  return entry.kind === "paid" && entry.method ? paymentMethodLabel(entry.method) : null;
}
