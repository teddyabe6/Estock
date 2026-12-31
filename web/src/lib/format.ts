/** Formatting helpers for ETB amounts, quantities and dates (PRD 16). */

import { ethiopianClock, ethiopianMonth, toEthiopian } from "./calendar";
import { currentLanguage, tr } from "./i18n";

const AMOUNT_FORMATTER = new Intl.NumberFormat("en-ET", {
  minimumFractionDigits: 2,
  maximumFractionDigits: 2,
});

const QUANTITY_FORMATTER = new Intl.NumberFormat("en-ET", {
  maximumFractionDigits: 3,
});

/** Format an amount the API returned as a decimal string. */
export function money(value: string | number | null | undefined, currency = "ETB"): string {
  if (value === null || value === undefined || value === "") return "—";
  const amount = Number(value);
  if (Number.isNaN(amount)) return "—";
  return `${AMOUNT_FORMATTER.format(amount)} ${currencySymbol(currency)}`;
}

/**
 * The currency as its reader says it: birr is ብር to somebody reading
 * Amharic, on a price and beside the box a price is typed into.
 */
export function currencySymbol(currency: string): string {
  return currentLanguage() === "am" && currency === "ETB" ? "ብር" : currency;
}

/**
 * An amount as a person writes it: "3,400 birr", with cents only when there
 * are any. For what a shop's customers read, where the rest of the app keeps
 * its figures in columns.
 */
export function plainMoney(value: string | number, currency = "ETB"): string {
  return `${price(Math.abs(Number(value)))} ${currency === "ETB" ? tr("birr") : currency}`;
}

/** A price as it is written on a tag: "2,300", or "14.50 ETB" with its currency. */
export function price(value: string | number, currency?: string): string {
  const said = AMOUNT_FORMATTER.format(Number(value)).replace(/\.00$/, "");
  return currency ? `${said} ${currencySymbol(currency)}` : said;
}

/**
 * Amount without the currency suffix, for table cells where the column header
 * or the page already states the currency.
 */
export function amount(value: string | number | null | undefined): string {
  if (value === null || value === undefined || value === "") return "—";
  const parsed = Number(value);
  if (Number.isNaN(parsed)) return "—";
  return AMOUNT_FORMATTER.format(parsed);
}

export function quantity(value: string | number | null | undefined): string {
  if (value === null || value === undefined || value === "") return "—";
  const amount = Number(value);
  if (Number.isNaN(amount)) return "—";
  return QUANTITY_FORMATTER.format(amount);
}

/**
 * A day the server sent. "2026-12-08" is a day on the calendar, not midnight
 * in London, so it is read as local: a computer behind UTC would otherwise
 * show it as the 7th.
 */
function parseDate(value: string | null | undefined): Date | null {
  if (!value) return null;
  const day = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  const date = day ? new Date(Number(day[1]), Number(day[2]) - 1, Number(day[3])) : new Date(value);
  return Number.isNaN(date.getTime()) ? null : date;
}

/** "ህዳር 29, 2019" in Amharic, by the Ethiopian calendar; "08 Dec 2026" in English. */
export function shortDate(value: string | null | undefined): string {
  const date = parseDate(value);
  if (!date) return "—";
  if (currentLanguage() === "am") {
    const day = toEthiopian(date);
    return `${ethiopianMonth(day.month)} ${day.day}, ${day.year}`;
  }
  return date.toLocaleDateString("en-GB", {
    day: "2-digit",
    month: "short",
    year: "numeric",
  });
}

/** "ጥር 10" or "18 January", with its year only when it is not this one. */
export function plainDay(value: string, today: string): string {
  const [date, now] = [parseDate(value), parseDate(today)];
  if (!date || !now) return "—";
  if (currentLanguage() === "am") {
    const [day, here] = [toEthiopian(date), toEthiopian(now)];
    const said = `${ethiopianMonth(day.month)} ${day.day}`;
    return day.year === here.year ? said : `${said}, ${day.year}`;
  }
  return date.toLocaleDateString("en-GB", {
    day: "numeric",
    month: "long",
    year: date.getFullYear() === now.getFullYear() ? undefined : "numeric",
  });
}

/** "ህዳር 29, ጠዋት 3:56" in Amharic, on the Ethiopian clock; "08 Dec, 09:56" in English. */
export function dateTime(value: string | null | undefined): string {
  const date = parseDate(value);
  if (!date) return "—";
  if (currentLanguage() === "am") {
    const day = toEthiopian(date);
    return `${ethiopianMonth(day.month)} ${day.day}, ${ethiopianClock(date)}`;
  }
  return date.toLocaleString("en-GB", {
    day: "2-digit",
    month: "short",
    hour: "2-digit",
    minute: "2-digit",
  });
}

/** Who cancelled a sale, when and why: "Cancelled by Hana, 29 Dec, 17:05 · “Wrong price”". */
export function cancelling(sale: {
  voided_at?: string | null;
  voided_by_name?: string | null;
  void_reason?: string | null;
}): string {
  const when = dateTime(sale.voided_at);
  const said = sale.voided_by_name
    ? tr("Cancelled by {name}, {when}", { name: sale.voided_by_name, when })
    : tr("Cancelled: {when}", { when });
  return sale.void_reason ? `${said} · “${sale.void_reason}”` : said;
}

/** The time alone, for a page about one day: "ጠዋት 3:56" in Amharic, "09:56" in English. */
export function timeOfDay(value: string | null | undefined): string {
  const date = parseDate(value);
  if (!date) return "—";
  if (currentLanguage() === "am") return ethiopianClock(date);
  return date.toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit" });
}

const ISO_DAY = /\b(\d{4})-(\d{2})-(\d{2})\b/g;

/**
 * [text] with every "2026-12-08" in it said as shortDate says a day — for
 * sentences the server writes, which carry dates as the computer keeps them.
 */
export function datesIn(text: string): string {
  return text.replace(ISO_DAY, (found) => shortDate(found));
}

/**
 * A time zone as people say it. The server keeps Africa/Addis_Ababa; that
 * is "Addis Ababa" to somebody reading English and simply ኢትዮጵያ in Amharic.
 * Any other zone is named by its city, the part people recognise.
 */
export function timezoneName(zone: string): string {
  if (zone === "Africa/Addis_Ababa") return tr("Addis Ababa|timezone");
  return (zone.split("/").pop() ?? zone).replace(/_/g, " ");
}

/**
 * The name a new shop's first customer is given, in each language the shop
 * may have been opened in (the server's WALK_IN_CUSTOMER_NAMES).
 */
const WALK_IN_NAMES = new Set(["Walk-in customer", "አላፊ ደንበኛ"]);

/**
 * A customer's name as it is shown. Every shop starts with one customer for
 * people who buy and go, named in the language of the day the shop opened.
 * Somebody reading the other language reads that one name in theirs: a shop
 * opened in English no longer has "Walk-in customer" on every row of an
 * Amharic list. A name the shop gave it is left alone, as everybody's is.
 */
export function customerName(name: string): string {
  return WALK_IN_NAMES.has(name.trim()) ? tr("Walk-in customer") : name;
}

/**
 * A sentence the server writes to say how a figure was worked out, in the
 * web's language and in a shopkeeper's words when it is one the web knows.
 * The server's own wording is an accountant's ("minus sale-time cost
 * snapshots"); it is the key here, not what is shown. Anything the web does
 * not know is shown as the server sent it.
 */
export function serverNote(text: string | null | undefined): string {
  if (!text) return "";
  switch (text) {
    case "net sales after returns, excluding tax, minus sale-time cost snapshots":
      return tr("after returns, without tax, less what the goods cost");
    case "average landed cost where known, otherwise entered purchase cost":
      return tr("average landed cost where known, otherwise entered purchase cost");
    case "Balance is the transaction amount minus payments received. A balance with no due date is outstanding but never overdue.":
      return tr(
        "A balance is what was owed less what has been paid. A debt with no due date is unpaid, but never late.",
      );
    case "Ranked by revenue for the stated period. This is a data view, not a rating.":
      return tr("The one that brought in the most is first. These are figures, not a rating.");
    case "Only branches you have access to are shown.":
      return tr("Only the branches you are allowed to see are shown.");
  }
  // Stock put right after the day's five items were counted.
  const counted = /^Counted (\S+), and the books said (\S+)$/.exec(text);
  if (counted) {
    return tr("Counted {counted} against {expected}.", {
      counted: counted[1],
      expected: counted[2],
    });
  }
  const sales = /^Completed sales only; voided sales are excluded\. Days follow the business timezone \((.+)\)\.$/.exec(text);
  if (sales) {
    return tr("Completed sales only; voided sales are left out. Days are counted in {timezone} time.", {
      timezone: timezoneName(sales[1]),
    });
  }
  return text;
}

/** What each role may do, as the team screen offers them. */
export function roleDescription(role: string, sent: string | null): string {
  switch (role) {
    case "owner":
      return tr("Full authority over the business, its branches, users and settings.");
    case "manager":
      return tr("Operational access for assigned branches, including reports.");
    case "salesperson":
      return tr("Sales and customer workflows without cost or profit visibility.");
    case "stock_user":
      return tr("Receiving, transfers, counts and adjustments.");
    default:
      return sent ?? "";
  }
}

/** A role as the people in a shop say it: owner, manager, salesperson. */
export function roleName(role: string): string {
  switch (role) {
    case "owner":
      return tr("owner");
    case "manager":
      return tr("manager");
    case "salesperson":
      return tr("salesperson");
    case "stock_user":
      return tr("stock user");
    default:
      return role.replace(/_/g, " ");
  }
}

/**
 * Today where this browser is, as a date box writes it. Not from
 * `toISOString`: that is the day in UTC, which in Addis Ababa is still
 * yesterday until three at night.
 */
export function todayHere(): string {
  const now = new Date();
  const two = (value: number) => String(value).padStart(2, "0");
  return `${now.getFullYear()}-${two(now.getMonth() + 1)}-${two(now.getDate())}`;
}

/**
 * Plain-language due-date text. A balance with no due date is outstanding but
 * never overdue (PRD 11.3), so it must not read as late.
 */
export function dueLabel(dueDate: string | null, isOverdue: boolean, daysOverdue: number | null): string {
  if (!dueDate) return tr("No due date");
  if (isOverdue) {
    const days = daysOverdue ?? 0;
    return days === 1 ? tr("1 day overdue") : tr("{days} days overdue", { days });
  }
  const due = parseDate(dueDate) ?? new Date(dueDate);
  const today = new Date();
  today.setHours(0, 0, 0, 0);
  const days = Math.round((due.getTime() - today.getTime()) / 86_400_000);
  if (days === 0) return tr("Due today");
  if (days === 1) return tr("Due tomorrow");
  return tr("Due in {days} days", { days });
}

/**
 * The worst shelf of a cross-branch row, rather than the business's total.
 *
 * The server judges a product against everything the business holds, which
 * is the right answer to "can we still sell this?" and the wrong one to
 * "does anybody need to go shopping?" — five branches holding 164 bags
 * between them reads as healthy while one of them is down to six.
 *
 * A branch that has never carried the line is left out: its nought means
 * "we do not sell it", not "we have run out", and counting it would turn
 * every satellite branch's catalogue into an emergency.
 */
export function worstBranchStatus(row: {
  quantities: Record<string, string>;
  stocked_at?: string[];
  min_stock: string | null;
  reorder_level: string | null;
}): string {
  const min = row.min_stock === null ? null : Number(row.min_stock);
  const reorder = row.reorder_level === null ? null : Number(row.reorder_level);
  const judge = (held: number) => {
    if (held <= 0) return "out_of_stock";
    if (min !== null && held <= min) return "critical";
    if (reorder !== null && held <= reorder) return "warning";
    return "ok";
  };
  const rank: Record<string, number> = {
    out_of_stock: 0,
    critical: 1,
    warning: 2,
    ok: 3,
  };
  const carried = row.stocked_at ?? [];
  let worst = "ok";
  for (const [branchId, held] of Object.entries(row.quantities)) {
    if (carried.length && !carried.includes(branchId)) continue;
    const here = judge(Number(held));
    if ((rank[here] ?? 3) < (rank[worst] ?? 3)) worst = here;
  }
  return worst;
}

/**
 * A status the server sends — a sale's, a balance's, a transfer's, a stock
 * line's — as a word on a badge. Each is its own key, with |status after it:
 * "sale" on a stock movement is not the same word as the Sales page.
 */
export function statusLabel(status: string): string {
  switch (status) {
    case "completed":
      return tr("completed|status");
    case "voided":
      return tr("voided|status");
    case "received":
      return tr("received|status");
    case "cancelled":
      return tr("cancelled|status");
    case "invited":
      return tr("invited|status");
    case "active":
      return tr("active|status");
    case "disabled":
      return tr("disabled|status");
    case "uploaded":
      return tr("uploaded|status");
    case "mapped":
      return tr("mapped|status");
    case "validated":
      return tr("validated|status");
    case "failed":
      return tr("failed|status");
    case "opening":
      return tr("opening|status");
    case "purchase":
      return tr("purchase|status");
    case "sale":
      return tr("sale|status");
    case "sale_return":
      return tr("sale return|status");
    case "purchase_return":
      return tr("purchase return|status");
    case "transfer_out":
      return tr("transfer out|status");
    case "transfer_in":
      return tr("transfer in|status");
    case "adjustment":
      return tr("adjustment|status");
    case "count_adjustment":
      return tr("count adjustment|status");
    case "damage":
      return tr("damage|status");
    case "loss":
      return tr("loss|status");
    case "sale_void":
      return tr("sale void|status");
    case "draft":
      return tr("draft|status");
    case "requested":
      return tr("requested|status");
    case "approved":
      return tr("approved|status");
    case "rejected":
      return tr("rejected|status");
    case "dispatched":
      return tr("dispatched|status");
    case "in_progress":
      return tr("in progress|status");
    case "posted":
      return tr("posted|status");
    case "trial":
      return tr("trial|status");
    case "restricted":
      return tr("restricted|status");
    case "suspended":
      return tr("suspended|status");
    case "trialing":
      return tr("trialing|status");
    case "expired":
      return tr("expired|status");
    case "new":
      return tr("new|status");
    case "in_review":
      return tr("in review|status");
    case "quoted":
      return tr("quoted|status");
    case "closed":
      return tr("closed|status");
    case "sent":
      return tr("sent|status");
    case "accepted":
      return tr("accepted|status");
    case "declined":
      return tr("declined|status");
    case "converted":
      return tr("converted|status");
    case "open":
      return tr("open|status");
    case "answered":
      return tr("answered|status");
    case "withdrawn":
      return tr("withdrawn|status");
    case "submitted":
      return tr("submitted|status");
    case "outstanding":
      return tr("outstanding|status");
    case "partially_paid":
      return tr("partially paid|status");
    case "paid":
      return tr("paid|status");
    case "overdue":
      return tr("overdue|status");
    case "scheduled":
      return tr("scheduled|status");
    case "ok":
      return tr("ok|status");
    case "warning":
      return tr("warning|status");
    case "critical":
      return tr("critical|status");
    case "out_of_stock":
      return tr("out of stock|status");
    case "published":
      return tr("published|status");
    case "hidden":
      return tr("hidden|status");
    default:
      return status.replace(/_/g, " ");
  }
}

/** How money was paid, as the till offers it: Cash, Telebirr, CBE Birr… */
export function paymentMethodLabel(method: string): string {
  switch (method) {
    case "cash":
      return tr("Cash");
    case "telebirr":
      return tr("Telebirr");
    case "cbe_birr":
      return tr("CBE Birr");
    case "bank_transfer":
      return tr("Bank transfer");
    case "mobile_money":
      return tr("Mobile money");
    case "card":
      return tr("Card");
    case "cheque":
      return tr("Cheque");
    case "credit_note":
      return tr("Credit note");
    case "other":
      return tr("Other|payment");
    default:
      return method.replace(/_/g, " ");
  }
}

/** What happened when somebody followed up on what a customer owes. */
export function followUpLabel(kind: string): string {
  switch (kind) {
    case "called":
      return tr("Called them");
    case "message_sent":
      return tr("Sent a message");
    case "promise_to_pay":
      return tr("Promised to pay");
    case "arrangement":
      return tr("Agreed a plan");
    case "note":
      return tr("Just a note");
    default:
      return kind.replace(/_/g, " ");
  }
}

/** What happens when a sale on credit would go past a customer's limit. */
export function limitBehaviourLabel(behaviour: string): string {
  switch (behaviour) {
    case "warn":
      return tr("Warn but allow");
    case "require_approval":
      return tr("Need an approver's explicit override");
    case "block":
      return tr("Block the sale");
    default:
      return behaviour.replace(/_/g, " ");
  }
}

/**
 * A unit of measure in the web's language: kg is ኪ.ግ in Amharic. A unit a
 * shop typed for itself has no translation and is shown as it was typed.
 */
export function unitLabel(unit: string | null | undefined): string {
  if (!unit) return "";
  switch (unit.trim().toLowerCase()) {
    case "pcs":
      return tr("pcs|unit");
    case "pc":
      return tr("pc|unit");
    case "piece":
      return tr("piece|unit");
    case "kg":
      return tr("kg|unit");
    case "g":
      return tr("g|unit");
    case "bag":
      return tr("bag|unit");
    case "litre":
      return tr("litre|unit");
    case "l":
      return tr("l|unit");
    case "ml":
      return tr("ml|unit");
    case "box":
      return tr("box|unit");
    case "bottle":
      return tr("bottle|unit");
    case "sack":
      return tr("sack|unit");
    case "pack":
      return tr("pack|unit");
    case "carton":
      return tr("carton|unit");
    case "dozen":
      return tr("dozen|unit");
    case "m":
      return tr("m|unit");
    case "metre":
      return tr("metre|unit");
    case "pair":
      return tr("pair|unit");
    case "roll":
      return tr("roll|unit");
    case "quintal":
      return tr("quintal|unit");
    case "can":
      return tr("can|unit");
    case "tin":
      return tr("tin|unit");
    default:
      return unit;
  }
}

export function statusTone(status: string): "ok" | "warn" | "danger" | "muted" {
  switch (status) {
    case "paid":
    case "completed":
    case "ok":
      return "ok";
    case "received":
      return "ok";
    case "overdue":
    case "out_of_stock":
    case "critical":
    case "rejected":
      return "danger";
    case "partially_paid":
    case "warning":
    case "outstanding":
    // Waiting on somebody: a request on its decision, an approval on the
    // branch that asked taking it up.
    case "requested":
    case "approved":
      return "warn";
    default:
      return "muted";
  }
}
