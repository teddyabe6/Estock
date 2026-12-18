"use client";

import { LegalPage } from "@/components/LegalPage";
import { useAbout } from "@/lib/about";
import { useLanguage } from "@/lib/i18n";
import { termsOfUse } from "@/lib/legal";

/** The agreement between a shop and whoever runs Suqe. */
export default function TermsPage() {
  const { language } = useLanguage();
  const about = useAbout();
  return <LegalPage doc={termsOfUse(language, about)} />;
}
