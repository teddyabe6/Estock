"use client";

/**
 * Expenses: money spent that bought no stock — rent, wages, transport, tea.
 *
 * Whoever pays for something writes it down here. The owner, and a manager
 * for their branches, sees every expense and where the money went; anyone
 * else sees what they wrote down themselves. A mistake is cancelled with a
 * reason, never deleted, and leaves the totals.
 */

import { Fragment, Suspense, useCallback, useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import {
  Alert,
  Empty,
  EthiopianDay,
  Field,
  FilterBar,
  PageHead,
  Pager,
  Picker,
  Stat,
  Tabs,
} from "@/components/ui";
import {
  api,
  type Expense,
  type ExpenseCategory,
  type ExpensePage,
  type ExpenseReport,
  type ReportPeriod,
} from "@/lib/api";
import { amount, currencySymbol, money, paymentMethodLabel, shortDate } from "@/lib/format";
import { EXPENSE_CATEGORIES, EXPENSE_METHODS, expenseCategoryLabel } from "@/lib/expenses";
import { describeError, useSession } from "@/lib/session";
import { english, translated, tr } from "@/lib/i18n";

const PAGE = 50;

const PERIODS: Array<{ value: ReportPeriod; label: string }> = [
  { value: "today", label: english("Today") },
  { value: "7d", label: english("Last 7 days") },
  { value: "month", label: english("This month") },
  { value: "30d", label: english("Last 30 days") },
  { value: "year", label: english("This year") },
];

/** Today on this computer's calendar, as the date input writes it. */
function todayHere(): string {
  const now = new Date();
  const month = String(now.getMonth() + 1).padStart(2, "0");
  const day = String(now.getDate()).padStart(2, "0");
  return `${now.getFullYear()}-${month}-${day}`;
}

export default function ExpensesPage() {
  return (
    <AppShell>
      <Suspense fallback={<p className="muted">{tr("Loading…")}</p>}>
        <Expenses />
      </Suspense>
    </AppShell>
  );
}

function Expenses() {
  const { can, canWrite } = useSession();
  // Bumped after a save or a cancel, so the totals and the list read again.
  const [version, setVersion] = useState(0);
  const changed = useCallback(() => setVersion((v) => v + 1), []);
  const mayRecord = canWrite && can("expense:create");
  const seesAll = can("expense:view");

  return (
    <>
      <PageHead
        title={tr("Expenses")}
        subtitle={tr("Rent, wages, transport: where the money goes.")}
      />
      {mayRecord && <RecordExpense onSaved={changed} />}
      {seesAll && <WhereItWent version={version} />}
      <ExpenseList version={version} onChanged={changed} />
    </>
  );
}

// --------------------------------------------------------------------------- //
// Writing one down
// --------------------------------------------------------------------------- //

function RecordExpense({ onSaved }: { onSaved: () => void }) {
  const { session } = useSession();
  const branches = session?.branches ?? [];
  const currency = session?.currency ?? "ETB";
  const [category, setCategory] = useState<ExpenseCategory>("transport");
  const [value, setValue] = useState("");
  const [day, setDay] = useState(todayHere);
  // The server knows the shop's own today; the date goes only when changed.
  const [dayTouched, setDayTouched] = useState(false);
  const [method, setMethod] = useState<string>("cash");
  const [paidTo, setPaidTo] = useState("");
  const [note, setNote] = useState("");
  const [branchId, setBranchId] = useState(() => branches.find((b) => b.is_default)?.id ?? branches[0]?.id ?? "");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState<string | null>(null);
  const [key, setKey] = useState(() => crypto.randomUUID());

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    setDone(null);
    try {
      const saved = await api.recordExpense({
        category,
        amount: value,
        spent_on: dayTouched ? day : undefined,
        branch_id: branches.length > 1 ? branchId || undefined : undefined,
        payment_method: method,
        paid_to: paidTo.trim() || undefined,
        note: note.trim() || undefined,
        idempotency_key: key,
      });
      setDone(
        tr("Expense {number} saved: {amount} for {what}.", {
          number: saved.number,
          amount: money(saved.amount, saved.currency),
          what: expenseCategoryLabel(saved.category),
        }),
      );
      setValue("");
      setPaidTo("");
      setNote("");
      setKey(crypto.randomUUID());
      onSaved();
    } catch (cause) {
      setError(describeError(cause, tr("Could not save the expense")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <form className="card" onSubmit={submit}>
      <div className="card-title">{tr("Write down money you spent")}</div>
      <Alert>{error}</Alert>
      {done && <Alert kind="ok">{done}</Alert>}
      <div className="grid">
        <Field label={tr("What for")}>
          <select value={category} onChange={(e) => setCategory(e.target.value as ExpenseCategory)}>
            {EXPENSE_CATEGORIES.map((each) => (
              <option key={each} value={each}>
                {expenseCategoryLabel(each)}
              </option>
            ))}
          </select>
        </Field>
        <Field label={tr("Amount ({currency})", { currency: currencySymbol(currency) })}>
          <input
            value={value}
            onChange={(e) => setValue(e.target.value)}
            inputMode="decimal"
            placeholder="0.00"
            required
          />
        </Field>
        <Field label={tr("Day")}>
          <input
            type="date"
            value={day}
            max={todayHere()}
            onChange={(e) => {
              setDay(e.target.value);
              setDayTouched(true);
            }}
            required
          />
          <EthiopianDay value={day} />
        </Field>
        <Field label={tr("Paid with")}>
          <select value={method} onChange={(e) => setMethod(e.target.value)}>
            {EXPENSE_METHODS.map((each) => (
              <option key={each} value={each}>
                {paymentMethodLabel(each)}
              </option>
            ))}
          </select>
        </Field>
        <Field label={tr("Paid to")} hint={tr("optional")}>
          <input
            value={paidTo}
            onChange={(e) => setPaidTo(e.target.value)}
            maxLength={120}
            placeholder={tr("the landlord, a porter…")}
          />
        </Field>
        <Field
          label={tr("Note")}
          hint={category === "other" ? tr("say what it was for") : tr("optional")}
        >
          <input
            value={note}
            onChange={(e) => setNote(e.target.value)}
            maxLength={2000}
            required={category === "other" && !paidTo.trim()}
          />
        </Field>
        {branches.length > 1 && (
          <Field label={tr("Branch")}>
            <select value={branchId} onChange={(e) => setBranchId(e.target.value)}>
              {branches.map((branch) => (
                <option key={branch.id} value={branch.id}>
                  {branch.name}
                </option>
              ))}
            </select>
          </Field>
        )}
      </div>
      <button type="submit" disabled={busy || !value} style={{ marginTop: 10 }}>
        {busy ? tr("Saving…") : tr("Save expense")}
      </button>
    </form>
  );
}

// --------------------------------------------------------------------------- //
// Where the money went
// --------------------------------------------------------------------------- //

function WhereItWent({ version }: { version: number }) {
  const { session } = useSession();
  const [period, setPeriod] = useState<ReportPeriod>("month");
  const [report, setReport] = useState<ExpenseReport | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    api
      .expenseReport(period)
      .then((result) => {
        setReport(result);
        setError(null);
      })
      .catch((cause) => setError(describeError(cause, tr("Could not load the report"))));
  }, [period, version]);

  const currency = report?.currency ?? session?.currency ?? "ETB";
  const total = Number(report?.total ?? 0);
  const manyBranches = (report?.by_branch.length ?? 0) > 1;

  return (
    <div className="card">
      <div className="row" style={{ justifyContent: "space-between", flexWrap: "wrap", gap: 8 }}>
        <div className="card-title" style={{ marginBottom: 0 }}>
          {tr("Where the money went")}
        </div>
        <Tabs value={period} options={translated(PERIODS)} onChange={setPeriod} />
      </div>
      <Alert>{error}</Alert>
      {report && (
        <>
          <div className="grid" style={{ marginTop: 10 }}>
            <Stat label={tr("Spent")} value={money(report.total, currency)} />
            <Stat label={tr("Expenses")} value={report.count} />
          </div>
          <p className="muted" style={{ fontSize: "0.85rem" }}>
            {tr("{start} to {end}", {
              start: shortDate(report.period.start),
              end: shortDate(report.period.end),
            })}
          </p>
          {report.count === 0 ? (
            <Empty title={tr("Nothing spent in this period")} />
          ) : (
            <>
              <div className="table-wrap">
                <table>
                  <thead>
                    <tr>
                      <th data-fold="title">{tr("What for")}</th>
                      <th className="num" data-fold="fact">{tr("Times")}</th>
                      <th className="num" data-fold="amount">{tr("Total")}</th>
                      <th className="bar-col" data-fold="body" />
                    </tr>
                  </thead>
                  <tbody>
                    {report.by_category.map((row) => (
                      <tr key={row.category}>
                        <td>{expenseCategoryLabel(row.category)}</td>
                        <td className="num">{row.count}</td>
                        <td className="num">{money(row.total, currency)}</td>
                        <td>
                          <div
                            aria-hidden
                            className="share-bar"
                            style={{ width: `${total > 0 ? (Number(row.total) / total) * 100 : 0}%` }}
                          />
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              <div className="grid" style={{ marginTop: 12 }}>
                <div>
                  <div className="card-title">{tr("Who spent it")}</div>
                  <table>
                    <tbody>
                      {report.by_person.map((row) => (
                        <tr key={row.user_id ?? "nobody"}>
                          <td>{row.name ?? tr("Someone who has left")}</td>
                          <td className="num">{money(row.total, currency)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
                {manyBranches && (
                  <div>
                    <div className="card-title">{tr("By branch")}</div>
                    <table>
                      <tbody>
                        {report.by_branch.map((row) => (
                          <tr key={row.branch_id}>
                            <td>{row.branch_name ?? ""}</td>
                            <td className="num">{money(row.total, currency)}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                )}
                <div>
                  <div className="card-title">{tr("Paid with")}</div>
                  <table>
                    <tbody>
                      {report.by_payment_method.map((row) => (
                        <tr key={row.method}>
                          <td>{paymentMethodLabel(row.method)}</td>
                          <td className="num">{money(row.total, currency)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              </div>
            </>
          )}
        </>
      )}
    </div>
  );
}

// --------------------------------------------------------------------------- //
// The list
// --------------------------------------------------------------------------- //

function ExpenseList({ version, onChanged }: { version: number; onChanged: () => void }) {
  const { session, can, canWrite } = useSession();
  const [page, setPage] = useState<ExpensePage | null>(null);
  const [search, setSearch] = useState("");
  const [category, setCategory] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [offset, setOffset] = useState(0);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [cancelling, setCancelling] = useState<string | null>(null);

  const currency = session?.currency ?? "ETB";
  const seesAll = can("expense:view");
  const manyBranches = (session?.branches.length ?? 0) > 1;

  useEffect(() => {
    setOffset(0);
  }, [search, category, from, to]);

  useEffect(() => {
    setLoading(true);
    const timer = setTimeout(() => {
      api
        .expenses({
          q: search.trim() || undefined,
          category: category || undefined,
          date_from: from || undefined,
          date_to: to || undefined,
          limit: PAGE,
          offset,
        })
        .then((result) => {
          setPage(result);
          setError(null);
        })
        .catch((cause) => setError(describeError(cause, tr("Could not load the expenses"))))
        .finally(() => setLoading(false));
    }, 200);
    return () => clearTimeout(timer);
  }, [search, category, from, to, offset, version]);

  const rows = page?.items ?? [];
  const narrowed = Boolean(search || category || from || to);
  const mayCancel = (expense: Expense) =>
    canWrite &&
    expense.status === "recorded" &&
    (seesAll || expense.recorded_by_id === session?.user.id);
  const columns = manyBranches ? 7 : 6;

  return (
    <div className="card">
      <div className="card-title">{seesAll ? tr("Every expense") : tr("What you wrote down")}</div>
      <Alert>{error}</Alert>
      <FilterBar
        active={[category, from, to].filter(Boolean).length}
        primary={
          <label className="field filter wide">
            <span>
              {tr("Search")} <em className="hint">{tr("number, who was paid, or note")}</em>
            </span>
            <input value={search} onChange={(e) => setSearch(e.target.value)} placeholder="E-2026-000003" />
          </label>
        }
      >
        <Picker
          label={tr("What for")}
          value={category}
          onChange={setCategory}
          options={[
            { value: "", label: tr("Everything") },
            ...EXPENSE_CATEGORIES.map((each) => ({ value: each, label: expenseCategoryLabel(each) })),
          ]}
        />
        <label className="field filter">
          <span>{tr("From|date")}</span>
          <input type="date" value={from} max={to || undefined} onChange={(e) => setFrom(e.target.value)} />
          <EthiopianDay value={from} />
        </label>
        <label className="field filter">
          <span>{tr("To|date")}</span>
          <input type="date" value={to} min={from || undefined} onChange={(e) => setTo(e.target.value)} />
          <EthiopianDay value={to} />
        </label>
      </FilterBar>

      {rows.length === 0 && !loading ? (
        <Empty title={narrowed ? tr("Nothing matches that") : tr("No expenses yet")}>
          <p>
            {narrowed
              ? tr("Widen the dates, or clear the search.")
              : tr("Write down rent, wages or transport as you pay them.")}
          </p>
        </Empty>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th data-fold="title">{tr("What for")}</th>
                <th data-fold="meta">{tr("Day")}</th>
                <th data-fold="meta">{tr("Number")}</th>
                <th data-fold="note">{tr("Who")}</th>
                {manyBranches && <th data-fold="note">{tr("Branch")}</th>}
                <th className="num" data-fold="amount">
                  {tr("Amount ({currency})", { currency: currencySymbol(currency) })}
                </th>
                <th data-fold="actions" />
              </tr>
            </thead>
            <tbody>
              {rows.map((expense) => {
                const cancelled = expense.status === "voided";
                const said = [expense.paid_to, expense.note].filter(Boolean).join(" · ");
                return (
                  <Fragment key={expense.id}>
                    <tr className={cancelled ? "is-cancelled" : undefined}>
                      <td>
                        {expenseCategoryLabel(expense.category)}
                        <div className="cart-sub muted">
                          {[said, paymentMethodLabel(expense.payment_method)].filter(Boolean).join(" · ")}
                        </div>
                        {cancelled && (
                          <div className="cart-sub" style={{ color: "var(--danger)" }}>
                            {tr("Cancelled by {name}: {reason}", {
                              name: expense.voided_by_name ?? "",
                              reason: expense.void_reason ?? "",
                            })}
                          </div>
                        )}
                      </td>
                      <td className="nowrap">{shortDate(expense.spent_on)}</td>
                      <td className="nowrap muted">{expense.number}</td>
                      <td className="muted">{expense.recorded_by_name ?? ""}</td>
                      {manyBranches && <td className="muted">{expense.branch_name ?? ""}</td>}
                      <td className="num amount-cell">{amount(expense.amount)}</td>
                      <td className="num">
                        {mayCancel(expense) && cancelling !== expense.id && (
                          <button type="button" className="link" onClick={() => setCancelling(expense.id)}>
                            {tr("Cancel it")}
                          </button>
                        )}
                      </td>
                    </tr>
                    {cancelling === expense.id && (
                      <tr>
                        <td colSpan={columns}>
                          <CancelExpense
                            expense={expense}
                            onDone={() => {
                              setCancelling(null);
                              onChanged();
                            }}
                            onBack={() => setCancelling(null)}
                          />
                        </td>
                      </tr>
                    )}
                  </Fragment>
                );
              })}
            </tbody>
          </table>
        </div>
      )}

      {page && page.total > 0 && (
        <p style={{ marginTop: 8 }}>
          <strong>
            {tr("Total: {amount}", { amount: money(page.total_amount, currency) })}
          </strong>{" "}
          <span className="muted">{tr("cancelled ones left out")}</span>
        </p>
      )}
      {page && (
        <Pager total={page.total} limit={PAGE} offset={offset} onOffset={setOffset} noun={tr("expenses|count")} />
      )}
    </div>
  );
}

function CancelExpense({
  expense,
  onDone,
  onBack,
}: {
  expense: Expense;
  onDone: () => void;
  onBack: () => void;
}) {
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await api.voidExpense(expense.id, reason.trim());
      onDone();
    } catch (cause) {
      setError(describeError(cause, tr("Could not cancel the expense")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <form onSubmit={submit}>
      <Alert>{error}</Alert>
      <Field
        label={tr("Why cancel {number}?", { number: expense.number })}
        hint={tr("it stays in the list, marked, and leaves the totals")}
      >
        <input value={reason} onChange={(e) => setReason(e.target.value)} minLength={3} maxLength={255} required autoFocus />
      </Field>
      <div className="row" style={{ gap: 8 }}>
        <button type="submit" disabled={busy || reason.trim().length < 3}>
          {busy ? tr("Saving…") : tr("Cancel this expense")}
        </button>
        <button type="button" className="secondary" onClick={onBack}>
          {tr("Keep it")}
        </button>
      </div>
    </form>
  );
}
