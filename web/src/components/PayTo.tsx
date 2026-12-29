"use client";

/**
 * Where this shop's customers pay: the accounts on each customer's own page
 * (docs/debt-page.md).
 *
 * Whoever changes a number here has the customers' money sent to themselves,
 * so only the owner may, and every change is written down with who made it.
 */

import { useEffect, useState, type FormEvent } from "react";

import { Alert, Field } from "@/components/ui";
import { api, type PayTo } from "@/lib/api";
import { tr } from "@/lib/i18n";
import { localPhone } from "@/lib/phone";
import { describeError, useSession } from "@/lib/session";

/** A bank we have no name for, which the owner types. */
const OTHER = "other";
const MOST = 6;

type Row = {
  key: string;
  /** One of the banks to choose from, or OTHER. */
  bank: string;
  typed: string;
  account_name: string;
  account_number: string;
};

function rowsOf(payTo: PayTo): Row[] {
  return payTo.accounts.map((account, index) => {
    const isKnown = payTo.banks.some((bank) => bank.key === account.bank);
    return {
      key: `kept-${index}`,
      bank: isKnown ? account.bank : OTHER,
      typed: isKnown ? "" : account.bank,
      account_name: account.account_name ?? "",
      account_number: account.account_number,
    };
  });
}

export function PayToSection() {
  const { canWrite } = useSession();
  const [payTo, setPayTo] = useState<PayTo | null>(null);
  const [rows, setRows] = useState<Row[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [isSaved, setIsSaved] = useState(false);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    api
      .payTo()
      .then((answer) => {
        setPayTo(answer);
        setRows(rowsOf(answer));
      })
      .catch((cause) => setError(describeError(cause)));
  }, []);

  function change(key: string, fields: Partial<Row>) {
    setIsSaved(false);
    setRows((all) => all.map((row) => (row.key === key ? { ...row, ...fields } : row)));
  }

  async function save(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    setIsSaved(false);
    try {
      const answer = await api.setPayTo(
        rows.map((row) => ({
          bank: row.bank === OTHER ? row.typed : row.bank,
          account_name: row.account_name,
          account_number: row.account_number,
        })),
      );
      setPayTo(answer);
      setRows(rowsOf(answer));
      setIsSaved(true);
    } catch (cause) {
      setError(describeError(cause, tr("Could not save")));
    } finally {
      setBusy(false);
    }
  }

  const mayChange = canWrite && payTo?.may_change;
  return (
    <section id="pay-to" className="section-anchor card">
      <div className="card-title">{tr("Where customers pay")}</div>
      <Alert>{error}</Alert>
      {isSaved && <Alert kind="ok">{tr("Saved.")}</Alert>}
      <p className="muted" style={{ marginTop: 0 }}>
        {tr("Your accounts show on each customer's own page, with a button to copy the number.")}
      </p>
      {payTo && !mayChange && (
        <ul className="debt-accounts">
          {payTo.accounts.map((account) => (
            <li key={`${account.bank}-${account.account_number}`}>
              <span className="debt-account">
                <strong>{account.bank_name}</strong>
                {account.account_name && <span className="muted">{account.account_name}</span>}
                <span className="debt-account-number">{localPhone(account.account_number)}</span>
              </span>
            </li>
          ))}
          {payTo.accounts.length === 0 && (
            <li className="muted">{tr("None yet. The owner of the shop writes them.")}</li>
          )}
        </ul>
      )}
      {payTo && mayChange && (
        <form onSubmit={save}>
          {rows.map((row) => (
            <div key={row.key} className="pay-to-row">
              <div className="grid">
                <Field label={tr("Bank")}>
                  <select
                    value={row.bank}
                    onChange={(event) => change(row.key, { bank: event.target.value })}
                    required
                  >
                    <option value="">{tr("Choose…")}</option>
                    {payTo.banks.map((bank) => (
                      <option key={bank.key} value={bank.key}>
                        {bank.name}
                      </option>
                    ))}
                    <option value={OTHER}>{tr("Another bank")}</option>
                  </select>
                </Field>
                {row.bank === OTHER && (
                  <Field label={tr("Name of the bank")}>
                    <input
                      value={row.typed}
                      maxLength={60}
                      onChange={(event) => change(row.key, { typed: event.target.value })}
                      required
                    />
                  </Field>
                )}
                <Field
                  label={row.bank === "telebirr" ? tr("Phone number") : tr("Account number")}
                >
                  <input
                    value={row.account_number}
                    maxLength={40}
                    inputMode={row.bank === "telebirr" ? "tel" : "text"}
                    onChange={(event) => change(row.key, { account_number: event.target.value })}
                    required
                  />
                </Field>
                <Field label={tr("Name on the account")} hint={tr("optional")}>
                  <input
                    value={row.account_name}
                    maxLength={80}
                    onChange={(event) => change(row.key, { account_name: event.target.value })}
                  />
                </Field>
              </div>
              <button
                type="button"
                className="link"
                onClick={() => {
                  setIsSaved(false);
                  setRows((all) => all.filter((one) => one.key !== row.key));
                }}
              >
                {tr("Remove")}
              </button>
            </div>
          ))}
          <div className="row">
            {/* Taking the last one off is a change to save too. */}
            {(rows.length > 0 || payTo.accounts.length > 0) && (
              <button type="submit" disabled={busy}>
                {busy ? tr("Saving…") : tr("Save")}
              </button>
            )}
            {rows.length < MOST && (
              <button
                type="button"
                className="secondary"
                onClick={() => {
                  setIsSaved(false);
                  setRows((all) => [
                    ...all,
                    {
                      key: crypto.randomUUID(),
                      bank: all.length === 0 ? "telebirr" : "",
                      typed: "",
                      account_name: all[0]?.account_name ?? "",
                      account_number: "",
                    },
                  ]);
                }}
              >
                {tr("Add an account")}
              </button>
            )}
          </div>
        </form>
      )}
    </section>
  );
}
