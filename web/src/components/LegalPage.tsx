"use client";

import Link from "next/link";
import type { ReactNode } from "react";

import { BrandLockup } from "@/components/Brand";
import { LanguageSwitch } from "@/components/LanguageSwitch";
import { NavIcon } from "@/components/NavIcons";
import { SupportContact } from "@/components/SupportContact";
import { tr } from "@/lib/i18n";
import type { LegalDocument } from "@/lib/legal";

/** "Privacy policy · Terms of use": under a sign-in form, a shop and the marketplace. */
export function LegalLinks() {
  return (
    <span className="legal-links">
      <Link href="/privacy">{tr("Privacy policy")}</Link>
      {" · "}
      <Link href="/terms">{tr("Terms of use")}</Link>
    </span>
  );
}

/**
 * "How to use Suqe": the guide, in a tab of its own, so the page somebody
 * is stuck on is still there to try the next step in. With a `topic`, "Read
 * more in the guide", where that is explained; `npm run check:guide` fails on
 * a topic that is not there.
 */
export function GuideLink({ className, topic }: { className?: string; topic?: string }) {
  return (
    <Link
      href={topic ? `/guide/${topic}` : "/guide"}
      target="_blank"
      className={className ?? "guide-link"}
    >
      <NavIcon name="guide" />
      <span>{topic ? tr("Read more in the guide") : tr("How to use Suqe")}</span>
    </Link>
  );
}

/**
 * A page anybody may read, signed in or not: the privacy policy, the terms
 * and the account-deletion help. The language switch is at the top, where
 * somebody who reads only Amharic looks first.
 */
export function LegalPage({ doc, children }: { doc: LegalDocument; children?: ReactNode }) {
  return (
    <div className="legal-frame">
      <header className="legal-head">
        <Link href="/" aria-label={tr("ሱቄ (Suqe) — Home")}>
          <BrandLockup size={34} />
        </Link>
        <LanguageSwitch />
      </header>
      <main className="legal">
        <h1>{doc.title}</h1>
        <p className="muted legal-updated">{doc.updated}</p>
        {doc.sections.map((section) => (
          <section key={section.heading}>
            <h2>{section.heading}</h2>
            {section.paragraphs.map((paragraph) => (
              <p key={paragraph}>{paragraph}</p>
            ))}
          </section>
        ))}
        {children}
      </main>
      <footer className="legal-foot">
        <SupportContact />
        <p className="sub">
          <Link href="/guide">{tr("How to use Suqe")}</Link>
          {" · "}
          <Link href="/privacy">{tr("Privacy policy")}</Link>
          {" · "}
          <Link href="/terms">{tr("Terms of use")}</Link>
          {" · "}
          <Link href="/delete-account">{tr("Delete your account")}</Link>
        </p>
      </footer>
    </div>
  );
}
