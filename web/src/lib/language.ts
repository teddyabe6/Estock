/**
 * The two languages, in a module the server can read as well as the browser:
 * the root layout works out which one to draw the first page in.
 */

export type Language = "en" | "am";

/** Each language by its own name, the way it is offered to somebody who reads it. */
export const LANGUAGES: ReadonlyArray<{ code: Language; name: string }> = [
  { code: "en", name: "English" },
  { code: "am", name: "አማርኛ" },
];

/**
 * The choice is kept twice: in this cookie, so the server draws the very
 * first page in it instead of flashing English, and in the browser's
 * storage, which outlives a cookie that was cleared.
 */
export const LANGUAGE_COOKIE = "suqe-language";

/** What a link says to be read in a language: ?lang=am (see middleware.ts). */
export const LANGUAGE_PARAM = "lang";

export function isLanguage(value: unknown): value is Language {
  return value === "en" || value === "am";
}
