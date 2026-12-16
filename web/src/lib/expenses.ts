/**
 * What money that bought no stock goes on: a short fixed list, the same as
 * the server's and the phone's, so every shop's totals read the same way.
 */

import type { ExpenseCategory } from "@/lib/api";
import { tr } from "@/lib/i18n";

export const EXPENSE_CATEGORIES: readonly ExpenseCategory[] = [
  "rent",
  "salaries",
  "utilities",
  "phone_internet",
  "transport",
  "tea_food",
  "taxes_fees",
  "repairs",
  "supplies",
  "other",
];

/** The ways an expense is paid: money, never a credit note. */
export const EXPENSE_METHODS = [
  "cash",
  "telebirr",
  "cbe_birr",
  "bank_transfer",
  "mobile_money",
  "card",
  "cheque",
  "other",
] as const;

/** What an expense went on, in the reader's language. */
export function expenseCategoryLabel(category: string): string {
  switch (category) {
    case "rent":
      return tr("Rent");
    case "salaries":
      return tr("Salaries and wages");
    case "utilities":
      return tr("Electricity and water");
    case "phone_internet":
      return tr("Phone and internet");
    case "transport":
      return tr("Transport and loading");
    case "tea_food":
      return tr("Tea and food");
    case "taxes_fees":
      return tr("Taxes and fees");
    case "repairs":
      return tr("Repairs");
    case "supplies":
      return tr("Shop supplies (bags, cleaning)");
    case "other":
      return tr("Other|expense");
    default:
      return category.replace(/_/g, " ");
  }
}
