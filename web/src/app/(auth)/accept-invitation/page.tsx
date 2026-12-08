"use client";

import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useState } from "react";

import { Alert, Field } from "@/components/ui";
import { api, setToken } from "@/lib/api";
import { describeError, useSession } from "@/lib/session";
import { tr } from "@/lib/i18n";

/**
 * Where a staff invitation lands (PRD 6). Someone who already has a Suqe
 * account keeps their password; a new person chooses one here.
 */
export default function AcceptInvitationPage() {
  return (
    <Suspense fallback={<div className="auth"><p className="muted">{tr("Loading…")}</p></div>}>
      <AcceptInvitation />
    </Suspense>
  );
}

function AcceptInvitation() {
  const params = useSearchParams();
  const router = useRouter();
  const { refresh } = useSession();
  const token = params.get("token") ?? "";
  const [existing, setExisting] = useState(false);
  const [fullName, setFullName] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function onSubmit(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const result = await api.acceptInvitation({
        token,
        password: existing ? undefined : password,
        full_name: fullName || undefined,
      });
      setToken(result.access_token);
      await refresh();
      router.replace("/");
    } catch (cause) {
      setError(describeError(cause, tr("Could not accept the invitation")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="auth">
      <div className="card">
        <h1>{tr("Join the team")}</h1>
        <p className="sub">{tr("You have been invited to work in a business on Suqe.")}</p>
        <Alert>{!token ? tr("This link is missing its token.") : error}</Alert>
        <form onSubmit={onSubmit}>
          <label className="toggle">
            <input type="checkbox" checked={existing} onChange={(e) => setExisting(e.target.checked)} />
            <span>{tr("I already have a Suqe account with this email")}</span>
          </label>
          {!existing && (
            <>
              <Field label={tr("Your name")} hint={tr("optional")}>
                <input value={fullName} onChange={(e) => setFullName(e.target.value)} />
              </Field>
              <Field label={tr("Choose a password")} hint={tr("at least 8 characters")}>
                <input
                  type="password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  autoComplete="new-password"
                  minLength={8}
                  required
                />
              </Field>
            </>
          )}
          <button type="submit" disabled={busy || !token} style={{ width: "100%" }}>
            {busy ? tr("Joining…") : tr("Accept invitation")}
          </button>
        </form>
        <p className="sub" style={{ marginTop: 16, marginBottom: 0 }}>
          <Link href="/sign-in">{tr("Sign in instead")}</Link>
        </p>
      </div>
    </div>
  );
}
