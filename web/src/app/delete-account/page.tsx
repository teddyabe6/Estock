"use client";

import Link from "next/link";

import { LegalPage } from "@/components/LegalPage";
import { useAbout } from "@/lib/about";
import { tr, useLanguage } from "@/lib/i18n";
import { deletionHelp } from "@/lib/legal";

/**
 * How to delete an account, readable without the app: Google Play asks for
 * a web page where somebody can do it without installing anything. Signing
 * in from here leads straight to the form.
 */
export default function DeleteAccountHelpPage() {
  const { language } = useLanguage();
  const about = useAbout();
  return (
    <LegalPage doc={deletionHelp(language, about)}>
      <p>
        <Link className="btn danger" href="/sign-in?next=/more/delete-account">
          {tr("Sign in to delete your account")}
        </Link>
      </p>
      <p className="sub">
        {tr("Cannot sign in?")} <Link href="/forgot-password">{tr("Choose a new password")}</Link>
      </p>
    </LegalPage>
  );
}
