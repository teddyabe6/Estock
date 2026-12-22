"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";

import { useSession } from "@/lib/session";
import { GuideLink } from "@/components/LegalPage";
import { SupportContact } from "@/components/SupportContact";
import { Alert, Field } from "@/components/ui";
import { tr, trRich } from "@/lib/i18n";

/**
 * Where to go once signed in: the page that sent them here ("?next=" — the
 * delete-account page does), but only a plain path on this site. "//x.com"
 * and "/\\x.com" both lead elsewhere in a browser, so anything but letters,
 * digits, dashes and slashes after a single leading slash is ignored.
 */
function nextPage(): string {
  const next = new URLSearchParams(window.location.search).get("next");
  return next && /^\/(?!\/)[A-Za-z0-9\-_/]*$/.test(next) ? next : "/";
}

export default function SignInPage() {
  const { signIn, session } = useSession();
  const router = useRouter();
  const [who, setWho] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (session) router.replace(nextPage());
  }, [session, router]);

  async function onSubmit(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await signIn(who, password);
      router.replace(nextPage());
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : tr("Could not sign in"));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="auth">
      <div className="card">
        <h1>{tr("Sign in")}</h1>
        <p className="sub">{tr("Manage your shop, stock, sales and credit.")}</p>

        <Alert>{error}</Alert>

        <form onSubmit={onSubmit}>
          <Field label={tr("Email or phone number")}>
            <input
              value={who}
              onChange={(e) => setWho(e.target.value)}
              autoComplete="username"
              // One example, the usual one: both forms on the line were
              // wider than the box on a phone, and the label names both.
              placeholder="0911 22 33 44"
              required
            />
          </Field>
          <Field label={tr("Password")}>
            <input
              type="password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              autoComplete="current-password"
              required
            />
          </Field>
          <button type="submit" disabled={busy} style={{ width: "100%" }}>
            {busy ? tr("Signing in…") : tr("Sign in")}
          </button>
        </form>

        <p className="sub" style={{ marginTop: 16 }}>
          {trRich("New here? {link}", {
            link: <Link href="/register">{tr("Create a business account")}</Link>,
          })}
          <br />
          <Link href="/forgot-password">{tr("Forgot your password?")}</Link>
        </p>
        <p className="sub">
          <GuideLink />
        </p>
        <SupportContact />

        {/* The operator comes here out of habit and then has to remember a
            different URL. The wording makes clear it is not a shop owner's
            door, so nobody tries their shop password against it. */}
        <p className="sub operator-note">
          {trRich("Running this platform? The operator console is a separate account — {link}.", {
            link: <Link href="/admin">{tr("sign in there")}</Link>,
          })}
        </p>
        <p className="sub legal-links">
          <Link href="/privacy">{tr("Privacy policy")}</Link>
          {" · "}
          <Link href="/terms">{tr("Terms of use")}</Link>
        </p>
      </div>
    </div>
  );
}
