import type { Metadata } from "next";
import type { ReactNode } from "react";

import { firstLanguage } from "@/lib/firstLanguage";

/**
 * What a chat shows of a customer's link, and what a search engine keeps:
 * that it is a page of what somebody owes, and nothing of who or how much.
 * The address is the key to it, so it is not told to the pages it leads to.
 */
export async function generateMetadata(): Promise<Metadata> {
  const said =
    (await firstLanguage()) === "am"
      ? { title: "የእርስዎ ዱቤ", description: "የወሰዱት፣ የከፈሉትና የቀረዎት።" }
      : { title: "What is left to pay", description: "What you took, what you paid and what is left." };
  return { ...said, robots: { index: false, follow: false }, referrer: "no-referrer" };
}

export default function DebtPageLayout({ children }: { children: ReactNode }) {
  return children;
}
