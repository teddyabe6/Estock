"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";

import { SupportContact } from "@/components/SupportContact";
import { Alert, Field } from "@/components/ui";
import { api, type PhoneCodeSent } from "@/lib/api";
import { tr, trRich } from "@/lib/i18n";
import { ethiopianMobile } from "@/lib/phone";
import { describeError, useSession } from "@/lib/session";

type Sent = Extract<PhoneCodeSent, { required: true }> & { phone: string };

/**
 * A forgotten password (PRD 20). Most people here have a phone and no
 * email, so the phone comes first: a code by SMS, then the new password,
 * then straight in. Email is offered only where the server can send it, and
 * where neither can reach anybody the page says to call support, with the
 * number. The replies never say whether a number or an address has an
 * account.
 */
export default function ForgotPasswordPage() {
  const router = useRouter();
  const { signIn } = useSession();
  const [ways, setWays] = useState<{ sms: boolean; email: boolean } | null>(null);
  const [byEmail, setByEmail] = useState(false);

  const [phone, setPhone] = useState("");
  const [sent, setSent] = useState<Sent | null>(null);
  const [code, setCode] = useState("");
  const [password, setPassword] = useState("");
  const [resendAt, setResendAt] = useState(0);
  const [now, setNow] = useState(() => Date.now());

  const [email, setEmail] = useState("");
  const [done, setDone] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    api
      .resetWays()
      .then((answer) => {
        setWays(answer);
        setByEmail(!answer.sms && answer.email);
      })
      // Unknown: offer the phone, and let its answer say whether it works.
      .catch(() => setWays({ sms: true, email: false }));
  }, []);

  useEffect(() => {
    if (!sent) return;
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, [sent]);

  const waitSeconds = Math.max(0, Math.ceil((resendAt - now) / 1000));

  function codeSent(answer: Extract<PhoneCodeSent, { required: true }>, number: string) {
    setSent({ ...answer, phone: number });
    setCode("");
    setResendAt(Date.now() + answer.resend_in_seconds * 1000);
    setNow(Date.now());
  }

  async function sendCode(event: React.FormEvent) {
    event.preventDefault();
    setError(null);
    const number = ethiopianMobile(phone);
    if (!number) {
      setError(tr("Use an Ethio Telecom (09…) or Safaricom (07…) mobile number, like 0911 22 33 44"));
      return;
    }
    setBusy(true);
    try {
      codeSent(await api.sendResetCode(number), number);
    } catch (cause) {
      setError(describeError(cause, tr("Could not send the code")));
    } finally {
      setBusy(false);
    }
  }

  async function resend() {
    if (!sent) return;
    setError(null);
    setBusy(true);
    try {
      codeSent(await api.sendResetCode(sent.phone), sent.phone);
    } catch (cause) {
      setError(describeError(cause, tr("Could not send the code")));
    } finally {
      setBusy(false);
    }
  }

  async function choosePassword(event: React.FormEvent) {
    event.preventDefault();
    if (!sent) return;
    setError(null);
    setBusy(true);
    try {
      await api.resetPasswordByPhone(sent.phone, code.trim(), password);
    } catch (cause) {
      setError(describeError(cause, tr("Could not change the password")));
      setBusy(false);
      return;
    }
    try {
      await signIn(sent.phone, password);
      router.replace("/");
    } catch {
      // The password is changed; signing in is one step they can take.
      setSent(null);
      setDone(tr("Your password has been changed. Sign in with the new one."));
      setBusy(false);
    }
  }

  async function sendLink(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const result = await api.requestPasswordReset(email);
      setDone(`${result.message} ${result.detail ?? ""}`.trim());
    } catch (cause) {
      setError(describeError(cause, tr("Could not send the reset link")));
    } finally {
      setBusy(false);
    }
  }

  const footer = (
    <>
      <SupportContact />
      <p className="sub" style={{ marginBottom: 0 }}>
        <Link href="/sign-in">{tr("Back to sign in")}</Link>
      </p>
    </>
  );

  if (sent && !done) {
    return (
      <div className="auth">
        <div className="card">
          <h1>{tr("Check your phone")}</h1>
          <p className="sub">
            {trRich("We sent a code by SMS to {phone}. It works for 10 minutes.", {
              phone: <strong className="num">{sent.sent_to}</strong>,
            })}
          </p>
          <Alert>{error}</Alert>
          <form onSubmit={choosePassword}>
            <Field label={tr("Code from the SMS")} hint={tr("6 numbers")}>
              <input
                value={code}
                onChange={(event) => setCode(event.target.value.replace(/\D/g, "").slice(0, 6))}
                inputMode="numeric"
                autoComplete="one-time-code"
                pattern="[0-9]{6}"
                maxLength={6}
                className="code-input"
                aria-label={tr("Code from the SMS")}
                autoFocus
                required
              />
            </Field>
            <Field label={tr("New password")} hint={tr("at least 8 characters")}>
              <input
                type="password"
                value={password}
                onChange={(event) => setPassword(event.target.value)}
                autoComplete="new-password"
                minLength={8}
                required
              />
            </Field>
            <button
              type="submit"
              disabled={busy || code.length < 6 || password.length < 8}
              style={{ width: "100%" }}
            >
              {busy ? tr("Saving…") : tr("Save the new password")}
            </button>
          </form>
          <div className="row" style={{ justifyContent: "space-between", marginTop: 14 }}>
            <button type="button" className="link" onClick={resend} disabled={busy || waitSeconds > 0}>
              {waitSeconds > 0
                ? tr("Send the code again in {seconds} seconds", { seconds: waitSeconds })
                : tr("Send the code again")}
            </button>
            <button
              type="button"
              className="link"
              onClick={() => {
                setSent(null);
                setError(null);
              }}
            >
              {tr("Change the number")}
            </button>
          </div>
          <p className="sub" style={{ marginTop: 14 }}>
            {tr("No SMS after a minute? Check the number, or call support.")}
          </p>
          {footer}
        </div>
      </div>
    );
  }

  const neither = ways !== null && !ways.sms && !ways.email;

  return (
    <div className="auth">
      <div className="card">
        <h1>{tr("Forgot your password?")}</h1>
        <Alert>{error}</Alert>
        {done ? (
          <Alert kind="ok">{done}</Alert>
        ) : neither ? (
          <p className="sub">{tr("Call Suqe support to choose a new password.")}</p>
        ) : byEmail ? (
          <>
            <p className="sub">{tr("Enter your email and we will send a link to choose a new one.")}</p>
            <form onSubmit={sendLink}>
              <Field label={tr("Email")}>
                <input
                  type="email"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  autoComplete="email"
                  required
                />
              </Field>
              <button type="submit" disabled={busy} style={{ width: "100%" }}>
                {busy ? tr("Sending…") : tr("Send reset link")}
              </button>
            </form>
            {ways?.sms && (
              <button type="button" className="link" style={{ marginTop: 12 }} onClick={() => setByEmail(false)}>
                {tr("Use my phone number instead")}
              </button>
            )}
          </>
        ) : (
          <>
            <p className="sub">{tr("Type your phone number. We will send a code by SMS.")}</p>
            <form onSubmit={sendCode}>
              <Field label={tr("Mobile number")} help={tr("Ethio Telecom (09…) or Safaricom (07…)")}>
                <input
                  value={phone}
                  onChange={(event) => setPhone(event.target.value)}
                  placeholder="0911 22 33 44"
                  inputMode="tel"
                  autoComplete="tel"
                  required
                />
              </Field>
              <button type="submit" disabled={busy || ways === null} style={{ width: "100%" }}>
                {busy ? tr("Sending…") : tr("Send the code")}
              </button>
            </form>
            {ways?.email && (
              <button type="button" className="link" style={{ marginTop: 12 }} onClick={() => setByEmail(true)}>
                {tr("Use my email instead")}
              </button>
            )}
          </>
        )}
        {!done && (
          <p className="sub" style={{ marginTop: 16 }}>
            {tr("Work in a shop? The owner can also give you a code. Type it in the Suqe app under “I have a code”.")}
          </p>
        )}
        {footer}
      </div>
    </div>
  );
}
