"use client";

/** Customers and suppliers: lightweight records with history and balances (PRD 12). */

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { Suspense, useCallback, useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { Claims, OldDebtForm, TheirPage, WriteToCustomer } from "@/components/CustomerDebt";
import { PaymentForm } from "@/components/PaymentForm";
import { Alert, Badge, Drawer, Empty, Field, PageHead, Tabs } from "@/components/ui";
import {
  api,
  type Customer,
  type CustomerHistory,
  type CustomerPaid,
  type Supplier,
} from "@/lib/api";
import { currencySymbol, customerName, dateTime, dueLabel, limitBehaviourLabel, money } from "@/lib/format";
import { describeError, useSession } from "@/lib/session";
import { tr } from "@/lib/i18n";

type Tab = "customers" | "suppliers";

export default function ContactsPage() {
  return (
    <AppShell>
      <Contacts />
    </AppShell>
  );
}

function Contacts() {
  const { can } = useSession();
  const tabs = [
    { value: "customers" as const, label: tr("Customers"), show: can("customer:view") },
    { value: "suppliers" as const, label: tr("Suppliers"), show: can("supplier:view") },
  ].filter((t) => t.show);
  const [tab, setTab] = useState<Tab>(tabs[0]?.value ?? "customers");

  return (
    <>
      <PageHead title={tr("Customers & suppliers")} subtitle={tr("Who you sell to and who you buy from")} />
      <Tabs value={tab} options={tabs} onChange={setTab} />
      {/* ?add=1 — the home checklist's "Add your customers" — opens the form. */}
      {tab === "customers" && (
        <Suspense fallback={<p className="muted">{tr("Loading…")}</p>}>
          <Customers />
        </Suspense>
      )}
      {tab === "suppliers" && <Suppliers />}
    </>
  );
}

function Customers() {
  const { session, can, canWrite } = useSession();
  const currency = session?.currency ?? "ETB";
  const [items, setItems] = useState<Customer[]>([]);
  const [search, setSearch] = useState("");
  const [error, setError] = useState<string | null>(null);
  const params = useSearchParams();
  const manage = canWrite && can("customer:manage");
  const wantsNew = params.get("add") === "1";
  const [editing, setEditing] = useState<Customer | "new" | null>(null);
  // Once the session says this person may add customers.
  useEffect(() => {
    if (wantsNew && manage) setEditing((current) => current ?? "new");
  }, [wantsNew, manage]);
  // ?customer=… — a notice about one of them — opens that one.
  const asked = params.get("customer");
  const [openId, setOpenId] = useState<string | null>(asked);
  useEffect(() => {
    if (asked) setOpenId(asked);
  }, [asked]);
  // A new shop has only the walk-in customer it started with.
  const onlyWalkIn = items.length > 0 && items.every((c) => c.is_walk_in) && !search;

  const load = useCallback(async (q: string) => {
    try {
      setItems((await api.customers({ q: q || undefined, limit: 200 })).items);
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not load customers")));
    }
  }, []);

  useEffect(() => {
    const timer = setTimeout(() => void load(search), 250);
    return () => clearTimeout(timer);
  }, [search, load]);

  return (
    <>
      <Alert>{error}</Alert>
      <div className="card">
        <div className="row" style={{ justifyContent: "space-between", marginBottom: 8 }}>
          <div style={{ flex: 1, minWidth: 220 }}>
            <Field label={tr("Search")} hint={tr("name, phone or company")}>
              <input value={search} onChange={(e) => setSearch(e.target.value)} />
            </Field>
          </div>
          {manage && (
            <button type="button" onClick={() => setEditing("new")}>
              {tr("New customer")}
            </button>
          )}
        </div>
        {items.length === 0 ? (
          <Empty title={tr("No customers yet")}>
            <p>{tr("A walk-in sale needs no customer; credit does. Add them here or from the sale screen.")}</p>
          </Empty>
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th data-fold="title">{tr("Name")}</th>
                  <th data-fold="meta">{tr("Phone")}</th>
                  {can("credit:view") && (
                    <th className="num" data-fold="amount">
                      {tr("Owes ({currency})", { currency: currencySymbol(currency) })}
                    </th>
                  )}
                  <th data-fold="side" />
                </tr>
              </thead>
              <tbody>
                {items.map((customer) => (
                  <tr key={customer.id}>
                    <td>
                      <button type="button" className="link row-link" onClick={() => setOpenId(customer.id)}>
                        {customerName(customer.name)}
                      </button>
                      {customer.is_walk_in && (
                        <div className="muted" style={{ fontSize: "0.82rem" }}>
                          {tr("For people who buy and go. Sales with no customer chosen go here; it never buys on credit.")}
                        </div>
                      )}
                      {customer.company && <div className="muted" style={{ fontSize: "0.82rem" }}>{customer.company}</div>}
                    </td>
                    {/* A dash holds the column's place on a desk; on a phone
                        a row with no number and no debt simply has neither. */}
                    <td className="muted nowrap" data-fold-as={customer.phone ? undefined : "hide"}>
                      {customer.phone ?? "—"}
                    </td>
                    {can("credit:view") && (
                      <td
                        className="num"
                        data-fold-as={Number(customer.outstanding_balance ?? 0) > 0 ? undefined : "hide"}
                      >
                        {Number(customer.outstanding_balance ?? 0) > 0 ? <strong>{money(customer.outstanding_balance, currency)}</strong> : <span className="muted">—</span>}
                      </td>
                    )}
                    <td className="num">
                      {manage && (
                        <button type="button" className="link" onClick={() => setEditing(customer)}>
                          {tr("Edit")}
                        </button>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        {onlyWalkIn && (
          <p className="muted" style={{ marginTop: 12 }}>
            {tr("Add the people who buy on credit, or who come back often, so you know who owes you.")}
          </p>
        )}
      </div>

      {editing && (
        <CustomerForm
          customer={editing === "new" ? null : editing}
          onClose={() => setEditing(null)}
          onSaved={() => {
            setEditing(null);
            void load(search);
          }}
        />
      )}

      {openId && (
        <CustomerDrawer
          key={openId}
          id={openId}
          currency={currency}
          onClose={() => setOpenId(null)}
          onChanged={() => void load(search)}
        />
      )}
    </>
  );
}

/** One customer: what they owe, their own page, and what they bought. */
function CustomerDrawer({
  id,
  currency,
  onClose,
  onChanged,
}: {
  id: string;
  currency: string;
  onClose: () => void;
  onChanged: () => void;
}) {
  const { can, canWrite } = useSession();
  const [history, setHistory] = useState<CustomerHistory | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [panel, setPanel] = useState<"none" | "pay" | "old">("none");
  const [paid, setPaid] = useState<CustomerPaid | null>(null);
  const [isThanking, setIsThanking] = useState(false);

  const load = useCallback(async () => {
    try {
      setHistory(await api.customerHistory(id));
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not load the history")));
    }
  }, [id]);

  useEffect(() => {
    void load();
  }, [load]);

  function changed() {
    void load();
    onChanged();
  }

  if (!history) {
    return (
      <Drawer title={error ? tr("Customer") : tr("Loading…")} onClose={onClose}>
        <Alert>{error}</Alert>
      </Drawer>
    );
  }

  const { customer, debt_page: theirs } = history;
  const name = customerName(customer.name);
  const owed = Number(history.outstanding_balance ?? 0);
  const mayTake = canWrite && can("credit:payment");
  const mayWrite = canWrite && can("credit:followup");

  return (
    <Drawer title={name} onClose={onClose}>
      <Alert>{error}</Alert>
      <p className="muted">
        {[customer.phone, customer.email, customer.address].filter(Boolean).join(" · ") || tr("No contact details")}
      </p>
      {history.outstanding_balance !== null && (
        <div className="stat" style={{ marginBottom: 14 }}>
          <div className="label">{tr("Outstanding balance")}</div>
          <div className="value">{money(history.outstanding_balance, currency)}</div>
          {customer.credit_limit && (
            <div className="note">
              {tr("Credit limit {amount}", { amount: money(customer.credit_limit, currency) })} ·{" "}
              {limitBehaviourLabel(customer.credit_limit_behaviour ?? "warn")}
            </div>
          )}
        </div>
      )}

      {paid && (
        <Alert kind="ok">
          {tr("{amount} taken. {left} is left.", {
            amount: money(paid.amount, currency),
            left: money(paid.left, currency),
          })}{" "}
          {mayWrite && (
            <button type="button" className="link" onClick={() => setIsThanking(true)}>
              {tr("Write and thank them")}
            </button>
          )}
        </Alert>
      )}
      {isThanking && paid && (
        <WriteToCustomer
          customerId={id}
          name={name}
          kind="thanks"
          paymentId={paid.payment_id}
          onClose={(noted) => {
            setIsThanking(false);
            if (noted) void load();
          }}
        />
      )}

      {theirs && panel === "none" && canWrite && (
        <div className="row" style={{ marginBottom: 14 }}>
          {mayTake && owed > 0 && (
            <button
              type="button"
              onClick={() => {
                setPaid(null);
                setPanel("pay");
              }}
            >
              {tr("Record payment")}
            </button>
          )}
          {can("credit:create") && (
            <button type="button" className="secondary" onClick={() => setPanel("old")}>
              {tr("Write an old debt")}
            </button>
          )}
        </div>
      )}
      {panel === "pay" && (
        <PaymentForm
          title={tr("Record a payment")}
          explained={tr("They owe {amount} in all. A payment goes to what is due first.", {
            amount: money(history.outstanding_balance, currency),
          })}
          balance={history.outstanding_balance ?? ""}
          currency={currency}
          comesIn
          send={(body) => api.payForCustomer(id, body)}
          onPaid={(answer) => {
            setPaid(answer);
            setPanel("none");
            changed();
          }}
          onCancel={() => {
            setPanel("none");
            // It may have been taken off by itself in the meantime.
            changed();
          }}
        />
      )}
      {panel === "old" && (
        <OldDebtForm
          customerId={id}
          currency={currency}
          onSaved={() => {
            setPanel("none");
            changed();
          }}
          onCancel={() => setPanel("none")}
        />
      )}

      {theirs && (
        <Claims
          claims={theirs.claims}
          currency={currency}
          isMine
          mayAnswer={mayTake}
          onAnswered={changed}
        />
      )}
      {theirs && mayWrite && (
        <TheirPage
          customerId={id}
          name={name}
          page={theirs}
          owes={owed > 0}
          onChanged={() => void load()}
        />
      )}

      <div className="card">
        <div className="card-title">{tr("Credit")}</div>
        {history.credit_transactions.length === 0 ? (
          <p className="muted" style={{ margin: 0 }}>{tr("No credit history.")}</p>
        ) : (
          <ul className="checklist">
            {history.credit_transactions.map((t) => (
              <li key={t.id}>
                <div style={{ width: "100%" }} className="row">
                  <span style={{ flex: 1 }}>
                    <Link href={`/credit?open=${t.id}`}>{t.what_for || t.reference}</Link>{" "}
                    <span className="muted">{dueLabel(t.due_date, t.is_overdue, t.days_overdue)}</span>
                  </span>
                  <span>{money(t.balance, currency)}</span>
                  <Badge status={t.status} />
                </div>
              </li>
            ))}
          </ul>
        )}
      </div>
      <div className="card">
        <div className="card-title">{tr("Sales")}</div>
        {history.sales.length === 0 ? (
          <p className="muted" style={{ margin: 0 }}>{tr("No sales yet.")}</p>
        ) : (
          <ul className="checklist">
            {history.sales.map((sale) => (
              <li key={sale.id}>
                <div style={{ width: "100%" }} className="row">
                  <span style={{ flex: 1 }}>
                    <Link href={`/sales/${sale.id}`}>{sale.number}</Link>{" "}
                    <span className="muted">{dateTime(sale.sold_at)}</span>
                  </span>
                  <span>{money(sale.total_amount, currency)}</span>
                </div>
              </li>
            ))}
          </ul>
        )}
      </div>
    </Drawer>
  );
}

function CustomerForm({ customer, onClose, onSaved }: { customer: Customer | null; onClose: () => void; onSaved: () => void }) {
  const { can } = useSession();
  const [form, setForm] = useState({
    name: customer?.name ?? "",
    phone: customer?.phone ?? "",
    telegram_username: customer?.telegram_username ?? "",
    email: customer?.email ?? "",
    address: customer?.address ?? "",
    company: customer?.company ?? "",
    notes: customer?.notes ?? "",
    credit_limit: customer?.credit_limit ?? "",
    credit_limit_behaviour: customer?.credit_limit_behaviour ?? "warn",
  });
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const canLimit = can("credit:limit_override");

  function update(key: keyof typeof form) {
    return (event: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement | HTMLSelectElement>) =>
      setForm((prev) => ({ ...prev, [key]: event.target.value }));
  }

  async function save(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    const body: Record<string, unknown> = {
      name: form.name,
      phone: form.phone || null,
      telegram_username: form.telegram_username || null,
      email: form.email || null,
      address: form.address || null,
      company: form.company || null,
      notes: form.notes || null,
    };
    if (canLimit) {
      body.credit_limit = form.credit_limit || null;
      body.credit_limit_behaviour = form.credit_limit ? form.credit_limit_behaviour : null;
    }
    try {
      if (customer) await api.updateCustomer(customer.id, body);
      else await api.createCustomer(body);
      onSaved();
    } catch (cause) {
      setError(describeError(cause, tr("Could not save the customer")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <Drawer title={customer ? customerName(customer.name) : tr("New customer")} onClose={onClose}>
      <Alert>{error}</Alert>
      <form onSubmit={save}>
        <Field label={tr("Name")}>
          <input value={form.name} onChange={update("name")} required autoFocus />
        </Field>
        <div className="grid">
          <Field label={tr("Phone")} hint={tr("optional")}>
            <input value={form.phone} onChange={update("phone")} inputMode="tel" placeholder="0911234567" />
          </Field>
          <Field label={tr("Telegram")} hint={tr("optional")}>
            <input value={form.telegram_username} onChange={update("telegram_username")} />
          </Field>
          <Field label={tr("Email")} hint={tr("optional")}>
            <input type="email" value={form.email} onChange={update("email")} />
          </Field>
          <Field label={tr("Company")} hint={tr("optional")}>
            <input value={form.company} onChange={update("company")} />
          </Field>
        </div>
        <Field label={tr("Address")} hint={tr("optional")}>
          <input value={form.address} onChange={update("address")} />
        </Field>
        <Field label={tr("Notes")} hint={tr("optional")}>
          <textarea rows={2} value={form.notes} onChange={update("notes")} />
        </Field>
        {canLimit && (
          <div className="card">
            <div className="card-title">{tr("Credit limit")}</div>
            <div className="grid">
              <Field label={tr("Limit")} hint={tr("blank for none")}>
                <input value={form.credit_limit} onChange={update("credit_limit")} inputMode="decimal" />
              </Field>
              <Field label={tr("When exceeded")}>
                <select value={form.credit_limit_behaviour} onChange={update("credit_limit_behaviour")}>
                  <option value="warn">{tr("Warn but allow")}</option>
                  <option value="require_approval">{tr("Need an approver's explicit override")}</option>
                  <option value="block">{tr("Block the sale")}</option>
                </select>
              </Field>
            </div>
          </div>
        )}
        <div className="row">
          <button type="submit" disabled={busy}>
            {busy ? tr("Saving…") : tr("Save")}
          </button>
          <button type="button" className="secondary" onClick={onClose}>
            {tr("Cancel")}
          </button>
        </div>
      </form>
    </Drawer>
  );
}

function Suppliers() {
  const { session, can, canWrite } = useSession();
  const currency = session?.currency ?? "ETB";
  const [items, setItems] = useState<Supplier[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [editing, setEditing] = useState<Supplier | "new" | null>(null);
  const manage = canWrite && can("supplier:manage");

  const load = useCallback(async () => {
    try {
      setItems((await api.suppliers({ limit: 200 })).items);
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not load suppliers")));
    }
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  return (
    <>
      <Alert>{error}</Alert>
      <div className="card">
        {manage && (
          <p style={{ marginTop: 0 }}>
            <button type="button" onClick={() => setEditing("new")}>
              {tr("New supplier")}
            </button>
          </p>
        )}
        {items.length === 0 ? (
          <Empty title={tr("No suppliers yet")}>
            <p>{tr("Suppliers are recorded when you receive stock, so payables can be tracked.")}</p>
          </Empty>
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th data-fold="title">{tr("Name")}</th>
                  <th data-fold="meta">{tr("Contact")}</th>
                  {can("purchase:view") && can("credit:view") && (
                    <th className="num" data-fold="amount">
                      {tr("You owe ({currency})", { currency: currencySymbol(currency) })}
                    </th>
                  )}
                  <th data-fold="side" />
                </tr>
              </thead>
              <tbody>
                {items.map((supplier) => (
                  <tr key={supplier.id}>
                    <td>{supplier.name}</td>
                    <td
                      className="muted"
                      data-fold-as={supplier.contact_person || supplier.phone ? undefined : "hide"}
                    >
                      {[supplier.contact_person, supplier.phone].filter(Boolean).join(" · ") || "—"}
                    </td>
                    {can("purchase:view") && can("credit:view") && (
                      <td
                        className="num"
                        data-fold-as={Number(supplier.outstanding_balance ?? 0) > 0 ? undefined : "hide"}
                      >
                        {Number(supplier.outstanding_balance ?? 0) > 0 ? (
                          <Link href="/credit?kind=payable"><strong>{money(supplier.outstanding_balance, currency)}</strong></Link>
                        ) : (
                          <span className="muted">—</span>
                        )}
                      </td>
                    )}
                    <td className="num">
                      {manage && (
                        <button type="button" className="link" onClick={() => setEditing(supplier)}>
                          {tr("Edit")}
                        </button>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
      {editing && (
        <SupplierForm
          supplier={editing === "new" ? null : editing}
          onClose={() => setEditing(null)}
          onSaved={() => {
            setEditing(null);
            void load();
          }}
        />
      )}
    </>
  );
}

function SupplierForm({ supplier, onClose, onSaved }: { supplier: Supplier | null; onClose: () => void; onSaved: () => void }) {
  const [form, setForm] = useState({
    name: supplier?.name ?? "",
    contact_person: supplier?.contact_person ?? "",
    phone: supplier?.phone ?? "",
    email: supplier?.email ?? "",
    address: supplier?.address ?? "",
    tin: supplier?.tin ?? "",
    notes: supplier?.notes ?? "",
  });
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  function update(key: keyof typeof form) {
    return (event: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) =>
      setForm((prev) => ({ ...prev, [key]: event.target.value }));
  }

  async function save(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    const body = {
      name: form.name,
      contact_person: form.contact_person || null,
      phone: form.phone || null,
      email: form.email || null,
      address: form.address || null,
      tin: form.tin || null,
      notes: form.notes || null,
    };
    try {
      if (supplier) await api.updateSupplier(supplier.id, body);
      else await api.createSupplier(body);
      onSaved();
    } catch (cause) {
      setError(describeError(cause, tr("Could not save the supplier")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <Drawer title={supplier ? supplier.name : tr("New supplier")} onClose={onClose}>
      <Alert>{error}</Alert>
      <form onSubmit={save}>
        <Field label={tr("Name")}>
          <input value={form.name} onChange={update("name")} required autoFocus />
        </Field>
        <div className="grid">
          <Field label={tr("Contact person")} hint={tr("optional")}>
            <input value={form.contact_person} onChange={update("contact_person")} />
          </Field>
          <Field label={tr("Phone")} hint={tr("optional")}>
            <input value={form.phone} onChange={update("phone")} inputMode="tel" />
          </Field>
          <Field label={tr("Email")} hint={tr("optional")}>
            <input type="email" value={form.email} onChange={update("email")} />
          </Field>
          <Field label={tr("TIN")} hint={tr("optional")}>
            <input value={form.tin} onChange={update("tin")} />
          </Field>
        </div>
        <Field label={tr("Address")} hint={tr("optional")}>
          <input value={form.address} onChange={update("address")} />
        </Field>
        <Field label={tr("Notes")} hint={tr("optional")}>
          <textarea rows={2} value={form.notes} onChange={update("notes")} />
        </Field>
        <div className="row">
          <button type="submit" disabled={busy}>
            {busy ? tr("Saving…") : tr("Save")}
          </button>
          <button type="button" className="secondary" onClick={onClose}>
            {tr("Cancel")}
          </button>
        </div>
      </form>
    </Drawer>
  );
}
