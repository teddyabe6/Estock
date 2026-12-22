import type { Metadata } from "next";
import { headers } from "next/headers";

import { firstLanguage } from "@/lib/firstLanguage";

import { plain, type Text } from "./index";

/** This site's address as somebody types it: "et.suqe.app". For the server only. */
export async function siteAddress(): Promise<string> {
  const asked = await headers();
  return asked.get("x-forwarded-host") ?? asked.get("host") ?? "suqe";
}

/**
 * A page's title and what is said under it — in the browser's tab, and in
 * the preview Telegram draws when somebody passes the link on.
 */
export async function aboutPage(title: Text, lead: Text): Promise<Metadata> {
  const language = await firstLanguage();
  const name = `${plain(title[language])} · ${language === "am" ? "ሱቄ" : "Suqe"}`;
  const description = plain(lead[language]);
  return { title: name, description, openGraph: { title: name, description, type: "article" } };
}

export const GUIDE_TITLE: Text = { en: "How to use Suqe", am: "የአጠቃቀም መመሪያ" };
export const GUIDE_LEAD: Text = {
  en: "Short steps with pictures, for everyone who works in the shop.",
  am: "በሱቁ ለሚሰሩ ሁሉ፣ አጫጭር ደረጃዎች ከምስል ጋር።",
};
