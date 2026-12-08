"use client";

import { BrandLockup, BrandMark } from "@/components/Brand";
import { LanguageSwitch } from "@/components/LanguageSwitch";
import { tr, useLanguage } from "@/lib/i18n";

/**
 * Everything before signing in — signing in, opening a shop, a forgotten
 * password, an invitation — beside what ሱቄ is, on a screen wide enough for
 * both. On a phone the name sits above the form instead.
 *
 * A route group, so the pages keep their addresses (/sign-in, /register…).
 * The language switch sits in the corner, where somebody who reads only
 * Amharic looks first.
 */
export default function AuthLayout({ children }: { children: React.ReactNode }) {
  const { language } = useLanguage();
  return (
    <div className="auth-frame">
      <aside className="auth-brand">
        <div className="auth-brand-inner">
          <div className="auth-lockup">
            <BrandMark size={64} />
            <div>
              <span className="name" lang="am">
                ሱቄ
              </span>
              <span className="latin" lang="en">
                Suqe
              </span>
            </div>
          </div>
          <p className="auth-pitch" lang="am">
            ሱቅዎን በስልክዎ ያስተዳድሩ
          </p>
          {/* The line above is already Amharic; in English it is said again
              for those who read only English. */}
          {language === "en" && (
            <p className="auth-pitch-en">Run your shop from your phone, and from your computer.</p>
          )}
          <ul className="auth-points">
            <li>{tr("Sales and receipts, for cash or on credit")}</li>
            <li>{tr("Stock in every branch, with a warning before it runs out")}</li>
            <li>{tr("Proformas, an online shop, and who owes what")}</li>
          </ul>
        </div>
      </aside>
      <div className="auth-side">
        <LanguageSwitch className="auth-lang" />
        <div className="auth-compact">
          <BrandLockup size={40} />
        </div>
        {children}
      </div>
    </div>
  );
}
