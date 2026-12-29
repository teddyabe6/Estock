"use client";

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { Fragment, Suspense, useCallback, useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { Claims, WriteToCustomer } from "@/components/CustomerDebt";
import { PaymentForm } from "@/components/PaymentForm";
import {
  Alert,
  Badge,
  Drawer,
  Empty,
  EthiopianDay,
  Field,
  FilterBar,
  GroupRow,
  nextOrder,
  ordering,
  PageHead,
  Pager,
  Picker,
  SortableHead,
  Stat,
  Tabs,
} from "@/components/ui";
import {
  api,
  type CreditSort,
  type CreditSummary,
  type CreditTransaction,
  type FollowUp,
  type MessageKind,
  type Page,
  type Payment,
  type PaymentClaim,
} from "@/lib/api";
import { amount, currencySymbol, dateTime, dueLabel, followUpLabel, money, paymentMethodLabel, shortDate } from "@/lib/format";
import { describeError, useSession } from "@/lib/session";
import { countOf, english, translated, tr, trRich } from "@/lib/i18n";

const VIEWS = [
  { value: "outstanding", label: english("Outstanding") },
  { value: "due_today", label: english("Due today") },
  { value: "due_soon", label: english("Due soon") },
  { value: "overdue", label: english("Overdue") },
  { value: "partially_paid", label: english("Part paid") },
  { value: "paid", label: english("Paid") },
  { value: "all", label: english("All") },
] as const;

type View = (typeof VIEWS)[number]["value"];
type Kind = "receivable" | "payable";

const PAGE = 50;

/**
 * An order as one choice rather than a column and a direction to assemble.
 * By name is an order too: ask for it that way and everything one customer
 * owes arrives together, which is all grouping is.
 */
const ORDERS = [
  { value: "due", label: english("Due soonest"), sort: "due", direction: "asc" },
  { value: "latest", label: english("Due latest"), sort: "due", direction: "desc" },
  { value: "most", label: english("Most outstanding"), sort: "outstanding", direction: "desc" },
  { value: "least", label: english("Least outstanding"), sort: "outstanding", direction: "asc" },
  { value: "newest", label: english("Newest first"), sort: "issued", direction: "desc" },
  { value: "name", label: english("By name"), sort: "name", direction: "asc" },
] as const satisfies ReadonlyArray<{
  value: string;
  label: string;
  sort: CreditSort;
  direction: "asc" | "desc";
}>;

export default function CreditPage() {
  return (
    <AppShell>
      <Suspense fallback={<p className="muted">{tr("Loading…")}</p>}>
        <Credit />
      </Suspense>
    </AppShell>
  );
}

function Credit() {
  const { session, can, canWrite } = useSession();
  const params = useSearchParams();
  const currency = session?.currency ?? "ETB";
  const canSeePayables = can("purchase:view");

  const [kind, setKind] = useState<Kind>(
    params.get("kind") === "payable" && canSeePayables ? "payable" : "receivable",
  );
  // Opened from a figure on the dashboard, the list arrives already on the
  // view that figure came from.
  const [view, setView] = useState<View>(() => {
    const asked = params.get("view");
    return VIEWS.some((v) => v.value === asked) ? (asked as View) : "outstanding";
  });
  const [search, setSearch] = useState("");
  const [branchId, setBranchId] = useState("");
  const [order, setOrder] = useState("due");
  const [offset, setOffset] = useState(0);
  const [summary, setSummary] = useState<CreditSummary | null>(null);
  const [page, setPage] = useState<Page<CreditTransaction> | null>(null);
  const [claims, setClaims] = useState<PaymentClaim[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [openId, setOpenId] = useState<string | null>(params.get("open"));

  const chosen = ordering(ORDERS, order);
  const branches = session?.branches ?? [];
  const items = page?.items ?? [];

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const [summaryResult, result] = await Promise.all([
        api.creditSummary(kind),
        api.creditTransactions({
          kind,
          view,
          branch_id: branchId || undefined,
          q: search || undefined,
          sort: chosen.sort,
          direction: chosen.direction,
          limit: PAGE,
          offset,
        }),
      ]);
      setSummary(summaryResult);
      setPage(result);
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not load credit")));
    } finally {
      setLoading(false);
    }
  }, [kind, view, branchId, search, chosen.sort, chosen.direction, offset]);

  useEffect(() => {
    const timer = setTimeout(() => void load(), 200);
    return () => clearTimeout(timer);
  }, [load]);

  const loadClaims = useCallback(async () => {
    try {
      setClaims(await api.claims());
    } catch {
      // The balances stand without them.
    }
  }, []);

  useEffect(() => {
    void loadClaims();
  }, [loadClaims]);

  // Narrowing the list invalidates where you were in it: page three of what
  // everybody owes is not page three of what one customer owes.
  useEffect(() => {
    setOffset(0);
  }, [kind, view, branchId, search, order]);

  const headSort = (by: CreditSort) => setOrder(nextOrder(ORDERS, chosen, by).value);

  return (
    <>
      <PageHead
        title={tr("Credit")}
        subtitle={kind === "receivable" ? tr("What customers owe you") : tr("What you owe suppliers")}
        actions={
          <>
            {canSeePayables && (
              <Tabs
                value={kind}
                options={[
                  { value: "receivable", label: tr("Receivables") },
                  { value: "payable", label: tr("Payables") },
                ]}
                onChange={setKind}
              />
            )}
            {can("report:credit") && (
              <button
                type="button"
                className="secondary"
                onClick={() =>
                  api
                    .exportCredit(kind, view, search || undefined)
                    .catch((c) => setError(describeError(c)))
                }
              >
                {tr("Export CSV")}
              </button>
            )}
          </>
        }
      />

      <Alert>{error}</Alert>

      {kind === "receivable" && (
        <Claims
          claims={claims}
          currency={currency}
          mayAnswer={canWrite && can("credit:payment")}
          onAnswered={() => {
            void loadClaims();
            void load();
          }}
        />
      )}

      {summary && (
        <div className="grid" style={claims.length > 0 ? { marginTop: 14 } : undefined}>
          <Stat
            label={tr("Total outstanding")}
            value={money(summary.total_outstanding, currency)}
            note={countOf(summary.transaction_count, "1 balance", "{count} balances")}
          />
          <Stat
            label={tr("Due today")}
            value={money(summary.due_today, currency)}
            tone={Number(summary.due_today) > 0 ? "warn" : "muted"}
          />
          <Stat
            label={tr("Due within 7 days")}
            value={money(summary.due_within_7_days, currency)}
            tone={Number(summary.due_within_7_days) > 0 ? "warn" : "muted"}
          />
          <Stat
            label={tr("Overdue")}
            value={money(summary.overdue, currency)}
            tone={Number(summary.overdue) > 0 ? "danger" : "muted"}
          />
          <Stat
            label={tr("No due date")}
            value={money(summary.no_due_date, currency)}
            note={tr("Outstanding, but never marked overdue")}
          />
        </div>
      )}

      <div className="card" style={{ marginTop: 14 }}>
        <Tabs value={view} options={translated(VIEWS)} onChange={setView} />

        <FilterBar
          active={[branchId, order === "due" ? "" : order].filter(Boolean).length}
          primary={
            <label className="field filter wide">
              <span>
                {tr("Search")} <em className="hint">{tr("reference or name")}</em>
              </span>
              <input
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                placeholder={kind === "receivable" ? tr("A customer, or CR-…") : tr("A supplier, or CR-…")}
              />
            </label>
          }
        >
          {branches.length > 1 && (
            <Picker
              label={tr("Branch")}
              value={branchId}
              onChange={setBranchId}
              options={[
                { value: "", label: tr("All branches") },
                ...branches.map((branch) => ({ value: branch.id, label: branch.name })),
              ]}
            />
          )}
          <Picker label={tr("Order|sort")} value={order} onChange={setOrder} options={translated(ORDERS)} />
        </FilterBar>

        {items.length === 0 && !loading ? (
          <Empty title={search ? tr("Nothing matches that") : tr("Nothing here")}>
            <p>{search ? tr("Try part of the name, or the reference.") : tr("No balances match this view.")}</p>
          </Empty>
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  {/* On a phone the row is the phone app's: who and how much,
                      when it falls due and how it stands, then its number. */}
                  <th data-fold="note">{tr("Reference")}</th>
                  <SortableHead
                    label={kind === "receivable" ? tr("Customer") : tr("Supplier")}
                    by="name"
                    sort={chosen.sort}
                    direction={chosen.direction}
                    onSort={headSort}
                    fold="title"
                  />
                  <SortableHead
                    label={tr("Due")}
                    by="due"
                    sort={chosen.sort}
                    direction={chosen.direction}
                    onSort={headSort}
                    fold="meta"
                  />
                  <th className="num" data-fold="hide">
                    {tr("Total ({currency})", { currency: currencySymbol(currency) })}
                  </th>
                  <th className="num" data-fold="fact">{tr("Paid|amount")}</th>
                  <SortableHead
                    label={tr("Balance")}
                    by="outstanding"
                    className="num"
                    sort={chosen.sort}
                    direction={chosen.direction}
                    onSort={headSort}
                    fold="amount"
                  />
                  <th data-fold="status">{tr("Status")}</th>
                </tr>
              </thead>
              <tbody>
                {items.map((row, index) => {
                  const heading =
                    chosen.sort === "name" &&
                    (index === 0 ||
                      items[index - 1].counterparty_name !== row.counterparty_name)
                      ? (row.counterparty_name ?? tr("Not named"))
                      : null;
                  return (
                    <Fragment key={row.id}>
                      {heading && <GroupRow label={heading} span={7} />}
                      <tr>
                        {/* Under a name's heading the row has no name of its
                            own to lead with, so on a phone its reference does. */}
                        <td className="nowrap" data-fold-as={chosen.sort === "name" ? "title" : undefined}>
                          <button type="button" className="link row-link" onClick={() => setOpenId(row.id)}>
                            {row.reference}
                          </button>
                        </td>
                        {/* Under its own heading the name would be on every
                            row of the group, saying nothing new each time. */}
                        <td>
                          {chosen.sort === "name" ? (
                            ""
                          ) : (
                            (row.counterparty_name ?? <span className="muted">{tr("Not named")}</span>)
                          )}
                        </td>
                        <td className={row.is_overdue ? "nowrap is-overdue" : "muted nowrap"}>
                          {dueLabel(row.due_date, row.is_overdue, row.days_overdue)}
                        </td>
                        <td className="num">{amount(row.original_amount)}</td>
                        <td className="num muted" data-fold-as={Number(row.amount_paid) > 0 ? undefined : "hide"}>
                          {amount(row.amount_paid)}
                        </td>
                        <td className="num">
                          <strong>{amount(row.balance)}</strong>
                        </td>
                        <td className="nowrap">
                          <Badge status={row.status} />
                        </td>
                      </tr>
                    </Fragment>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}

        {page && (
          <Pager
            total={page.total}
            limit={PAGE}
            offset={offset}
            onOffset={setOffset}
            noun={tr("balances|count")}
          />
        )}
      </div>

      {openId && (
        <TransactionDrawer
          id={openId}
          currency={currency}
          onClose={() => setOpenId(null)}
          onChanged={() => void load()}
        />
      )}
    </>
  );
}

/**
 * Everything about one balance: payments (with reversal), follow-up activity,
 * due-date changes and cancellation — each behind its own permission
 * (PRD 11.3, 11.6, 11.7).
 */
function TransactionDrawer({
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
  const [transaction, setTransaction] = useState<CreditTransaction | null>(null);
  const [payments, setPayments] = useState<Payment[]>([]);
  const [activities, setActivities] = useState<FollowUp[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [panel, setPanel] = useState<"none" | "pay" | "followup" | "due">("none");
  /** The message being written to them, and the payment it thanks them for. */
  const [writing, setWriting] = useState<{ kind: MessageKind; paymentId?: string } | null>(null);
  const [justPaid, setJustPaid] = useState<Payment | null>(null);

  const load = useCallback(async (): Promise<Payment[]> => {
    try {
      const [t, p, a] = await Promise.all([
        api.creditTransaction(id),
        api.creditPayments(id),
        api.creditActivities(id),
      ]);
      setTransaction(t);
      setPayments(p);
      setActivities(a);
      setError(null);
      return p;
    } catch (cause) {
      setError(describeError(cause, tr("Could not load this balance")));
      return [];
    }
  }, [id]);

  useEffect(() => {
    void load();
  }, [load]);

  /** Does it and shows the balance again. */
  async function run(action: () => Promise<unknown>, fallback: string): Promise<void> {
    setJustPaid(null);
    try {
      await action();
      setPanel("none");
      await load();
      onChanged();
    } catch (cause) {
      setError(describeError(cause, fallback));
    }
  }

  /** The payment just written down is the one that was not there before. */
  async function paid() {
    const before = new Set(payments.map((payment) => payment.id));
    setPanel("none");
    setJustPaid((await load()).find((payment) => !before.has(payment.id)) ?? null);
    onChanged();
  }

  /** A customer with a name, who can be written to. */
  const theirs = transaction?.kind === "receivable" ? transaction.customer_id : null;
  const mayWrite = Boolean(theirs) && canWrite && can("credit:followup");

  const open =
    transaction && transaction.status !== "cancelled" && Number(transaction.balance) > 0;

  return (
    <Drawer title={transaction ? transaction.reference : tr("Loading…")} onClose={onClose}>
      <Alert>{error}</Alert>
      {transaction && (
        <>
          <div className="grid">
            <Stat
              label={tr("Balance")}
              value={money(transaction.balance, currency)}
              tone={transaction.is_overdue ? "danger" : "muted"}
            />
            <Stat
              label={tr("Due")}
              value={dueLabel(transaction.due_date, transaction.is_overdue, transaction.days_overdue)}
              note={transaction.due_date ? shortDate(transaction.due_date) : tr("Outstanding, never overdue")}
            />
          </div>
          <p className="muted" style={{ fontSize: "0.9rem" }}>
            {theirs ? (
              <Link href={`/contacts?customer=${theirs}`}>{transaction.counterparty_name}</Link>
            ) : (
              (transaction.counterparty_name ?? tr("Not named"))
            )}{" "}
            ·{" "}
            {tr("issued {date}", { date: shortDate(transaction.issued_on) })} ·{" "}
            {tr("{total} total, {paid} paid", {
              total: money(transaction.original_amount, currency),
              paid: money(transaction.amount_paid, currency),
            })}{" "}
            · <Badge status={transaction.status} />
          </p>
          {transaction.what_for && <p style={{ marginTop: 0 }}>{transaction.what_for}</p>}
          {transaction.agreement_note && (
            <p className="muted" style={{ fontSize: "0.9rem" }}>
              {tr("Agreement: {note}", { note: transaction.agreement_note })}
            </p>
          )}
          {transaction.status === "cancelled" && (
            <Alert kind="warn">
              {transaction.cancel_reason
                ? tr("Cancelled: {reason}. The record is kept.", { reason: transaction.cancel_reason })
                : tr("Cancelled. The record is kept.")}
            </Alert>
          )}

          {justPaid && mayWrite && (
            <Alert kind="ok">
              {tr("{amount} taken. {left} is left.", {
                amount: money(justPaid.handover_amount ?? justPaid.amount, currency),
                left: money(transaction.balance, currency),
              })}{" "}
              <button
                type="button"
                className="link"
                onClick={() => setWriting({ kind: "thanks", paymentId: justPaid.id })}
              >
                {tr("Write and thank them")}
              </button>
            </Alert>
          )}
          {writing && theirs && (
            <WriteToCustomer
              customerId={theirs}
              name={transaction.counterparty_name ?? ""}
              kind={writing.kind}
              paymentId={writing.paymentId}
              onClose={(noted) => {
                setWriting(null);
                if (noted) void load();
              }}
            />
          )}

          {canWrite && open && (
            <div className="row" style={{ marginBottom: 14 }}>
              {can("credit:payment") && (
                <button
                  type="button"
                  onClick={() => {
                    setJustPaid(null);
                    setPanel("pay");
                  }}
                >
                  {tr("Record payment")}
                </button>
              )}
              {mayWrite && (
                <button
                  type="button"
                  className="secondary"
                  onClick={() => setWriting({ kind: "reminder" })}
                >
                  {tr("Send a reminder")}
                </button>
              )}
              {can("credit:followup") && (
                <button type="button" className="secondary" onClick={() => setPanel("followup")}>
                  {tr("Log follow-up")}
                </button>
              )}
              {can("credit:duedate") && (
                <button type="button" className="secondary" onClick={() => setPanel("due")}>
                  {tr("Change due date")}
                </button>
              )}
              {can("credit:cancel") && (
                <button
                  type="button"
                  className="secondary"
                  onClick={() => {
                    const reason = window.prompt(
                      tr("Why cancel this balance? It stays on record as cancelled."),
                    );
                    if (reason && reason.trim().length >= 3) {
                      void run(() => api.cancelCredit(id, reason.trim()), tr("Could not cancel"));
                    }
                  }}
                >
                  {tr("Cancel balance")}
                </button>
              )}
              {/* Whoever wrote it down a moment ago may take it back. */}
              {transaction.may_take_back && !can("credit:cancel") && (
                <button
                  type="button"
                  className="secondary"
                  onClick={() => {
                    const reason = window.prompt(tr("Why take this back? It stays on record."));
                    if (reason && reason.trim().length >= 3) {
                      void run(() => api.cancelCredit(id, reason.trim()), tr("Could not cancel"));
                    }
                  }}
                >
                  {tr("Take it back")}
                </button>
              )}
            </div>
          )}

          {panel === "pay" && (
            <PaymentForm
              title={tr("Record a payment")}
              explained={tr(
                "Outstanding: {amount}. Part payments are fine; more than the balance is refused.",
                { amount: money(transaction.balance, currency) },
              )}
              balance={transaction.balance}
              currency={currency}
              comesIn={transaction.kind === "receivable"}
              send={(body) => api.recordCreditPayment(id, body)}
              onPaid={() => void paid()}
              onCancel={() => {
                setPanel("none");
                // It may have been taken off by itself in the meantime.
                void load();
              }}
            />
          )}
          {panel === "followup" && (
            <FollowUpForm
              onSubmit={(body) => run(() => api.addFollowUp(id, body), tr("Could not log the follow-up"))}
              onCancel={() => setPanel("none")}
            />
          )}
          {panel === "due" && (
            <DueDateForm
              current={transaction.due_date}
              onSubmit={(body) =>
                run(() => api.changeDueDate(id, body), tr("Could not change the due date"))
              }
              onCancel={() => setPanel("none")}
            />
          )}

          <div className="card">
            <div className="card-title">{tr("Payments")}</div>
            {payments.length === 0 ? (
              <p className="muted" style={{ margin: 0 }}>
                {tr("No payments yet.")}
              </p>
            ) : (
              <div className="table-wrap">
                <table>
                  <thead>
                    <tr>
                      <th data-fold="meta">{tr("When")}</th>
                      <th data-fold="title">{tr("Method")}</th>
                      <th className="num" data-fold="amount">{tr("Amount")}</th>
                      <th data-fold="actions" />
                    </tr>
                  </thead>
                  <tbody>
                    {payments.map((payment) => (
                      <tr key={payment.id} style={payment.is_reversed ? { opacity: 0.6 } : undefined}>
                        <td className="nowrap">{dateTime(payment.paid_at)}</td>
                        <td>
                          {paymentMethodLabel(payment.method)}
                          {payment.reference ? <span className="muted"> · {payment.reference}</span> : null}
                          {payment.by_itself && (
                            <div className="cell-note">{tr("by itself, from the bank's message")}</div>
                          )}
                          {payment.handover_amount && (
                            <div className="cell-note">
                              {tr("part of {amount} paid at once", {
                                amount: money(payment.handover_amount, currency),
                              })}
                            </div>
                          )}
                          {payment.is_reversed && (
                            <div className="muted" style={{ fontSize: "0.8rem" }}>
                              {payment.reversal_reason
                                ? tr("reversed: {reason}", { reason: payment.reversal_reason })
                                : tr("reversed")}
                            </div>
                          )}
                        </td>
                        <td
                          className="num"
                          style={payment.is_reversed ? { textDecoration: "line-through" } : undefined}
                        >
                          {amount(payment.amount)}
                        </td>
                        <td className="num">
                          {/* A return's credit note was never paid in: nothing to undo. */}
                          {canWrite &&
                            can("credit:payment") &&
                            !payment.is_reversed &&
                            payment.method !== "credit_note" &&
                            transaction.status !== "cancelled" && (
                              <button
                                type="button"
                                className="link"
                                onClick={() => {
                                  const reason = window.prompt(
                                    payment.handover_amount
                                      ? tr(
                                          "They paid {amount} at once. All of it is undone, on every debt it went to. Why?",
                                          { amount: money(payment.handover_amount, currency) },
                                        )
                                      : tr("Why reverse this payment? The original row is kept."),
                                  );
                                  if (reason && reason.trim().length >= 3) {
                                    void run(
                                      () => api.reversePayment(payment.id, reason.trim()),
                                      tr("Could not reverse"),
                                    );
                                  }
                                }}
                              >
                                {tr("Reverse")}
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

          <div className="card">
            <div className="card-title">{tr("Follow-up")}</div>
            <p className="muted" style={{ fontSize: "0.85rem", marginTop: 0 }}>
              {tr("A logged call or promise never changes the balance; only a payment does.")}
            </p>
            {activities.length === 0 ? (
              <p className="muted" style={{ margin: 0 }}>
                {tr("Nothing logged yet.")}
              </p>
            ) : (
              <ul className="checklist">
                {activities.map((activity) => (
                  <li key={activity.id}>
                    <div>
                      <strong>{followUpLabel(activity.kind)}</strong>{" "}
                      <span className="muted" style={{ fontSize: "0.85rem" }}>
                        {dateTime(activity.occurred_at)}
                      </span>
                      {activity.promised_amount && (
                        <div className="muted" style={{ fontSize: "0.9rem" }}>
                          {activity.promised_date
                            ? tr("Promised {amount} by {date}", {
                                amount: money(activity.promised_amount, currency),
                                date: shortDate(activity.promised_date),
                              })
                            : tr("Promised {amount}", { amount: money(activity.promised_amount, currency) })}
                        </div>
                      )}
                      {activity.note && <div style={{ fontSize: "0.9rem" }}>{activity.note}</div>}
                      {activity.outcome && (
                        <div className="muted" style={{ fontSize: "0.85rem" }}>
                          {tr("Outcome: {outcome}", { outcome: activity.outcome })}
                        </div>
                      )}
                    </div>
                  </li>
                ))}
              </ul>
            )}
          </div>
        </>
      )}
    </Drawer>
  );
}

function FollowUpForm({
  onSubmit,
  onCancel,
}: {
  onSubmit: (body: Record<string, unknown>) => Promise<unknown>;
  onCancel: () => void;
}) {
  const [kind, setKind] = useState("called");
  const [note, setNote] = useState("");
  const [promisedAmount, setPromisedAmount] = useState("");
  const [promisedDate, setPromisedDate] = useState("");
  const [busy, setBusy] = useState(false);

  return (
    <form
      className="card"
      onSubmit={(event) => {
        event.preventDefault();
        setBusy(true);
        void onSubmit({
          kind,
          note: note || undefined,
          promised_amount: kind === "promise_to_pay" && promisedAmount ? promisedAmount : undefined,
          promised_date: kind === "promise_to_pay" && promisedDate ? promisedDate : undefined,
        }).finally(() => setBusy(false));
      }}
    >
      <div className="card-title">{tr("Log a follow-up")}</div>
      <div className="grid">
        <Field label={tr("What happened")}>
          <select value={kind} onChange={(e) => setKind(e.target.value)}>
            <option value="called">{tr("Called")}</option>
            <option value="message_sent">{tr("Message sent")}</option>
            <option value="promise_to_pay">{tr("Promise to pay")}</option>
            <option value="arrangement">{tr("Arrangement discussed")}</option>
            <option value="note">{tr("Note")}</option>
          </select>
        </Field>
        {kind === "promise_to_pay" && (
          <>
            <Field label={tr("Promised amount")} hint={tr("optional")}>
              <input value={promisedAmount} onChange={(e) => setPromisedAmount(e.target.value)} inputMode="decimal" />
            </Field>
            <Field label={tr("Promised by")} hint={tr("optional")}>
              <input type="date" value={promisedDate} onChange={(e) => setPromisedDate(e.target.value)} />
              <EthiopianDay value={promisedDate} />
            </Field>
          </>
        )}
      </div>
      <Field label={tr("Note")} hint={tr("optional")}>
        <textarea rows={2} value={note} onChange={(e) => setNote(e.target.value)} />
      </Field>
      <div className="row">
        <button type="submit" disabled={busy}>
          {busy ? tr("Saving…") : tr("Log it")}
        </button>
        <button type="button" className="secondary" onClick={onCancel}>
          {tr("Cancel")}
        </button>
      </div>
    </form>
  );
}

function DueDateForm({
  current,
  onSubmit,
  onCancel,
}: {
  current: string | null;
  onSubmit: (body: { due_date?: string | null; due_date_preset?: string; note?: string }) => Promise<unknown>;
  onCancel: () => void;
}) {
  const [choice, setChoice] = useState<string>(current ? "custom" : "none");
  const [date, setDate] = useState(current ?? "");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);

  return (
    <form
      className="card"
      onSubmit={(event) => {
        event.preventDefault();
        setBusy(true);
        const body =
          choice === "none"
            ? { due_date: null, note: note || undefined }
            : choice === "custom"
              ? { due_date: date, note: note || undefined }
              : { due_date_preset: choice, note: note || undefined };
        void onSubmit(body).finally(() => setBusy(false));
      }}
    >
      <div className="card-title">{tr("Change the due date")}</div>
      <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
        {tr("Reminders are rescheduled and the overdue state recomputed. The change is audited.")}
      </p>
      <div className="grid">
        <Field label={tr("Due")}>
          <select value={choice} onChange={(e) => setChoice(e.target.value)}>
            <option value="none">{tr("No due date")}</option>
            <option value="today">{tr("Today")}</option>
            <option value="tomorrow">{tr("Tomorrow")}</option>
            <option value="7_days">{tr("In 7 days")}</option>
            <option value="15_days">{tr("In 15 days")}</option>
            <option value="30_days">{tr("In 30 days")}</option>
            <option value="custom">{tr("A specific date")}</option>
          </select>
        </Field>
        {choice === "custom" && (
          <Field label={tr("Date")}>
            <input type="date" value={date} onChange={(e) => setDate(e.target.value)} required />
            <EthiopianDay value={date} />
          </Field>
        )}
      </div>
      <Field label={tr("Why")} hint={tr("optional")}>
        <input value={note} onChange={(e) => setNote(e.target.value)} />
      </Field>
      <div className="row">
        <button type="submit" disabled={busy}>
          {busy ? tr("Saving…") : tr("Save due date")}
        </button>
        <button type="button" className="secondary" onClick={onCancel}>
          {tr("Cancel")}
        </button>
      </div>
    </form>
  );
}
