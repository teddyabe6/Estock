import type { Metadata } from "next";

import { StackedTables } from "@/components/StackedTables";
import { firstLanguage } from "@/lib/firstLanguage";
import { LanguageProvider } from "@/lib/i18n";
import { SessionProvider } from "@/lib/session";
import "./globals.css";

/** The browser tab says ሱቄ to somebody reading Amharic. */
export async function generateMetadata(): Promise<Metadata> {
  return (await firstLanguage()) === "am"
    ? {
        title: "ሱቄ",
        description: "ሽያጭ፣ ክምችት፣ ዱቤና የኦንላይን ሱቅ — ለኢትዮጵያ ሱቆች።",
      }
    : {
        title: "Suqe",
        description:
          "Shop management, inventory, sales, credit and online catalogue for Ethiopian businesses.",
      };
}

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const language = await firstLanguage();
  // Browser extensions write their own attributes onto <html> and <body>
  // before React starts (LastPass: data-lastpass-safe-prompts-active;
  // Grammarly: data-gr-ext-installed), and React then reports the page as not
  // matching what the server sent. suppressHydrationWarning ignores that for
  // these two tags' own attributes only; everything inside is still checked.
  return (
    <html lang={language} suppressHydrationWarning>
      <body suppressHydrationWarning>
        <SessionProvider>
          <LanguageProvider initial={language}>{children}</LanguageProvider>
        </SessionProvider>
        <StackedTables />
      </body>
    </html>
  );
}
