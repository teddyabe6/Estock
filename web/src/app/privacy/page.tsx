"use client";

import { LegalPage } from "@/components/LegalPage";
import { useAbout } from "@/lib/about";
import { useLanguage } from "@/lib/i18n";
import { privacyPolicy } from "@/lib/legal";

/** What Suqe keeps about people, and what they can ask (Google Play; Proclamation 1321/2024). */
export default function PrivacyPage() {
  const { language } = useLanguage();
  const about = useAbout();
  return <LegalPage doc={privacyPolicy(language, about)} />;
}
