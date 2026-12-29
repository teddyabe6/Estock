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
import {
  adminApi,
  type AppVersions,
  type EveningBot,
  type PlatformProfile,
  type PlatformSwitch,
} from "@/lib/admin";
import { useAdmin, useAdminCall } from "@/lib/adminSession";
import { localPhone } from "@/lib/phone";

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
    owner_download_url: "",
    reason: "",
  });

  const [evening, setEvening] = useState<EveningBot | null>(null);
  const [profile, setProfile] = useState<PlatformProfile | null>(null);
  const [contact, setContact] = useState({
    operator_name: "",
    support_phone: "",
    support_telegram: "",
    support_email: "",
    show_tax_notice: true,
    reason: "",
  });

  const load = useCallback(async () => {
    try {
      const [settings, apps, about, bot] = await Promise.all([
        adminApi.settings(),
        adminApi.appVersions(),
        adminApi.profile(),
        adminApi.eveningBot(),
      ]);
      setSwitches(settings.settings);
      setEvening(bot);
      setVersions(apps);
      setProfile(about);
      setContact({
        operator_name: about.operator_name ?? "",
        support_phone: about.support_phone ? localPhone(about.support_phone) : "",
        support_telegram: about.support_telegram ?? "",
        support_email: about.support_email ?? "",
        show_tax_notice: about.show_tax_notice,
        reason: "",
      });
      setDraft({
        minimum_version: apps.minimum_version ?? "",
        latest_version: apps.latest_version ?? "",
        blocked_versions: apps.blocked_versions.join(", "),
        download_url: apps.download_url ?? "",
        owner_download_url: apps.owner_download_url ?? "",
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

  async function saveContact() {
    if (
      !contact.show_tax_notice &&
      profile?.show_tax_notice &&
      !window.confirm(
        "Receipts and proformas will no longer say they are not tax receipts. Do this only once an " +
          "accountant has confirmed they meet what the tax authority requires. Continue?",
      )
    ) {
      return;
    }
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await adminApi.setProfile(contact);
      setNotice("Support and legal details saved. The apps show them from the next page they open.");
      await load();
    } catch (cause) {
      setError(describe(cause, "Could not save the support details"));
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
          `${result.shops_erased ?? 0} shop(s) erased`,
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
        <div className="card-title">Support and legal</div>
        <p className="muted" style={{ marginTop: 0 }}>
          Shown on the sign-in and password pages, in the apps&apos; help, and in the privacy policy and terms, so
          somebody who is stuck always has a way to reach you. The name is who runs Suqe: the privacy policy
          names it as responsible for the data. Leave a box empty to hide that way of contact.
        </p>
        {profile === null ? (
          <p className="muted">Loading…</p>
        ) : (
          <>
            <Field label="Who runs Suqe" hint="a person or company name; empty shows “Suqe”">
              <input
                value={contact.operator_name}
                placeholder="Suqe"
                onChange={(e) => setContact({ ...contact, operator_name: e.target.value })}
              />
            </Field>
            <div className="grid">
              <Field label="Support phone" hint="the number shops call">
                <input
                  value={contact.support_phone}
                  placeholder="0911 22 33 44"
                  inputMode="tel"
                  onChange={(e) => setContact({ ...contact, support_phone: e.target.value })}
                />
              </Field>
              <Field label="Support Telegram" hint="username or t.me link">
                <input
                  value={contact.support_telegram}
                  placeholder="suqe_support"
                  onChange={(e) => setContact({ ...contact, support_telegram: e.target.value })}
                />
              </Field>
              <Field label="Support email">
                <input
                  value={contact.support_email}
                  placeholder="help@example.com"
                  inputMode="email"
                  onChange={(e) => setContact({ ...contact, support_email: e.target.value })}
                />
              </Field>
            </div>
            <Toggle
              label="Say “This is not a tax receipt” on receipts and proformas"
              hint="Keep this on until an accountant confirms what an Ethiopian receipt must carry."
              checked={contact.show_tax_notice}
              onChange={(value) => setContact({ ...contact, show_tax_notice: value })}
            />
            <Field label="Why" hint="kept in the activity log">
              <input
                value={contact.reason}
                placeholder="e.g. new support line"
                onChange={(e) => setContact({ ...contact, reason: e.target.value })}
              />
            </Field>
            <div className="row">
              <button type="button" onClick={() => void saveContact()} disabled={busy}>
                {busy ? "Saving…" : "Save support and legal details"}
              </button>
              {profile.updated_at && (
                <span className="muted">Last saved {new Date(profile.updated_at).toLocaleString()}</span>
              )}
            </div>
          </>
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
            <Field
              label="Owner's app link"
              hint="the app that reads the bank's messages, for the payment check; Settings shows it to shop owners"
            >
              <input
                value={draft.owner_download_url}
                placeholder="https://"
                inputMode="url"
                onChange={(e) => setDraft({ ...draft, owner_download_url: e.target.value })}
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
        <div className="card-title">Evening message on Telegram</div>
        <p className="muted" style={{ marginTop: 0 }}>
          Each evening, a bot tells the owners and managers who asked for it how their shop&apos;s day went. Only
          the numbers show here: who reads it, and what it says, stays between the shop and its people.
        </p>
        {evening === null ? <p className="muted">Loading…</p> : <Bot state={evening} />}
      </section>

      <section className="card">
        <div className="card-title">Scheduled work</div>
        <p className="muted" style={{ marginTop: 0 }}>
          The background worker runs this every day: it raises the next invoices,
          lapses subscriptions whose paid period has run out, expires trials, warns
          owners whose trial is ending, sends low-stock alerts, and erases the shops
          whose only owner deleted their account once their 30 days are over. Running
          it here does the same thing now. It is safe to run twice.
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

/** Whether the evening message can go out, and what to do when it cannot. */
function Bot({ state }: { state: EveningBot }) {
  const { bot } = state;
  const at = (when: string | null) => (when ? new Date(when).toLocaleString() : "never");
  if (!bot) {
    return state.is_set_up ? (
      <p style={{ margin: 0 }}>
        The server has the bot&apos;s key, but has not reached Telegram with it yet. That takes a minute after
        it is set up. If this stays, look at the worker, in /opt/suqe/deploy:{" "}
        <code>sudo docker compose logs --tail 30 worker</code>
      </p>
    ) : (
      <p style={{ margin: 0 }}>
        There is no bot yet, so shops read it in the app only. Make one with @BotFather on Telegram, then run
        this on the server: <code>sudo bash /opt/suqe/deploy/telegram.sh</code>
      </p>
    );
  }
  return (
    <>
      {!bot.is_working && (
        <Alert kind="warn">
          Telegram and the server do not hear each other
          {bot.trouble_since ? ` since ${at(bot.trouble_since)}` : ""}.
          {bot.trouble ? ` ${bot.trouble.replace(/\.?$/, ".")}` : ""} Last heard: {at(bot.heard_at)}.
        </Alert>
      )}
      <dl className="facts">
        <div>
          <dt>Bot</dt>
          <dd>
            <a href={`https://t.me/${bot.username}`} target="_blank" rel="noreferrer">
              @{bot.username}
            </a>{" "}
            ({bot.name})
          </dd>
        </div>
        <div>
          <dt>State</dt>
          <dd>{bot.is_working ? "Working" : "Not working"}</dd>
        </div>
        <div>
          <dt>Read by</dt>
          <dd>
            {state.readers} {state.readers === 1 ? "person" : "people"} in {state.shops}{" "}
            {state.shops === 1 ? "shop" : "shops"}
          </dd>
        </div>
      </dl>
    </>
  );
}
