"use client";

/**
 * The switches that control the platform itself.
 *
 * Only switches something enforces are here. A toggle nothing reads is worse
 * than no toggle, because it looks like control and is not — which is exactly
 * what the feature-flag table was before these were wired up.
 */

import { useCallback, useEffect, useState } from "react";

import { AdminShell } from "@/components/AdminShell";
import { Alert, Field, PageHead, Toggle } from "@/components/ui";
import { adminApi, type AppVersions, type PlatformSwitch } from "@/lib/admin";
import { useAdmin, useAdminCall } from "@/lib/adminSession";

/** 0.2.0+5 as numbers, to compare; anything else as the oldest version. */
function versionKey(text: string): number[] {
  const match = text.trim().match(/^v?(\d+)\.(\d+)(?:\.(\d+))?(?:\+(\d+))?$/);
  return match ? [1, 2, 3, 4].map((i) => Number(match[i] ?? 0)) : [0, 0, 0, 0];
}

function newer(a: string, b: string): boolean {
  const [x, y] = [versionKey(a), versionKey(b)];
  for (let i = 0; i < 4; i++) if (x[i] !== y[i]) return x[i] > y[i];
  return false;
}

export default function AdminSettingsPage() {
  const { admin, signOut } = useAdmin();
  const describe = useAdminCall(signOut);

  const [switches, setSwitches] = useState<PlatformSwitch[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [jobs, setJobs] = useState<string | null>(null);
  const [versions, setVersions] = useState<AppVersions | null>(null);
  const [draft, setDraft] = useState({
    minimum_version: "",
    latest_version: "",
    blocked_versions: "",
    download_url: "",
    reason: "",
  });

  const load = useCallback(async () => {
    try {
      const [settings, apps] = await Promise.all([adminApi.settings(), adminApi.appVersions()]);
      setSwitches(settings.settings);
      setVersions(apps);
      setDraft({
        minimum_version: apps.minimum_version ?? "",
        latest_version: apps.latest_version ?? "",
        blocked_versions: apps.blocked_versions.join(", "),
        download_url: apps.download_url ?? "",
        reason: "",
      });
      setError(null);
    } catch (cause) {
      setError(describe(cause, "Could not load the platform settings"));
    }
  }, [describe]);

  async function saveVersions() {
    // Ask first only when the change stops phones that work now: a higher
    // minimum, or a version newly stopped.  Lowering or clearing stops nobody.
    const minimum = draft.minimum_version.trim();
    const was = versions?.minimum_version ?? "";
    const already = new Set(versions?.blocked_versions ?? []);
    const stopping =
      (minimum !== "" && (was === "" || newer(minimum, was))) ||
      draft.blocked_versions
        .split(",")
        .map((part) => part.trim())
        .some((part) => part !== "" && !already.has(part));
    if (
      stopping &&
      !window.confirm(
        "Phones on a version you stop will not work until they install the new one. That includes copies " +
          "built before the app said its version. Their unsent sales stay on the phone and go through once " +
          "the new version is installed. Make sure the new version can be downloaded from the link first. Continue?",
      )
    ) {
      return;
    }
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await adminApi.setAppVersions(draft);
      setNotice("Phone app versions saved. Phones pick the change up within a minute.");
      await load();
    } catch (cause) {
      setError(describe(cause, "Could not save the phone app versions"));
    } finally {
      setBusy(false);
    }
  }

  useEffect(() => {
    if (admin) void load();
  }, [admin, load]);

  async function turn(item: PlatformSwitch, enabled: boolean) {
    if (
      item.key === "registration_open" &&
      !enabled &&
      !window.confirm(
        "Closing registration means nobody new can sign themselves up. Shops that already exist are unaffected. Continue?",
      )
    ) {
      return;
    }
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await adminApi.setSwitch(item.key, enabled);
      setNotice(`${item.key.replace(/_/g, " ")} is now ${enabled ? "on" : "off"}.`);
      await load();
    } catch (cause) {
      setError(describe(cause, "Could not change that setting"));
    } finally {
      setBusy(false);
    }
  }

  async function runJobs() {
    setBusy(true);
    setJobs(null);
    try {
      const result = await adminApi.runDailyJobs();
      setJobs(
        [
          `${result.invoices_raised ?? 0} invoice(s) raised`,
          `${result.subscriptions_lapsed ?? 0} subscription(s) lapsed`,
          `${result.trials_expired ?? 0} trial(s) expired`,
          `${result.trials_warned ?? 0} trial warning(s) sent`,
          `${result.low_stock_alerts ?? 0} low-stock alert(s)`,
        ].join(" · "),
      );
    } catch (cause) {
      setError(describe(cause, "Could not run the daily jobs"));
    } finally {
      setBusy(false);
    }
  }

  return (
    <AdminShell>
      <PageHead
        title="Platform settings"
        subtitle="Switches that apply across every shop"
      />

      <Alert>{error}</Alert>
      {notice && <Alert kind="ok">{notice}</Alert>}

      <section className="card">
        <div className="card-title">Switches</div>
        {switches.length === 0 ? (
          <p className="muted">Loading…</p>
        ) : (
          switches.map((item) => (
            <div key={item.key} style={{ marginBottom: 4 }}>
              <Toggle
                label={item.key.replace(/_/g, " ")}
                hint={item.description}
                checked={item.enabled}
                onChange={(value) => void turn(item, value)}
              />
              {!item.set_explicitly && (
                <p className="muted" style={{ margin: "0 0 12px", fontSize: "0.85rem" }}>
                  Never set, so it is the default ({item.default ? "on" : "off"}).
                </p>
              )}
            </div>
          ))
        )}
      </section>

      <section className="card">
        <div className="card-title">Phone app versions</div>
        <p className="muted" style={{ marginTop: 0 }}>
          Every phone says which version of the app it is. Below the minimum, or on a version you stop, it
          shows a screen asking to install the new one and nothing else works until it does. Below the latest
          version it only mentions that a new one is ready. Leave a box empty for no limit. The web app is never
          stopped here.
        </p>
        {versions === null ? (
          <p className="muted">Loading…</p>
        ) : (
          <>
            <div className="grid">
              <Field label="Minimum version" hint="e.g. 0.2.0 — older phones must update">
                <input
                  value={draft.minimum_version}
                  placeholder="No minimum"
                  onChange={(e) => setDraft({ ...draft, minimum_version: e.target.value })}
                />
              </Field>
              <Field label="Latest version" hint="older phones are told a new one is ready">
                <input
                  value={draft.latest_version}
                  placeholder="Not set"
                  onChange={(e) => setDraft({ ...draft, latest_version: e.target.value })}
                />
              </Field>
            </div>
            <Field label="Stop these versions" hint="comma separated: 0.3.0 stops every build of it, 0.3.0+7 one build">
              <input
                value={draft.blocked_versions}
                placeholder="None"
                onChange={(e) => setDraft({ ...draft, blocked_versions: e.target.value })}
              />
            </Field>
            <Field label="Download link" hint="where the update screen sends people">
              <input
                value={draft.download_url}
                placeholder="https://"
                inputMode="url"
                onChange={(e) => setDraft({ ...draft, download_url: e.target.value })}
              />
            </Field>
            <Field label="Why" hint="kept in the activity log">
              <input
                value={draft.reason}
                placeholder="e.g. 0.1 cannot sell in packs"
                onChange={(e) => setDraft({ ...draft, reason: e.target.value })}
              />
            </Field>
            <div className="row">
              <button type="button" onClick={() => void saveVersions()} disabled={busy}>
                {busy ? "Saving…" : "Save phone app versions"}
              </button>
              {versions.updated_at && (
                <span className="muted">Last saved {new Date(versions.updated_at).toLocaleString()}</span>
              )}
            </div>
          </>
        )}
      </section>

      <section className="card">
        <div className="card-title">Scheduled work</div>
        <p className="muted" style={{ marginTop: 0 }}>
          The background worker runs this every day: it raises the next invoices,
          lapses subscriptions whose paid period has run out, expires trials, warns
          owners whose trial is ending and sends low-stock alerts. Running it here does
          the same thing now. It is safe to run twice.
        </p>
        <div className="row">
          <button type="button" className="secondary" onClick={() => void runJobs()} disabled={busy}>
            {busy ? "Running…" : "Run the daily jobs now"}
          </button>
          {jobs && <span className="muted">{jobs}</span>}
        </div>
      </section>
    </AdminShell>
  );
}
