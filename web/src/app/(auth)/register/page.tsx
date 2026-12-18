"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";

import { ApiError, api, setToken, type PhoneCodeSent, type SignUpNeeds } from "@/lib/api";
import { useSession } from "@/lib/session";
import { Alert, Field } from "@/components/ui";
import { tr, trRich } from "@/lib/i18n";
import { ethiopianMobile } from "@/lib/phone";

type Sent = Extract<PhoneCodeSent, { required: true }> & { phone: string };

/**
 * Registration collects only what is needed to start: the business, the owner,
 * a phone number or an email to sign in with, and a password. The first
 * branch is created automatically (PRD 6).
 *
 * The phone number has to be an Ethio Telecom (09…) or Safaricom (07…)
 * mobile. While the platform asks new shops to confirm it, the number is
 * needed and a second step asks for the code the SMS brought, so nobody opens
 * a shop with a number that is not theirs, or that reaches nobody.
 */
export default function RegisterPage() {
  const router = useRouter();
  const { refresh } = useSession();
  const [form, setForm] = useState({
    business_name: "",
    full_name: "",
    email: "",
    password: "",
    phone: "",
  });
  const [needs, setNeeds] = useState<SignUpNeeds | null>(null);
  const [sent, setSent] = useState<Sent | null>(null);
  const [code, setCode] = useState("");
  // The proof that a number was confirmed, kept so that fixing something
  // else on the form does not cost a second SMS.
  const [verified, setVerified] = useState<{ phone: string; token: string } | null>(null);
  const [resendAt, setResendAt] = useState(0);
  const [now, setNow] = useState(() => Date.now());
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    api
      .signUpNeeds()
      .then(setNeeds)
      .catch(() => setNeeds(null));
  }, []);

  // The countdown to "Send the code again".
  useEffect(() => {
    if (!sent) return;
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, [sent]);

  const needsMobile = needs?.verify_phone ?? false;
  const closed = needs?.open === false;
  // How long the shop is free, from the server: in months when it is whole
  // months, and nothing at all when the server has not said.
  const trialDays = needs?.trial_days ?? 0;
  const freeFor =
    trialDays >= 60 && trialDays % 30 === 0
      ? tr("Free for {count} months.", { count: trialDays / 30 })
      : trialDays > 0
        ? tr("Free for {count} days.", { count: trialDays })
        : null;
  const waitSeconds = Math.max(0, Math.ceil((resendAt - now) / 1000));

  function update(key: keyof typeof form) {
    return (event: React.ChangeEvent<HTMLInputElement>) =>
      setForm((prev) => ({ ...prev, [key]: event.target.value }));
  }

  function say(cause: unknown) {
    setError(cause instanceof Error ? cause.message : tr("Could not create the account"));
  }

  async function createBusiness(phone: string | null, token?: string) {
    const result = await api.register({
      business_name: form.business_name,
      full_name: form.full_name,
      password: form.password,
      phone: phone ?? undefined,
      email: form.email.trim() || undefined,
      phone_token: token,
    });
    setToken(result.access_token);
    await refresh();
    router.replace("/");
  }

  async function onSubmit(event: React.FormEvent) {
    event.preventDefault();
    setError(null);
    const typed = form.phone.trim();
    const phone = typed ? ethiopianMobile(typed) : null;
    if (typed && !phone) {
      setError(tr("Use an Ethio Telecom (09…) or Safaricom (07…) mobile number, like 0911 22 33 44"));
      return;
    }
    if (needsMobile && !phone) {
      setError(tr("A mobile number is needed to open a shop"));
      return;
    }
    if (!phone && !form.email.trim()) {
      setError(tr("Give a phone number or an email to sign in with"));
      return;
    }
    setBusy(true);
    try {
      const proof = phone && verified?.phone === phone ? verified.token : undefined;
      if (phone && !proof) {
        const answer = await api.sendPhoneCode(phone);
        if (answer.required) {
          setSent({ ...answer, phone });
          setCode("");
          setResendAt(Date.now() + answer.resend_in_seconds * 1000);
          setNow(Date.now());
          return;
        }
      }
      await createBusiness(phone, proof);
    } catch (cause) {
      // A proof that has run out is asked for again on the next try.
      if (cause instanceof ApiError && cause.code === "phone_not_verified") setVerified(null);
      say(cause);
    } finally {
      setBusy(false);
    }
  }

  async function onConfirm(event: React.FormEvent) {
    event.preventDefault();
    if (!sent) return;
    setError(null);
    setBusy(true);
    try {
      const proof = await api.verifyPhoneCode(sent.phone, code.trim());
      setVerified({ phone: sent.phone, token: proof.phone_token });
      try {
        await createBusiness(sent.phone, proof.phone_token);
      } catch (cause) {
        // The number is confirmed; what is wrong is on the form, so back to it.
        setSent(null);
        throw cause;
      }
    } catch (cause) {
      say(cause);
    } finally {
      setBusy(false);
    }
  }

  async function resend() {
    if (!sent) return;
    setError(null);
    setBusy(true);
    try {
      const answer = await api.sendPhoneCode(sent.phone);
      if (answer.required) {
        setSent({ ...answer, phone: sent.phone });
        setCode("");
        setResendAt(Date.now() + answer.resend_in_seconds * 1000);
        setNow(Date.now());
      }
    } catch (cause) {
      say(cause);
    } finally {
      setBusy(false);
    }
  }

  if (sent) {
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

          <form onSubmit={onConfirm}>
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
            <button type="submit" disabled={busy || code.length < 6} style={{ width: "100%" }}>
              {busy ? tr("Creating…") : tr("Confirm and create business")}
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
        </div>
      </div>
    );
  }

  return (
    <div className="auth">
      <div className="card">
        <h1>{tr("Create your business")}</h1>
        <p className="sub">
          {tr("Takes a minute. Your first branch is set up for you — you can rename it and add more later.")}
        </p>
        {freeFor && !closed && (
          <p className="sub">
            <strong>{freeFor}</strong>
          </p>
        )}

        {closed && (
          <Alert>
            {tr("This platform is not accepting new businesses at the moment. Contact the operator to be set up.")}
          </Alert>
        )}
        <Alert>{error}</Alert>

        <form onSubmit={onSubmit}>
          <Field label={tr("Business name")}>
            <input value={form.business_name} onChange={update("business_name")} required />
          </Field>
          <Field label={tr("Your name")}>
            <input value={form.full_name} onChange={update("full_name")} required />
          </Field>
          <Field
            label={needsMobile ? tr("Mobile number") : tr("Phone number")}
            hint={needsMobile ? tr("we send a code by SMS to check it") : tr("you can sign in with it")}
            help={tr("Ethio Telecom (09…) or Safaricom (07…)")}
          >
            <input
              value={form.phone}
              onChange={update("phone")}
              placeholder="0911 22 33 44"
              inputMode="tel"
              autoComplete="tel"
              required={needsMobile}
            />
          </Field>
          <Field
            label={tr("Email")}
            hint={needsMobile ? tr("optional") : tr("optional if you gave a phone number")}
          >
            <input
              type="email"
              value={form.email}
              onChange={update("email")}
              autoComplete="email"
            />
          </Field>
          <Field label={tr("Password")} hint={tr("at least 8 characters")}>
            <input
              type="password"
              value={form.password}
              onChange={update("password")}
              autoComplete="new-password"
              minLength={8}
              required
            />
          </Field>
          <p className="sub" style={{ fontSize: "0.85rem" }}>
            {trRich("By creating a business, you agree to the {terms} and the {privacy}.", {
              terms: (
                <Link href="/terms" target="_blank">
                  {tr("terms of use")}
                </Link>
              ),
              privacy: (
                <Link href="/privacy" target="_blank">
                  {tr("privacy policy")}
                </Link>
              ),
            })}
          </p>
          <button type="submit" disabled={busy || closed} style={{ width: "100%" }}>
            {busy ? tr("Creating…") : tr("Create business")}
          </button>
        </form>

        <p className="sub" style={{ marginTop: 16, marginBottom: 0 }}>
          {trRich("Already registered? {link}", {
            link: <Link href="/sign-in">{tr("Sign in")}</Link>,
          })}
        </p>
      </div>
    </div>
  );
}
