/**
 * Ethiopian phone numbers as people read and tap them, and the check a
 * sign-up makes before it asks the server to send an SMS code. The server
 * checks every number again; this only saves a wasted round trip.
 */

/** Local (09…, 07…) or international (+251…), spaces and dashes ignored. */
const ET_MOBILE = /^(?:\+251|251|0)?([79]\d{8})$/;

/**
 * An Ethio Telecom (09…) or Safaricom (07…) mobile number as "+2519…" or
 * "+2517…", or null for anything else: a landline, a foreign number, a typo.
 */
export function ethiopianMobile(value: string | null | undefined): string | null {
  if (!value) return null;
  const match = ET_MOBILE.exec(value.replace(/[\s\-().]/g, ""));
  return match ? `+251${match[1]}` : null;
}

/** "0911 22 33 44", the way a number is written and read out here. */
export function localPhone(value: string): string {
  const mobile = ethiopianMobile(value);
  if (!mobile) return value;
  const local = `0${mobile.slice(4)}`;
  return `${local.slice(0, 4)} ${local.slice(4, 6)} ${local.slice(6, 8)} ${local.slice(8)}`;
}

/** The ways to pay whose account is somebody's phone number. */
const PAID_BY_PHONE = ["telebirr", "cbe_birr"];

/**
 * An account's number as it is read out. A bank's stays as the owner typed
 * it: nine digits of one can look like a phone number without its zero.
 */
export function accountNumber(account: { bank: string; account_number: string }): string {
  return PAID_BY_PHONE.includes(account.bank)
    ? localPhone(account.account_number)
    : account.account_number;
}

/** A tel: link that dials the number from anywhere, abroad included. */
export function telHref(value: string): string {
  return `tel:${ethiopianMobile(value) ?? value.replace(/[^\d+]/g, "")}`;
}

/**
 * The bare Telegram username from "@name", "t.me/name" or the name, or null
 * when it is not one Telegram would accept, so no link leads nowhere.
 */
export function telegramName(value: string | null | undefined): string | null {
  if (!value) return null;
  const name = value
    .trim()
    .replace(/^(?:https?:\/\/)?(?:www\.)?(?:t\.me\/|telegram\.me\/)|^@/i, "")
    .replace(/[/\s]+$/, "");
  return /^[A-Za-z][A-Za-z0-9_]{4,31}$/.test(name) ? name : null;
}
