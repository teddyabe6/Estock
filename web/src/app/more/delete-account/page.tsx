"use client";

import Link from "next/link";
import { useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { Alert, Field, PageHead } from "@/components/ui";
import { api, type ShopToErase } from "@/lib/api";
import { shortDate } from "@/lib/format";
import { tr } from "@/lib/i18n";
import { describeError, useSession } from "@/lib/session";

export default function DeleteAccountPage() {
  return (
    <AppShell>
      <DeleteAccount />
    </AppShell>
  );
}

/**
 * Deleting one's own account (Google Play; Proclamation 1321/2024).
 *
 * Says first what goes with it: for somebody who works in a shop, only the
 * account, at once; for a shop's only owner, the shop and its records after
 * a wait they can change their mind in. The password proves it is them.
 */
function DeleteAccount() {
  const { signOut, refresh } = useSession();
  const [preview, setPreview] = useState<{ grace_days: number; shops: ShopToErase[] } | null>(null);
  const [password, setPassword] = useState("");
  const [understood, setUnderstood] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [erased, setErased] = useState(false);
  const [scheduled, setScheduled] = useState<ShopToErase[] | null>(null);

  useEffect(() => {
    api
      .accountDeletion()
      .then(setPreview)
      .catch((cause) => setError(describeError(cause)));
  }, []);

  async function onSubmit(event: React.FormEvent) {
    event.preventDefault();
    setError(null);
    setBusy(true);
    try {
      const outcome = await api.deleteAccount(password);
      if (outcome.erased_now) {
        setErased(true);
      } else {
        setScheduled(outcome.shops);
        await refresh();
      }
    } catch (cause) {
      setError(describeError(cause, tr("Could not delete the account")));
    } finally {
      setBusy(false);
    }
  }

  if (erased) {
    return (
      <>
        <PageHead title={tr("Your account is deleted")} />
        <div className="card">
          <p>{tr("You can no longer sign in. Thank you for using Suqe.")}</p>
          <button type="button" onClick={signOut}>
            {tr("Close")}
          </button>
        </div>
      </>
    );
  }

  if (scheduled) {
    return (
      <>
        <PageHead title={tr("Your shop will be deleted")} />
        <div className="card">
          {scheduled.map((shop) => (
            <p key={shop.id}>
              {tr("{shop} and all its records will be deleted on {date}.", {
                shop: shop.name,
                date: shortDate(shop.erase_on),
              })}
            </p>
          ))}
          <p>{tr("Changed your mind? Press “Keep the shop” at the top of any page before that day.")}</p>
          <Link className="btn secondary" href="/">
            {tr("Back to Home")}
          </Link>
        </div>
      </>
    );
  }

  const shops = preview?.shops ?? [];
  const days = preview?.grace_days ?? 30;

  return (
    <>
      <PageHead title={tr("Delete your account")} />
      <Alert>{error}</Alert>
      <div className="card">
        {shops.length > 0 ? (
          <>
            <p>
              <strong>
                {tr("You are the only owner of {shops}.", { shops: shops.map((s) => s.name).join(", ") })}
              </strong>
            </p>
            <p>{tr("The shop and all its records will be deleted {days} days after you confirm.", { days })}</p>
            <p>{tr("Its online shop closes at once. Until the day, you can keep the shop.")}</p>
            <p className="muted">{tr("Take a copy first: Reports and Credit can download your records.")}</p>
          </>
        ) : (
          <>
            <p>
              <strong>{tr("Your account is deleted at once.")}</strong>
            </p>
            <p>{tr("You leave every shop and can no longer sign in.")}</p>
            <p className="muted">{tr("Your name stays on the sales you made. They are the shop's records.")}</p>
          </>
        )}
        <p className="sub">
          <Link href="/privacy">{tr("Privacy policy")}</Link>
        </p>
      </div>
      <form className="card" onSubmit={onSubmit}>
        <Field label={tr("Your password")} hint={tr("to prove it is you")}>
          <input
            type="password"
            value={password}
            onChange={(event) => setPassword(event.target.value)}
            autoComplete="current-password"
            required
          />
        </Field>
        <label className="toggle">
          <input
            type="checkbox"
            checked={understood}
            onChange={(event) => setUnderstood(event.target.checked)}
          />
          <span>
            {shops.length > 0
              ? tr("I understand my shop will be deleted")
              : tr("I understand this cannot be undone")}
          </span>
        </label>
        <div className="row" style={{ marginTop: 14 }}>
          <button type="submit" className="danger" disabled={busy || !preview || !understood || !password}>
            {busy ? tr("Deleting…") : tr("Delete my account")}
          </button>
          <Link className="btn secondary" href="/more">
            {tr("Cancel")}
          </Link>
        </div>
      </form>
    </>
  );
}
