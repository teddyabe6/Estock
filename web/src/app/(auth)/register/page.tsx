"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";

import { api, setToken } from "@/lib/api";
import { useSession } from "@/lib/session";
import { Alert, Field } from "@/components/ui";
import { tr, trRich } from "@/lib/i18n";

/**
 * Registration collects only what is needed to start: the business, the owner,
 * a phone number or an email to sign in with, and a password. The first
 * branch is created automatically (PRD 6).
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
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  function update(key: keyof typeof form) {
    return (event: React.ChangeEvent<HTMLInputElement>) =>
      setForm((prev) => ({ ...prev, [key]: event.target.value }));
  }

  async function onSubmit(event: React.FormEvent) {
    event.preventDefault();
    if (!form.phone.trim() && !form.email.trim()) {
      setError(tr("Give a phone number or an email to sign in with"));
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const result = await api.register({
        ...form,
        phone: form.phone.trim() || undefined,
        email: form.email.trim() || undefined,
      });
      setToken(result.access_token);
      await refresh();
      router.replace("/");
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : tr("Could not create the account"));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="auth">
      <div className="card">
        <h1>{tr("Create your business")}</h1>
        <p className="sub">
          {tr("Takes a minute. Your first branch is set up for you — you can rename it and add more later.")}
        </p>

        <Alert>{error}</Alert>

        <form onSubmit={onSubmit}>
          <Field label={tr("Business name")}>
            <input value={form.business_name} onChange={update("business_name")} required />
          </Field>
          <Field label={tr("Your name")}>
            <input value={form.full_name} onChange={update("full_name")} required />
          </Field>
          <Field label={tr("Phone number")} hint={tr("you can sign in with it")}>
            <input
              value={form.phone}
              onChange={update("phone")}
              placeholder="0911 22 33 44"
              inputMode="tel"
              autoComplete="tel"
            />
          </Field>
          <Field label={tr("Email")} hint={tr("optional if you gave a phone number")}>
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
          <button type="submit" disabled={busy} style={{ width: "100%" }}>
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
