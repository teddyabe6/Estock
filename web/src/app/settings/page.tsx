"use client";

/**
 * Business settings: profile and policies, branches, team, the default
 * pricing rule and the subscription (PRD 4, 5, 6, 8.2, 17).
 */

import Link from "next/link";
import { useCallback, useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { PayToSection } from "@/components/PayTo";
import { SupportContact } from "@/components/SupportContact";
import { Alert, Badge, Empty, Field, FilePick, PageHead, Toggle } from "@/components/ui";
import {
  api,
  type Branch,
  type Business,
  type Membership,
  type PaymentCheck,
  type PricingRule,
  type Role,
  type Subscription,
} from "@/lib/api";
import { currencySymbol, dateTime, money, roleDescription, roleName, shortDate, statusLabel, timezoneName } from "@/lib/format";
import { describeError, useSession } from "@/lib/session";
import { countOf, tr } from "@/lib/i18n";
import { shrinkPicture } from "@/lib/pictures";

export default function SettingsPage() {
  return (
    <AppShell>
      <Settings />
    </AppShell>
  );
}

function Settings() {
  const { can } = useSession();
  return (
    <>
      <PageHead title={tr("Settings")} subtitle={tr("Your business, its branches, team and rules")} />
      {can("business:view") && <BusinessSection />}
      {can("business:view") && <PayToSection />}
      {can("branch:view") && <BranchesSection />}
      {can("user:view") && <TeamSection />}
      {can("settings:manage") && <PaymentCheckSection />}
      {can("pricing:manage") && <PricingSection />}
      {can("business:view") && <SubscriptionSection />}
    </>
  );
}

// --------------------------------------------------------------------------- //
// Business profile and policies
// --------------------------------------------------------------------------- //

function BusinessSection() {
  const { can, canWrite, refresh } = useSession();
  const [business, setBusiness] = useState<Business | null>(null);
  const [form, setForm] = useState<Record<string, string>>({});
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);
  const [busy, setBusy] = useState(false);
  const manage = canWrite && can("business:manage");

  useEffect(() => {
    api
      .business()
      .then((b) => {
        setBusiness(b);
        setForm({
          name: b.name,
          phone: b.phone ?? "",
          email: b.email ?? "",
          address: b.address ?? "",
          tin: b.tin ?? "",
          business_type: b.business_type ?? "",
          default_tax_rate: b.default_tax_rate ?? "",
          // Typed as a percentage, kept as a share: 10 here is 0.1000 there.
          max_discount_percent:
            b.max_discount_percent == null ? "" : String(Math.round(Number(b.max_discount_percent) * 10000) / 100),
          reminder_lead_days: String(b.reminder_lead_days),
        });
      })
      .catch((cause) => setError(describeError(cause, tr("Could not load the business"))));
  }, []);

  async function save(event: React.FormEvent) {
    event.preventDefault();
    const most = (form.max_discount_percent ?? "").trim();
    if (most !== "" && !(Number(most) >= 0 && Number(most) <= 100)) {
      setError(tr("Type a number from 0 to 100"));
      return;
    }
    setBusy(true);
    setSaved(false);
    setError(null);
    try {
      const updated = await api.updateBusiness({
        name: form.name,
        phone: form.phone || null,
        email: form.email || null,
        address: form.address || null,
        tin: form.tin || null,
        business_type: form.business_type || null,
        default_tax_rate: form.default_tax_rate || null,
        max_discount_percent: most === "" ? null : (Number(most) / 100).toFixed(4),
        reminder_lead_days: Number(form.reminder_lead_days) || 0,
      });
      setBusiness(updated);
      setSaved(true);
      await refresh();
    } catch (cause) {
      setError(describeError(cause, tr("Could not save")));
    } finally {
      setBusy(false);
    }
  }

  const [logoBusy, setLogoBusy] = useState(false);

  async function changeLogo(file: File | null) {
    if (!file) return;
    setLogoBusy(true);
    setError(null);
    try {
      const { blob, name } = await shrinkPicture(file);
      setBusiness(await api.uploadLogo(blob, name));
    } catch (cause) {
      setError(describeError(cause, tr("Could not upload the logo")));
    } finally {
      setLogoBusy(false);
    }
  }

  async function removeLogo() {
    setLogoBusy(true);
    setError(null);
    try {
      setBusiness(await api.removeLogo());
    } catch (cause) {
      setError(describeError(cause, tr("Could not remove the logo")));
    } finally {
      setLogoBusy(false);
    }
  }

  async function setPolicy(key: keyof Business, value: boolean) {
    if (key === "allow_negative_stock" && value) {
      if (!window.confirm(tr("Allow stock to go below zero? Every negative posting is audited. Most shops should leave this off."))) return;
    }
    try {
      setBusiness(await api.updateBusiness({ [key]: value }));
      // The till reads this one from the session, so it applies at once.
      if (key === "show_related_at_till") await refresh();
    } catch (cause) {
      setError(describeError(cause, tr("Could not save")));
    }
  }

  return (
    <section id="business" className="section-anchor">
      <form className="card" onSubmit={save}>
        <div className="card-title">{tr("Business details")}</div>
        <Alert>{error}</Alert>
        {saved && <Alert kind="ok">{tr("Saved.")}</Alert>}
        <div className="row logo-setting">
          <div className="logo-box">
            {business?.logo_url ? (
              // eslint-disable-next-line @next/next/no-img-element -- served by the API
              <img src={business.logo_url} alt={tr("Your logo")} />
            ) : (
              <span className="muted">{tr("No logo")}</span>
            )}
          </div>
          <div style={{ flex: 1, minWidth: 200 }}>
            <strong>{tr("Logo")}</strong>
            <p className="muted" style={{ margin: "2px 0 8px", fontSize: "0.85rem" }}>
              {tr("Shown at the top of every proforma you send. PNG, JPEG or WebP.")}
            </p>
            {manage && (
              <div className="row">
                <FilePick
                  label={business?.logo_url ? tr("Change logo") : tr("Upload logo")}
                  ariaLabel={business?.logo_url ? tr("Change logo") : tr("Upload logo")}
                  accept="image/png,image/jpeg,image/webp"
                  disabled={logoBusy}
                  onPick={(file) => void changeLogo(file)}
                />
                {business?.logo_url && (
                  <button type="button" className="link" disabled={logoBusy} onClick={() => void removeLogo()}>
                    {tr("Remove logo")}
                  </button>
                )}
              </div>
            )}
          </div>
        </div>
        <div className="grid">
          <Field label={tr("Business name")}>
            <input value={form.name ?? ""} onChange={(e) => setForm({ ...form, name: e.target.value })} required disabled={!manage} />
          </Field>
          <Field label={tr("Phone")}>
            <input value={form.phone ?? ""} onChange={(e) => setForm({ ...form, phone: e.target.value })} inputMode="tel" disabled={!manage} />
          </Field>
          <Field label={tr("Email")}>
            <input type="email" value={form.email ?? ""} onChange={(e) => setForm({ ...form, email: e.target.value })} disabled={!manage} />
          </Field>
          <Field label={tr("Address")}>
            <input value={form.address ?? ""} onChange={(e) => setForm({ ...form, address: e.target.value })} disabled={!manage} />
          </Field>
          <Field label={tr("TIN")} hint={tr("shown on receipts and proformas")}>
            <input value={form.tin ?? ""} onChange={(e) => setForm({ ...form, tin: e.target.value })} disabled={!manage} />
          </Field>
          <Field label={tr("Type of business")} hint={tr("optional")}>
            <input value={form.business_type ?? ""} onChange={(e) => setForm({ ...form, business_type: e.target.value })} disabled={!manage} />
          </Field>
          <Field label={tr("Default tax rate")} hint={tr("0.15 for 15%; blank for none")}>
            <input value={form.default_tax_rate ?? ""} onChange={(e) => setForm({ ...form, default_tax_rate: e.target.value })} inputMode="decimal" disabled={!manage} />
          </Field>
          <Field
            label={tr("Most discount staff can give (%)")}
            hint={tr("a lower price counts too; managers can give more; blank for no limit")}
          >
            <input
              value={form.max_discount_percent ?? ""}
              onChange={(e) => setForm({ ...form, max_discount_percent: e.target.value })}
              inputMode="decimal"
              placeholder={tr("No limit")}
              disabled={!manage}
            />
          </Field>
          <Field label={tr("Remind staff (days before a due date)")}>
            <input value={form.reminder_lead_days ?? "3"} onChange={(e) => setForm({ ...form, reminder_lead_days: e.target.value })} inputMode="numeric" disabled={!manage} />
          </Field>
        </div>
        {business && (
          <p className="muted" style={{ fontSize: "0.85rem" }}>
            {tr("Currency {currency} · timezone {timezone} · status", {
              currency: currencySymbol(business.currency),
              timezone: timezoneName(business.timezone),
            })}{" "}
            <Badge status={business.status} />
          </p>
        )}
        {manage && (
          <button type="submit" disabled={busy}>
            {busy ? tr("Saving…") : tr("Save details")}
          </button>
        )}
      </form>

      {business && manage && (
        <div className="card">
          <div className="card-title">{tr("Policies")}</div>
          <Toggle
            label={tr("A credit sale must name a customer")}
            hint={tr("off allows anonymous credit, which cannot be chased")}
            checked={business.require_customer_for_credit}
            onChange={(v) => void setPolicy("require_customer_for_credit", v)}
          />
          <Toggle
            label={tr("Hide out-of-stock products in the online shop")}
            hint={tr("off shows them as out of stock")}
            checked={business.hide_out_of_stock_online}
            onChange={(v) => void setPolicy("hide_out_of_stock_online", v)}
          />
          <Toggle
            label={tr("Show related products at the till")}
            hint={tr("after an item is added, what goes with it; the online shop always shows them")}
            checked={Boolean(business.show_related_at_till)}
            onChange={(v) => void setPolicy("show_related_at_till", v)}
          />
          {can("settings:manage") && (
            <Toggle
              label={tr("Allow stock to go negative")}
              hint={tr("refused by default; every negative posting is audited")}
              checked={business.allow_negative_stock}
              onChange={(v) => void setPolicy("allow_negative_stock", v)}
            />
          )}
        </div>
      )}
    </section>
  );
}

// --------------------------------------------------------------------------- //
// Branches
// --------------------------------------------------------------------------- //

function BranchesSection() {
  const { can, canWrite, refresh } = useSession();
  const [branches, setBranches] = useState<Branch[]>([]);
  const [name, setName] = useState("");
  const [address, setAddress] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [created, setCreated] = useState<Branch | null>(null);
  const manage = canWrite && can("branch:manage");
  const mayCount = canWrite && can("stock:adjust");

  const load = useCallback(() => api.branches().then(setBranches).catch((c) => setError(describeError(c))), []);

  useEffect(() => {
    void load();
  }, [load]);

  async function add(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    try {
      const branch = await api.createBranch({ name, address: address || undefined });
      setName("");
      setAddress("");
      setCreated(branch);
      await load();
      await refresh();
    } catch (cause) {
      setError(describeError(cause, tr("Could not add the branch")));
    } finally {
      setBusy(false);
    }
  }

  async function setActive(branch: Branch, active: boolean) {
    try {
      await api.updateBranch(branch.id, { name: branch.name, is_active: active });
      await load();
    } catch (cause) {
      setError(describeError(cause, tr("Could not update the branch")));
    }
  }

  return (
    <section id="branches" className="section-anchor card">
      <div className="card-title">{tr("Branches")}</div>
      <Alert>{error}</Alert>
      <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
        {tr("Each branch has its own stock location. Staff can be given one branch, several, or all.")}
      </p>
      <div className="table-wrap">
        <table>
          <thead>
            <tr>
              <th>{tr("Name")}</th>
              <th>{tr("Address")}</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {branches.map((branch) => (
              <tr key={branch.id}>
                <td>
                  {branch.name}
                  {branch.is_default && <span className="badge" style={{ marginLeft: 6 }}>{tr("main")}</span>}
                  {branch.is_active === false && <span className="badge warn" style={{ marginLeft: 6 }}>{tr("inactive")}</span>}
                </td>
                <td className="muted">{branch.address ?? "—"}</td>
                <td className="num">
                  {manage && !branch.is_default && (
                    <button type="button" className="link" onClick={() => void setActive(branch, branch.is_active === false)}>
                      {branch.is_active === false ? tr("Reactivate") : tr("Deactivate")}
                    </button>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {created && (
        <div className="alert ok" role="status" style={{ marginTop: 12 }}>
          <strong>{tr("{branch} is open.", { branch: created.name })}</strong>{" "}
          {tr("Every product is already available there with nothing on hand.")}{" "}
          {mayCount ? (
            <Link href={`/stock?tab=opening&branch=${created.id}`}>
              {tr("Record what is on its shelves →")}
            </Link>
          ) : (
            tr("Someone who can adjust stock needs to record what is on its shelves.")
          )}
        </div>
      )}
      {manage && (
        <form onSubmit={add} className="grid" style={{ marginTop: 12, alignItems: "end" }}>
          <Field label={tr("New branch")}>
            <input value={name} onChange={(e) => setName(e.target.value)} placeholder={tr("e.g. Bole Branch")} required />
          </Field>
          <Field label={tr("Address")} hint={tr("optional")}>
            <input value={address} onChange={(e) => setAddress(e.target.value)} />
          </Field>
          <div className="field">
            <button type="submit" disabled={busy || !name.trim()}>
              {busy ? tr("Adding…") : tr("Add branch")}
            </button>
          </div>
        </form>
      )}
    </section>
  );
}

// --------------------------------------------------------------------------- //
// Team
// --------------------------------------------------------------------------- //

function TeamSection() {
  const { session, can, canWrite } = useSession();
  const [team, setTeam] = useState<Membership[]>([]);
  const [roles, setRoles] = useState<Role[]>([]);
  const [branches, setBranches] = useState<Branch[]>([]);
  const [form, setForm] = useState({ phone: "", email: "", full_name: "", role_name: "salesperson", all_branches: false, branch_ids: [] as string[] });
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<{ text: string; link?: string; code?: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const manage = canWrite && can("user:manage");
  const chosenRole = roles.find((role) => role.name === form.role_name);

  function copy(text: string) {
    void navigator.clipboard?.writeText(text);
    setNotice({ text: tr("Link copied. Send it to them by Telegram, WhatsApp or SMS."), link: text });
  }

  const load = useCallback(async () => {
    try {
      const [members, roleList, branchList] = await Promise.all([api.team(), api.roles(), api.branches()]);
      setTeam(members);
      setRoles(roleList);
      setBranches(branchList);
      if (branchList.length > 0 && form.branch_ids.length === 0) {
        setForm((f) => ({ ...f, branch_ids: [branchList.find((b) => b.is_default)?.id ?? branchList[0].id] }));
      }
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not load the team")));
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  async function invite(event: React.FormEvent) {
    event.preventDefault();
    if (!form.phone.trim() && !form.email.trim()) {
      setError(tr("Give their phone number or email"));
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const created = await api.invite({
        phone: form.phone.trim() || undefined,
        email: form.email.trim() || undefined,
        full_name: form.full_name,
        role_name: form.role_name,
        all_branches: form.all_branches,
        branch_ids: form.all_branches ? [] : form.branch_ids,
      });
      setNotice(
        created.access_code
          ? {
              text: `${tr("{name} has been invited.", { name: form.full_name })} ${
                created.user.phone
                  ? tr("Give them this code. They open the Suqe app, tap “I have a code”, and type their phone number and the code. It works for 7 days.")
                  : tr("They can join with this code once their phone number is added, or with the link.")
              }`,
              code: created.access_code,
              link: created.invitation_url ?? undefined,
            }
          : {
              text: tr("{name} has been invited. Give them this link to finish setting up:", { name: form.full_name }),
              link: created.invitation_url ?? undefined,
            },
      );
      setForm((f) => ({ ...f, phone: "", email: "", full_name: "" }));
      await load();
    } catch (cause) {
      setError(describeError(cause, tr("Could not invite")));
    } finally {
      setBusy(false);
    }
  }

  /** A new code: to join for somebody invited, to reset a password otherwise. */
  async function giveCode(member: Membership) {
    setError(null);
    try {
      const given = await api.giveAccessCode(member.id);
      setNotice({
        text:
          given.access_code_purpose === "reset"
            ? tr("A code for {name} to choose a new password. They open the Suqe app, tap “I have a code”, and type their phone number, this code and a new password. It works until {until}.", {
                name: member.user.full_name,
                until: dateTime(given.access_code_expires_at),
              })
            : tr("A new code for {name} to join. It works until {until}.", {
                name: member.user.full_name,
                until: dateTime(given.access_code_expires_at),
              }),
        code: given.access_code ?? undefined,
      });
      await load();
    } catch (cause) {
      setError(describeError(cause, tr("Could not give a code")));
    }
  }

  async function update(member: Membership, body: Record<string, unknown>) {
    try {
      await api.updateMembership(member.id, body);
      await load();
    } catch (cause) {
      setError(describeError(cause, tr("Could not update")));
    }
  }

  return (
    <section id="team" className="section-anchor card">
      <div className="card-title">{tr("Team")}</div>
      <Alert>{error}</Alert>
      {notice && (
        <Alert kind="ok">
          {notice.text}
          {notice.code && (
            <div style={{ margin: "8px 0" }}>
              <strong style={{ fontSize: "1.5rem", letterSpacing: "0.12em" }} data-testid="access-code">
                {spaced(notice.code)}
              </strong>
            </div>
          )}
          {notice.link && (
            <div style={notice.code ? { fontSize: "0.88rem" } : undefined}>
              {notice.code ? tr("Or, if they use the website, send them this link: ") : " "}
              <code style={{ wordBreak: "break-all" }}>{notice.link}</code>{" "}
              <button type="button" className="link" onClick={() => copy(notice.link!)}>
                {tr("Copy")}
              </button>
            </div>
          )}
        </Alert>
      )}
      <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
        {tr("Roles are bundles of permissions. A salesperson sees no costs or profit; a stock user cannot sell. The server enforces this, not the screen.")}
      </p>
      <div className="table-wrap">
        <table>
          <thead>
            <tr>
              <th data-fold="title">{tr("Person")}</th>
              <th>{tr("Role")}</th>
              <th data-fold="meta">{tr("Branches")}</th>
              <th data-fold="status">{tr("Status")}</th>
              {manage && <th data-fold="actions" />}
            </tr>
          </thead>
          <tbody>
            {team.map((member) => {
              const isMe = member.user.id === session?.user.id;
              return (
                <tr key={member.id}>
                  <td>
                    {member.user.full_name}
                    <div className="muted" style={{ fontSize: "0.82rem" }}>
                      {[member.user.phone, member.user.email].filter(Boolean).join(" · ")}
                    </div>
                  </td>
                  <td>
                    {manage && !isMe ? (
                      <select
                        aria-label={tr("Role of {name}", { name: member.user.full_name })}
                        value={member.role_name}
                        onChange={(e) => void update(member, { role_name: e.target.value })}
                      >
                        {roles.map((role) => (
                          <option key={role.name} value={role.name}>{roleName(role.name)}</option>
                        ))}
                      </select>
                    ) : (
                      roleName(member.role_name)
                    )}
                  </td>
                  <td className="muted">
                    {member.has_all_branches
                      ? tr("All branches")
                      : member.branch_ids.map((id) => branches.find((b) => b.id === id)?.name ?? "…").join(", ") || "—"}
                  </td>
                  <td className="nowrap">
                    <Badge status={member.status === "active" ? "ok" : member.status === "invited" ? "warning" : "muted"} label={statusLabel(member.status)} />
                  </td>
                  {manage && (
                    <td className="num">
                      {member.access_code && (
                        <span className="muted nowrap" title={tr("Good until {until}", { until: dateTime(member.access_code_expires_at) })}>
                          {member.access_code_purpose === "reset" ? tr("Reset code") : tr("Code")}{" "}
                          <strong>{spaced(member.access_code)}</strong>{" "}
                        </span>
                      )}
                      {!isMe && member.status !== "disabled" && (member.status === "invited" || member.role_name !== "owner") && (
                        <button type="button" className="link" onClick={() => void giveCode(member)}>
                          {member.status === "invited" ? tr("New code") : tr("Code for a new password")}
                        </button>
                      )}{" "}
                      {member.invitation_url && (
                        <button type="button" className="link" onClick={() => copy(member.invitation_url!)}>
                          {tr("Copy invite link")}
                        </button>
                      )}{" "}
                      {!isMe && member.status !== "disabled" && (
                        <button type="button" className="link" onClick={() => { if (window.confirm(tr("Stop {name} from signing in?", { name: member.user.full_name }))) void update(member, { status: "disabled" }); }}>
                          {tr("Disable")}
                        </button>
                      )}
                      {!isMe && member.status === "disabled" && (
                        <button type="button" className="link" onClick={() => void update(member, { status: "active" })}>
                          {tr("Reactivate")}
                        </button>
                      )}
                    </td>
                  )}
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>

      {manage && (
        <form onSubmit={invite} style={{ marginTop: 14 }}>
          <div className="card-title">{tr("Invite someone")}</div>
          <div className="grid">
            <Field label={tr("Name")}>
              <input value={form.full_name} onChange={(e) => setForm({ ...form, full_name: e.target.value })} required />
            </Field>
            <Field label={tr("Phone number")} hint={tr("they join with it and a code")}>
              <input value={form.phone} onChange={(e) => setForm({ ...form, phone: e.target.value })} inputMode="tel" placeholder="0911 22 33 44" />
            </Field>
            <Field label={tr("Email")} hint={tr("optional if you gave a phone number")}>
              <input type="email" value={form.email} onChange={(e) => setForm({ ...form, email: e.target.value })} />
            </Field>
            {/* The box holds the role's name; what the role may do is the
                line under it.  Both in the box was a sentence cut off after
                three words on a phone. */}
            <Field
              label={tr("Role")}
              help={chosenRole ? roleDescription(chosenRole.name, chosenRole.description) : undefined}
            >
              <select value={form.role_name} onChange={(e) => setForm({ ...form, role_name: e.target.value })}>
                {roles.map((role) => (
                  <option key={role.name} value={role.name}>
                    {roleName(role.name)}
                  </option>
                ))}
              </select>
            </Field>
          </div>
          <Toggle label={tr("Access to every branch, including ones added later")} checked={form.all_branches} onChange={(v) => setForm({ ...form, all_branches: v })} />
          {!form.all_branches && branches.length > 1 && (
            <div className="row" style={{ marginBottom: 12 }}>
              {branches.map((branch) => (
                <label key={branch.id} className="row" style={{ gap: 6 }}>
                  <input
                    type="checkbox"
                    checked={form.branch_ids.includes(branch.id)}
                    onChange={(e) =>
                      setForm({
                        ...form,
                        branch_ids: e.target.checked ? [...form.branch_ids, branch.id] : form.branch_ids.filter((id) => id !== branch.id),
                      })
                    }
                  />
                  {branch.name}
                </label>
              ))}
            </div>
          )}
          <button type="submit" disabled={busy}>
            {busy ? tr("Inviting…") : tr("Send invitation")}
          </button>
        </form>
      )}
    </section>
  );
}

/** A six-digit code as it is read out: two groups of three. */
function spaced(code: string): string {
  return code.length === 6 ? `${code.slice(0, 3)} ${code.slice(3)}` : code;
}

// --------------------------------------------------------------------------- //
// Pricing rule
// --------------------------------------------------------------------------- //

function PricingSection() {
  const { session, canWrite } = useSession();
  const currency = session?.currency ?? "ETB";
  const [rules, setRules] = useState<PricingRule[]>([]);
  const [basis, setBasis] = useState("markup");
  const [percent, setPercent] = useState("25");
  const [rounding, setRounding] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    api
      .pricingRules()
      .then((all) => {
        setRules(all);
        const business = all.find((r) => r.scope === "business" && r.is_active);
        if (business) {
          setBasis(business.basis);
          setPercent(String(Number(business.rate) * 100));
          setRounding(business.rounding_increment ?? "");
        }
      })
      .catch((cause) => setError(describeError(cause)));
  }, []);

  const rate = Number(percent) / 100;
  const example = basis === "markup" ? 100 * (1 + rate) : rate < 1 ? 100 / (1 - rate) : NaN;

  async function save(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setSaved(false);
    setError(null);
    try {
      const rule = await api.savePricingRule({
        scope: "business",
        basis,
        rate: String(rate),
        rounding_increment: rounding || null,
      });
      setRules((all) => [...all.filter((r) => r.id !== rule.id), rule]);
      setSaved(true);
    } catch (cause) {
      setError(describeError(cause, tr("Could not save the rule")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <section id="pricing" className="section-anchor">
      <form className="card" onSubmit={save}>
        <div className="card-title">{tr("Default pricing rule")}</div>
        <Alert>{error}</Alert>
        {saved && <Alert kind="ok">{tr("Saved. New receipts can update selling prices from this rule.")}</Alert>}
        <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
          {tr("The suggested selling price comes from the landed cost and this rule. Markup and margin are worked out differently. On a cost of {cost}, 25% markup gives {markup}; a 25% margin gives {margin}. A category or product rule overrides this one.", {
            cost: money(100, currency),
            markup: money(125, currency),
            margin: money(133.33, currency),
          })}
        </p>
        <div className="grid">
          <Field label={tr("Target profit means")}>
            <select value={basis} onChange={(e) => setBasis(e.target.value)} disabled={!canWrite}>
              <option value="markup">{tr("Markup on cost")}</option>
              <option value="margin">{tr("Gross margin on the selling price")}</option>
            </select>
          </Field>
          <Field label={tr("Percent")}>
            <input value={percent} onChange={(e) => setPercent(e.target.value)} inputMode="decimal" disabled={!canWrite} />
          </Field>
          <Field label={tr("Round prices to")} hint={tr("optional, e.g. 1 or 5")}>
            <input value={rounding} onChange={(e) => setRounding(e.target.value)} inputMode="decimal" disabled={!canWrite} />
          </Field>
        </div>
        <p className="muted" style={{ fontSize: "0.9rem" }}>
          {Number.isFinite(example)
            ? tr("Example: a cost of {cost} suggests {price}.", { cost: money(100, currency), price: money(example, currency) })
            : tr("Example: a margin must be below 100%.")}
        </p>
        {canWrite && (
          <button type="submit" disabled={busy}>
            {busy ? tr("Saving…") : tr("Save rule")}
          </button>
        )}
        {rules.filter((r) => r.scope !== "business").length > 0 && (
          <p className="muted" style={{ fontSize: "0.85rem" }}>
            {countOf(
              rules.filter((r) => r.scope !== "business").length,
              "1 category or product rule also applies.",
              "{count} category or product rules also apply.",
            )}
          </p>
        )}
      </form>
    </section>
  );
}

// --------------------------------------------------------------------------- //
// Whether transferred money came in (docs/payment-check.md)
// --------------------------------------------------------------------------- //

/**
 * The phone that gets the bank's messages is turned on at that phone, and
 * nowhere else: only there can its owner see what it will read. Here is how,
 * which phones do it, and whether the till waits for the money, or, with no
 * such phone, asks for the payment's number.
 */
function PaymentCheckSection() {
  const { canWrite, refresh } = useSession();
  const [check, setCheck] = useState<PaymentCheck | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    api
      .paymentCheck()
      .then(setCheck)
      .catch((cause) => setError(describeError(cause)));
  }, []);

  async function change(ask: () => Promise<PaymentCheck>) {
    setBusy(true);
    setError(null);
    try {
      setCheck(await ask());
      // The till in this browser waits, or not, from now on.
      await refresh();
    } catch (cause) {
      setError(describeError(cause, tr("Could not save")));
    } finally {
      setBusy(false);
    }
  }

  const banks = [...new Set((check?.phones ?? []).flatMap((phone) => phone.banks.map((bank) => bank.name)))];

  return (
    <section id="payment-check" className="section-anchor card">
      <div className="card-title">{tr("Payment check")}</div>
      <Alert>{error}</Alert>
      <p style={{ marginTop: 0 }}>{tr("Know that the money came in before the goods go out.")}</p>
      <p className="muted" style={{ fontSize: "0.9rem" }}>
        {tr("The bank's message comes to your phone, as it does today.")}{" "}
        {tr("The till shows how much came in and from whom.")}{" "}
        {tr("In the evening you see money without a sale, and sales without money.")}{" "}
        {tr("Your balance and your other messages are never passed on.")}
      </p>

      {check && check.phones.length === 0 && (
        <ol className="steps">
          <li>
            {tr("Take the Android phone that gets the bank's messages.")}{" "}
            {check.owner_app_url ? (
              <a href={check.owner_app_url}>{tr("Get the owner's app")}</a>
            ) : (
              <SupportContact className="steps-support" lead={tr("Ask Suqe support for the owner's app:")} />
            )}
          </li>
          <li>{tr("Sign in there. Tap More, then Payment check.")}</li>
          <li>{tr("Choose your banks and turn it on.")}</li>
        </ol>
      )}

      {check && check.phones.length > 0 && (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th data-fold="title">{tr("Phones that read messages")}</th>
                <th data-fold="meta">{tr("Bank")}</th>
                <th data-fold="meta">{tr("Last heard from")}</th>
                {canWrite && <th data-fold="actions" />}
              </tr>
            </thead>
            <tbody>
              {check.phones.map((phone) => (
                <tr key={phone.id}>
                  <td>{[phone.name, phone.owner_name].filter(Boolean).join(" · ")}</td>
                  <td>{phone.banks.map((bank) => bank.name).join(", ")}</td>
                  <td>
                    {phone.last_seen_at ? dateTime(phone.last_seen_at) : tr("not heard from yet")}
                    {phone.is_quiet && (
                      <div style={{ color: "var(--warn)" }}>{tr("quiet for too long")}</div>
                    )}
                  </td>
                  {canWrite && (
                    <td className="num">
                      <button
                        type="button"
                        className="link"
                        disabled={busy}
                        onClick={() => {
                          const sure = window.confirm(
                            `${tr("Stop {phone}?", { phone: phone.name })} ${tr(
                              "It passes nothing on any more. To begin again, turn it on on that phone.",
                            )}`,
                          );
                          if (sure) void change(() => api.stopPaymentPhone(phone.id));
                        }}
                      >
                        {tr("Stop")}
                      </button>
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {check && (
        <Toggle
          label={banks.length > 0 ? tr("Wait for the money") : tr("Ask for the payment number")}
          hint={
            banks.length > 0
              ? tr(
                  "Before a sale paid to {banks} is saved. Whoever sells can always go on without it.",
                  { banks: banks.join(", ") },
                )
              : tr("When no phone reads the messages. A number that was used before is refused.")
          }
          checked={check.at_till}
          disabled={!canWrite || busy}
          onChange={(on) => void change(() => api.waitAtTill(on))}
        />
      )}
      {check && check.phones.length > 0 && (
        <p style={{ marginBottom: 0 }}>
          <Link href="/cash/money-in">{tr("Money that came in")} →</Link>
        </p>
      )}
    </section>
  );
}

// --------------------------------------------------------------------------- //
// Subscription
// --------------------------------------------------------------------------- //

function SubscriptionSection() {
  const [subscription, setSubscription] = useState<Subscription | null>(null);
  useEffect(() => {
    api.subscription().then(setSubscription).catch(() => undefined);
  }, []);
  if (!subscription) return null;
  return (
    <section id="subscription" className="section-anchor card">
      <div className="card-title">{tr("Subscription")}</div>
      {subscription.message ? <Alert kind={subscription.read_only ? "warn" : "ok"}>{subscription.message}</Alert> : null}
      <p className="muted" style={{ margin: 0 }}>
        {tr("Status: {status}", { status: statusLabel(subscription.tenant_status) })}
        {subscription.trial_ends_on ? ` · ${tr("trial ends {date}", { date: shortDate(subscription.trial_ends_on) })}` : ""}
        {subscription.days_remaining !== null
          ? ` (${countOf(subscription.days_remaining, "1 day left", "{count} days left")})`
          : ""}
        .{" "}
        {subscription.read_only
          ? tr("Your data is safe and visible; recording new sales is paused.")
          : tr("When a trial ends, nothing is deleted. The account becomes read-only.")}
      </p>
      {!subscription.trial_ends_on && <Empty title={tr("No subscription record")} />}
      <p style={{ marginBottom: 0 }}>
        <Link href="/subscription">{tr("See the plans and pay →")}</Link>
      </p>
    </section>
  );
}
