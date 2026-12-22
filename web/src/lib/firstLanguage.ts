import { cookies, headers } from "next/headers";

import { LANGUAGE_COOKIE, isLanguage, type Language } from "./language";

/**
 * The language to draw the first page in: the one chosen on this computer
 * before, which the cookie carries — or that a link asked for, which
 * middleware.ts puts there; otherwise the browser's own, so a browser set to
 * Amharic opens in Amharic. For the server only.
 */
export async function firstLanguage(): Promise<Language> {
  const chosen = (await cookies()).get(LANGUAGE_COOKIE)?.value;
  if (isLanguage(chosen)) return chosen;
  const asked = (await headers()).get("accept-language") ?? "";
  return /^\s*am\b/i.test(asked) ? "am" : "en";
}
