/** What goods are called here: the same as the phone's Product.shownName. */

import { currentLanguage } from "@/lib/i18n";

const ETHIOPIC = /[\u1200-\u137f]/;

/**
 * Of its two names the one in the page's own letters, for a shop types ስኳር in
 * either box and "Sugar" in the other; with its kind where it has several.
 */
export function nameOf(goods: {
  name: string;
  local_name?: string | null;
  variant_name?: string | null;
}): string {
  const inAmharic = currentLanguage() === "am";
  const name =
    [goods.name, goods.local_name].find((one) => one && ETHIOPIC.test(one) === inAmharic) ??
    goods.name;
  return goods.variant_name ? `${name} — ${goods.variant_name}` : name;
}
