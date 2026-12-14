"use client";

/**
 * Slips shops sent for their plans, and where shops send the money.
 *
 * A slip is a claim that money was sent. Approving it, once the money is
 * found in the account, puts the shop on the plan it chose, raises and pays
 * its invoice and lets it record again; rejecting it tells the shop why, and
 * it can send another.
 */

import { useCallback, useEffect, useState } from "react";

import { AdminShell, ShopStatus } from "@/components/AdminShell";
import { Alert, Empty, Field, PageHead } from "@/components/ui";
import {
  adminApi,
  getAdminToken,
  SLIPS_WAITING_EVENT,
  type PayAccount,
  type SlipRow,
} from "@/lib/admin";
import { useAdmin, useAdminCall } from "@/lib/adminSession";
import { fetchFile } from "@/lib/api";
import { money } from "@/lib/format";

const TABS = [
  { status: "submitted", label: "To check" },
  { status: "approved", label: "Approved" },
  { status: "rejected", label: "Rejected" },
] as const;

const METHODS = [
  { value: "bank_transfer", label: "Bank transfer" },
  { value: "telebirr", label: "telebirr" },
  { value: "cbe_birr", label: "CBE Birr" },
  { value: "cash", label: "Cash" },
];

function when(iso: string | null): string {
  if (!iso) return "";
  return new Date(iso).toLocaleString("en-GB", {
    day: "numeric",
    month: "short",
    hour: "2-digit",
    minute: "2-digit",
  });
}

export default function AdminPaymentsPage() {
  const { admin, signOut } = useAdmin();
  const describe = useAdminCall(signOut);

  const [tab, setTab] = useState<(typeof TABS)[number]["status"]>("submitted");
  const [slips, setSlips] = useState<SlipRow[]>([]);
  const [waiting, setWaiting] = useState(0);
  const [open, setOpen] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const load = useCallback(async () => {
    try {
      const page = await adminApi.slips({ status: tab, limit: 100 });
      setSlips(page.items);
      setWaiting(page.waiting);
      window.dispatchEvent(new CustomEvent(SLIPS_WAITING_EVENT, { detail: page.waiting }));
      setError(null);
    } catch (cause) {
      setError(describe(cause, "Could not load the slips"));
    }
  }, [describe, tab]);

  useEffect(() => {
    if (admin) void load();
  }, [admin, load]);

  return (
    <AdminShell>
      <PageHead
        title="Payments"
        subtitle="Slips shops sent for their plans, and where they send the money"
      />
      <Alert>{error}</Alert>
      {notice && <Alert kind="ok">{notice}</Alert>}

      <div className="row" role="tablist" style={{ marginBottom: 12 }}>
        {TABS.map((item) => (
          <button
            key={item.status}
            type="button"
            role="tab"
            aria-selected={tab === item.status}
            className={tab === item.status ? undefined : "secondary"}
            onClick={() => {
              setTab(item.status);
              setOpen(null);
            }}
          >
            {item.label}
            {item.status === "submitted" && waiting > 0 ? ` (${waiting})` : ""}
          </button>
        ))}
      </div>

      {slips.length === 0 ? (
        <Empty title={tab === "submitted" ? "Nothing to check" : "None yet"}>
          {tab === "submitted"
            ? "When a shop sends a slip for its plan, it waits here until you check the account."
            : "Slips you decide on are kept here."}
        </Empty>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>Shop</th>
                <th>Plan</th>
                <th className="num">Amount</th>
                <th>Reference</th>
                <th>Sent</th>
                {tab !== "submitted" && <th>Decided</th>}
                <th />
              </tr>
            </thead>
            <tbody>
              {slips.map((slip) => (
                <SlipLine
                  key={slip.id}
                  slip={slip}
                  decided={tab !== "submitted"}
                  open={open === slip.id}
                  onToggle={() => setOpen(open === slip.id ? null : slip.id)}
                  onDone={async (message) => {
                    setNotice(message);
                    setOpen(null);
                    await load();
                  }}
                  onError={(cause, fallback) => setError(describe(cause, fallback))}
                />
              ))}
            </tbody>
          </table>
        </div>
      )}

      <PayTo />
    </AdminShell>
  );
}

function SlipLine({
  slip,
  decided,
  open,
  onToggle,
  onDone,
  onError,
}: {
  slip: SlipRow;
  decided: boolean;
  open: boolean;
  onToggle: () => void;
  onDone: (message: string) => Promise<void>;
  onError: (cause: unknown, fallback: string) => void;
}) {
  return (
    <>
      <tr>
        <td>
          {slip.tenant_name}
          <div>
            <ShopStatus status={slip.tenant_status} />
          </div>
        </td>
        <td>
          {slip.plan_name ?? "—"}
          {slip.months > 1 && <div className="muted">{slip.months === 12 ? "a year" : `${slip.months} months`}</div>}
        </td>
        <td className="num">{money(slip.amount, slip.currency)}</td>
        <td>
          {slip.reference ?? <span className="muted">none given</span>}
          {slip.paid_on && <div className="muted">paid {slip.paid_on}</div>}
        </td>
        <td>{when(slip.submitted_at)}</td>
        {decided && (
          <td>
            {when(slip.reviewed_at)}
            {slip.review_note && <div className="muted">{slip.review_note}</div>}
          </td>
        )}
        <td className="num">
          <button type="button" className="link" onClick={onToggle}>
            {open ? "Close" : decided ? "See slip" : "Check"}
          </button>
        </td>
      </tr>
      {open && (
        <tr>
          <td colSpan={decided ? 7 : 6}>
            <Review slip={slip} decided={decided} onDone={onDone} onError={onError} />
          </td>
        </tr>
      )}
    </>
  );
}

/** The slip beside the two decisions, so the account is checked against it. */
function Review({
  slip,
  decided,
  onDone,
  onError,
}: {
  slip: SlipRow;
  decided: boolean;
  onDone: (message: string) => Promise<void>;
  onError: (cause: unknown, fallback: string) => void;
}) {
  const [file, setFile] = useState<{ url: string; type: string } | null>(null);
  const [method, setMethod] = useState("bank_transfer");
  const [note, setNote] = useState("");
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    let shown: string | null = null;
    fetchFile(adminApi.slipFilePath(slip.id), getAdminToken())
      .then((loaded) => {
        shown = loaded.url;
        setFile(loaded);
      })
      .catch((cause) => onError(cause, "Could not open the slip"));
    return () => {
      if (shown) URL.revokeObjectURL(shown);
    };
    // The slip is fetched once per opening.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [slip.id]);

  async function decide<T>(run: () => Promise<T>, done: (result: T) => string, failed: string) {
    setBusy(true);
    try {
      await onDone(done(await run()));
    } catch (cause) {
      onError(cause, failed);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="grid" style={{ alignItems: "start" }}>
      <div className="card" style={{ margin: 0 }}>
        <div className="card-title">The slip</div>
        {!file ? (
          <p className="muted">Opening…</p>
        ) : file.type === "application/pdf" ? (
          <object data={file.url} type="application/pdf" width="100%" height="480">
            <a href={file.url} target="_blank" rel="noreferrer">
              Open the PDF
            </a>
          </object>
        ) : (
          <a href={file.url} target="_blank" rel="noreferrer">
            {/* A blob from the operator's own session; next/image cannot load it. */}
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={file.url} alt={`Slip from ${slip.tenant_name}`} style={{ maxWidth: "100%", maxHeight: 480 }} />
          </a>
        )}
        {slip.note && <p className="muted">The shop wrote: {slip.note}</p>}
      </div>

      {!decided && (
        <div>
          <form
            className="card"
            style={{ margin: 0, marginBottom: 12 }}
            onSubmit={(event) => {
              event.preventDefault();
              void decide(
                () => adminApi.approveSlip(slip.id, { method, note: note.trim() || undefined }),
                // Followed by anything the platform owner should know, such
                // as an unpaid invoice the slip replaced.
                (result) =>
                  [
                    `Approved: ${slip.tenant_name} is on ${slip.plan_name ?? "its plan"} and can record again.`,
                    ...result.warnings,
                  ].join(" "),
                "Could not approve the slip",
              );
            }}
          >
            <div className="card-title">The money is in the account</div>
            <p className="muted" style={{ marginTop: 0 }}>
              Puts {slip.tenant_name} on {slip.plan_name ?? "the plan it chose"}
              {slip.months > 1 ? ` for ${slip.months === 12 ? "a year" : `${slip.months} months`}` : ""}, records{" "}
              {money(slip.amount, slip.currency)} against its invoice and lets it record again.
            </p>
            <Field label="Paid by">
              <select value={method} onChange={(event) => setMethod(event.target.value)}>
                {METHODS.map((item) => (
                  <option key={item.value} value={item.value}>
                    {item.label}
                  </option>
                ))}
              </select>
            </Field>
            <Field label="Note" hint="optional, kept with the payment">
              <input value={note} onChange={(event) => setNote(event.target.value)} />
            </Field>
            <button type="submit" disabled={busy}>
              {busy ? "Saving…" : "Approve"}
            </button>
          </form>

          <form
            className="card"
            style={{ margin: 0 }}
            onSubmit={(event) => {
              event.preventDefault();
              void decide(
                () => adminApi.rejectSlip(slip.id, reason.trim()),
                () => `Rejected. ${slip.tenant_name} has been told why.`,
                "Could not reject the slip",
              );
            }}
          >
            <div className="card-title">The money is not there</div>
            <Field label="Why" hint="the shop reads this">
              <textarea
                value={reason}
                onChange={(event) => setReason(event.target.value)}
                rows={3}
                required
                minLength={3}
                placeholder="We found 300 birr, not 500. Send the rest and a new slip."
              />
            </Field>
            <button type="submit" className="secondary" disabled={busy || reason.trim().length < 3}>
              Reject
            </button>
          </form>
        </div>
      )}
    </div>
  );
}

/** Where shops send the money, shown to every shop that chooses a plan. */
function PayTo() {
  const { signOut } = useAdmin();
  const describe = useAdminCall(signOut);
  const [accounts, setAccounts] = useState<PayAccount[]>([]);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState<string | null>(null);

  useEffect(() => {
    adminApi
      .billingSettings()
      .then((settings) => {
        setAccounts(settings.accounts.length > 0 ? settings.accounts : [blank()]);
        setNote(settings.note ?? "");
      })
      .catch((cause) => setError(describe(cause, "Could not load where shops pay")));
  }, [describe]);

  function blank(): PayAccount {
    return { bank: "", account_name: "", account_number: "" };
  }

  function change(index: number, key: keyof PayAccount, value: string) {
    setAccounts(accounts.map((account, at) => (at === index ? { ...account, [key]: value } : account)));
  }

  return (
    <form
      className="card"
      style={{ marginTop: 20 }}
      onSubmit={async (event) => {
        event.preventDefault();
        setBusy(true);
        setError(null);
        setSaved(null);
        try {
          const result = await adminApi.saveBillingSettings({ accounts, note: note.trim() || null });
          setAccounts(result.accounts.length > 0 ? result.accounts : [blank()]);
          setSaved("Saved. Shops choosing a plan now see these.");
        } catch (cause) {
          setError(describe(cause, "Could not save where shops pay"));
        } finally {
          setBusy(false);
        }
      }}
    >
      <div className="card-title">How shops pay</div>
      <p className="muted" style={{ marginTop: 0 }}>
        Shown to a shop once it has chosen a plan, above the box for its slip. A bank account, or a
        telebirr or CBE Birr number. A row left empty is dropped.
      </p>
      <Alert>{error}</Alert>
      {saved && <Alert kind="ok">{saved}</Alert>}
      {accounts.map((account, index) => (
        <div className="grid" key={index} style={{ alignItems: "end" }}>
          <Field label="Bank or wallet">
            <input
              value={account.bank}
              onChange={(event) => change(index, "bank", event.target.value)}
              placeholder="Commercial Bank of Ethiopia"
            />
          </Field>
          <Field label="In the name of">
            <input
              value={account.account_name}
              onChange={(event) => change(index, "account_name", event.target.value)}
            />
          </Field>
          <Field label="Account or phone number">
            <input
              value={account.account_number}
              onChange={(event) => change(index, "account_number", event.target.value)}
              inputMode="numeric"
            />
          </Field>
          <div style={{ paddingBottom: 12 }}>
            <button
              type="button"
              className="link"
              onClick={() => setAccounts(accounts.length > 1 ? accounts.filter((_, at) => at !== index) : [blank()])}
            >
              Remove
            </button>
          </div>
        </div>
      ))}
      <button type="button" className="secondary" onClick={() => setAccounts([...accounts, blank()])}>
        Add another account
      </button>
      <Field label="Note to shops" hint="optional, shown under the accounts">
        <textarea
          value={note}
          onChange={(event) => setNote(event.target.value)}
          rows={2}
          placeholder="Write your shop's name as the reason for the transfer."
        />
      </Field>
      <button type="submit" disabled={busy}>
        {busy ? "Saving…" : "Save"}
      </button>
    </form>
  );
}
