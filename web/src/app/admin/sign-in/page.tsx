"use client";

/**
 * Signing in to the platform console: the password, then the second step.
 *
 * The console reaches every shop, so the password is not enough. The first
 * time, the operator scans a square with an authenticator app and confirms
 * it with one code, and is handed recovery codes for a lost phone — shown
 * this once. After that, each sign-in asks for the app's current code.
 */

import { useRouter } from "next/navigation";
import { Fragment, useEffect, useState } from "react";

import { Alert, Field } from "@/components/ui";
import type { AdminSecondStep } from "@/lib/admin";
import { useAdmin } from "@/lib/adminSession";

type Setup = Extract<AdminSecondStep, { second_step: "setup" }>;

type Stage =
  | { name: "password" }
  | { name: "code" }
  | { name: "setup"; setup: Setup }
  | { name: "recovery"; codes: string[] };

export default function AdminSignInPage() {
  const { signIn, finishSecondStep, admin } = useAdmin();
  const router = useRouter();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [code, setCode] = useState("");
  const [stage, setStage] = useState<Stage>({ name: "password" });
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [kept, setKept] = useState(false);

  // Already signed in: straight to the console — but not while the
  // recovery codes, shown only once, are on the screen.
  useEffect(() => {
    if (admin && stage.name !== "recovery") router.replace("/admin");
  }, [admin, router, stage.name]);

  async function attempt(action: () => Promise<void>) {
    setBusy(true);
    setError(null);
    try {
      await action();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Could not sign in");
    } finally {
      setBusy(false);
    }
  }

  function onPassword(event: React.FormEvent) {
    event.preventDefault();
    void attempt(async () => {
      const next = await signIn(email, password);
      if (next === null) return router.replace("/admin");
      setCode("");
      setStage(next.second_step === "setup" ? { name: "setup", setup: next } : { name: "code" });
    });
  }

  function onCode(event: React.FormEvent) {
    event.preventDefault();
    void attempt(async () => {
      if (stage.name === "setup") {
        const codes = await finishSecondStep(stage.setup.setup_token, code.trim());
        setStage({ name: "recovery", codes });
        return;
      }
      const next = await signIn(email, password, code.trim());
      if (next === null) router.replace("/admin");
    });
  }

  return (
    <div className="auth">
      <div className="card">
        <h1>Platform console</h1>

        {stage.name === "password" && (
          <>
            <p className="sub">
              For the operator of this platform. A shop owner signs in on the{" "}
              <a href="/sign-in">main sign-in page</a> instead — this is a separate
              account.
            </p>
            <Alert>{error}</Alert>
            <form onSubmit={onPassword}>
              <Field label="Email">
                <input
                  type="email"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  autoComplete="email"
                  required
                />
              </Field>
              <Field label="Password">
                <input
                  type="password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  autoComplete="current-password"
                  required
                />
              </Field>
              <button type="submit" disabled={busy} style={{ width: "100%" }}>
                {busy ? "Signing in…" : "Sign in"}
              </button>
            </form>
          </>
        )}

        {stage.name === "setup" && (
          <>
            <p className="sub">
              The console reaches every shop, so it asks for a second step after the
              password: a code from an authenticator app on your phone, such as Google
              Authenticator, Microsoft Authenticator or Aegis.
            </p>
            <ol className="second-step-how">
              <li>Open the app and add an account by scanning this square.</li>
              <li>Type the six-digit code the app then shows.</li>
            </ol>
            {/* An image the server drew; nothing on this page fetches it. */}
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img
              className="second-step-qr"
              src={stage.setup.qr_svg}
              alt="Square to scan with an authenticator app"
              width={220}
              height={220}
            />
            <p className="muted second-step-key">
              Cannot scan? Enter this key in the app instead:{" "}
              <code>
                {(stage.setup.secret.match(/.{1,4}/g) ?? []).map((group, index) => (
                  <Fragment key={index}>
                    {index ? " " : null}
                    <span style={{ whiteSpace: "nowrap" }}>{group}</span>
                  </Fragment>
                ))}
              </code>
            </p>
            <Alert>{error}</Alert>
            <CodeForm code={code} setCode={setCode} busy={busy} onSubmit={onCode} label="Code from the app" action="Turn it on" />
          </>
        )}

        {stage.name === "code" && (
          <>
            <p className="sub">
              Type the six-digit code your authenticator app shows for Suqe. Lost the
              phone? A recovery code works here too, once each.
            </p>
            <Alert>{error}</Alert>
            <CodeForm code={code} setCode={setCode} busy={busy} onSubmit={onCode} label="Code" action="Sign in" />
            <button
              type="button"
              className="link"
              onClick={() => {
                setStage({ name: "password" });
                setError(null);
              }}
            >
              Use another account
            </button>
          </>
        )}

        {stage.name === "recovery" && (
          <>
            <p className="sub">
              The second step is on. If the phone with the app is ever lost, each of
              these codes opens the console once in place of the app&apos;s code. Keep
              them somewhere safe, away from the phone: they are shown only now.
            </p>
            <ul className="recovery-codes">
              {stage.codes.map((each) => (
                <li key={each}>
                  <code>{each}</code>
                </li>
              ))}
            </ul>
            <div className="row" style={{ gap: 8, margin: "8px 0 16px" }}>
              <button
                type="button"
                className="secondary"
                onClick={() => void navigator.clipboard?.writeText(stage.codes.join("\n"))}
              >
                Copy the codes
              </button>
            </div>
            <label className="recovery-kept">
              <input type="checkbox" checked={kept} onChange={(e) => setKept(e.target.checked)} />
              I have kept these codes somewhere safe
            </label>
            <button
              type="button"
              disabled={!kept}
              style={{ width: "100%", marginTop: 12 }}
              onClick={() => router.replace("/admin")}
            >
              Go to the console
            </button>
          </>
        )}
      </div>
    </div>
  );
}

function CodeForm({
  code,
  setCode,
  busy,
  onSubmit,
  label,
  action,
}: {
  code: string;
  setCode: (code: string) => void;
  busy: boolean;
  onSubmit: (event: React.FormEvent) => void;
  label: string;
  action: string;
}) {
  return (
    <form onSubmit={onSubmit}>
      <Field label={label}>
        <input
          value={code}
          onChange={(e) => setCode(e.target.value)}
          inputMode="text"
          autoComplete="one-time-code"
          autoFocus
          required
          maxLength={32}
          aria-label={label}
        />
      </Field>
      <button type="submit" disabled={busy || code.trim() === ""} style={{ width: "100%" }}>
        {busy ? "Checking…" : action}
      </button>
    </form>
  );
}
