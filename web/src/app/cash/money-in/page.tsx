"use client";

/**
 * Money that came into the shop's account on a day, against that day's sales
 * (docs/payment-check.md).
 *
 * Most of it finds its sale by itself. What is left is what somebody has to
 * look at: money with no sale, and sales whose money nobody saw.
 */

import Link from "next/link";
import { Suspense, useCallback, useEffect, useRef, useState, type ReactNode } from "react";

import { AppShell } from "@/components/AppShell";
import { DayAndBranch, useDayAndBranch } from "@/components/DayAndBranch";
import { Alert, Drawer, Empty, PageHead, Pick, PickList, Stat } from "@/components/ui";
import {
  api,
  type BookedPayment,
  type LikelyPayer,
  type MoneyArrival,
  type MoneyDay,
} from "@/lib/api";
import { dateTime, money, paymentMethodLabel, timeOfDay } from "@/lib/format";
import { tr } from "@/lib/i18n";
import { bankOf, howItStands, payerOf, whatFor, whyThem } from "@/lib/money-in";
import { describeError, useSession } from "@/lib/session";

export default function MoneyInPage() {
  return (
    <AppShell>
      <Suspense fallback={<p className="muted">{tr("Loading…")}</p>}>
        <MoneyIn />
      </Suspense>
    </AppShell>
  );
}

type Arrival = MoneyDay["arrivals"][number];
type Unseen = MoneyDay["payments"][number];

function MoneyIn() {
  const { session, can } = useSession();
  const { day, branchId, asked, turnTo } = useDayAndBranch();
  const [today, setToday] = useState("");

  if (!can("report:sales")) {
    return <Alert kind="warn">{tr("Only the owner or a manager sees the day's money.")}</Alert>;
  }

  return (
    <>
      <PageHead
        title={tr("Money that came in")}
        subtitle={tr("What the bank's messages told, beside the day's sales.")}
        actions={
          <Link href={asked ? `/cash?${asked}` : "/cash"}>
            <button type="button" className="secondary">
              {tr("End of day")}
            </button>
          </Link>
        }
      />
      <DayAndBranch
        day={day || today}
        today={today}
        branchId={branchId}
        branches={session?.branches ?? []}
        onTurn={turnTo}
      />
      {/* Begun again for another day or branch, so that no figure of one ever
          stands under the date of another, however slow the answer. */}
      <OneDay key={`${day}:${branchId}`} day={day} branchId={branchId} onToday={setToday} />
    </>
  );
}

/** The nearest first: the same amount before any other, then by time. */
function nearest<T>(
  all: T[],
  amount: string,
  at: string,
  of: (one: T) => { amount: string; at: string },
): T[] {
  const apart = (one: T) => {
    const other = of(one);
    return {
      isOther: Math.abs(Number(other.amount) - Number(amount)) > 0.004,
      time: Math.abs(Date.parse(other.at) - Date.parse(at)),
    };
  };
  return [...all].sort((a, b) => {
    const [one, two] = [apart(a), apart(b)];
    if (one.isOther !== two.isOther) return one.isOther ? 1 : -1;
    return one.time - two.time;
  });
}

const facts = (...all: Array<string | null | undefined>) => all.filter(Boolean).join(" · ");

function OneDay({
  day,
  branchId,
  onToday,
}: {
  day: string;
  branchId: string;
  onToday: (today: string) => void;
}) {
  const { can, canWrite } = useSession();
  const [data, setData] = useState<MoneyDay | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [said, setSaid] = useState<{ words: string; undo?: () => Promise<void> } | null>(null);
  /** The money whose sale, or the sale whose money, is being chosen. */
  const [arrival, setArrival] = useState<Arrival | null>(null);
  const [payment, setPayment] = useState<Unseen | null>(null);
  const [busy, setBusy] = useState(false);
  // Only the last question's answer counts.
  const asked = useRef(0);

  const load = useCallback(async () => {
    const mine = ++asked.current;
    try {
      const answer = await api.moneyDay(day || undefined, branchId || undefined);
      if (mine !== asked.current) return;
      setData(answer);
      onToday(answer.today);
    } catch (problem) {
      if (mine === asked.current) setError(describeError(problem));
    }
  }, [day, branchId, onToday]);

  useEffect(() => {
    void load();
  }, [load]);

  /** Puts something right on the server, and offers to put it back. */
  async function act(run: () => Promise<void>, words: string, undo?: () => Promise<void>) {
    setArrival(null);
    setPayment(null);
    setSaid(null);
    setError(null);
    setBusy(true);
    try {
      await run();
      setSaid({ words, undo });
    } catch (problem) {
      setError(describeError(problem));
    }
    await load();
    setBusy(false);
  }

  if (!data) {
    return error ? <Alert>{error}</Alert> : <p className="muted">{tr("Loading…")}</p>;
  }

  if (!data.is_on) {
    return (
      <div className="card">
        <Empty title={tr("No phone reads the bank's messages yet")}>
          <p>
            {data.may_decide
              ? tr("Turn it on, and the money that comes in shows here beside your sales.")
              : tr("The owner of the shop can turn it on.")}
          </p>
          {data.may_decide && <Link href="/settings#payment-check">{tr("Payment check")} →</Link>}
        </Empty>
      </div>
    );
  }

  const sum = (value: string) => money(value, data.currency);
  const alone = data.arrivals.filter((one) => one.state === "alone" || one.state === "new");
  const tied = data.arrivals.filter((one) => one.state === "tied");
  const aside = data.arrivals.filter((one) => one.state === "aside");
  const isRight = alone.length === 0 && data.payments.length === 0;
  const mayOpen = can("sale:view");

  /** It paid what somebody owes. To undo it, its payment has to be found. */
  const giveToDebt = (one: Arrival, payer: LikelyPayer) =>
    void act(
      () => api.moneyForDebt(one.id, payer.customer_id),
      tr("Taken off what {name} owes.", { name: payer.name }),
      async () => {
        const now = await api.moneyDay(day || undefined, branchId || undefined);
        const payment = now.arrivals.find((other) => other.id === one.id)?.payment;
        if (payment) await api.untieMoney(one.id, payment.payment_id);
      },
    );

  const tie = (one: Arrival, sale: Unseen) =>
    void act(
      () => api.tieMoney(one.id, sale.payment_id),
      tr("Put together: {what}.", { what: whatFor(sale) }),
      () => api.untieMoney(one.id, sale.payment_id),
    );

  return (
    <>
      {data.phones
        .filter((phone) => phone.is_quiet)
        .map((phone) => (
          <Alert key={phone.name} kind="warn">
            {tr("{phone} was last heard from {when}. Money may have come in that is not shown here.", {
              phone: phone.name,
              when: dateTime(phone.last_seen_at),
            })}
          </Alert>
        ))}

      <div className="grid" style={{ margin: "14px 0 16px" }}>
        <Stat
          label={tr("Came in · {count}", { count: data.came_in.count })}
          value={sum(data.came_in.total)}
        />
        {data.with_sale.count > 0 && (
          <Stat label={`${tr("With a sale")} · ${data.with_sale.count}`} value={sum(data.with_sale.total)} />
        )}
        {data.no_sale.count > 0 && (
          <Stat
            label={`${tr("Without a sale")} · ${data.no_sale.count}`}
            value={sum(data.no_sale.total)}
            tone="warn"
          />
        )}
        {data.no_money.count > 0 && (
          <Stat
            label={`${tr("Sales without money")} · ${data.no_money.count}`}
            value={sum(data.no_money.total)}
            tone="danger"
          />
        )}
        {data.seen_by_hand.count > 0 && (
          <Stat
            label={`${tr("Seen by the owner")} · ${data.seen_by_hand.count}`}
            value={sum(data.seen_by_hand.total)}
          />
        )}
      </div>

      <Alert>{error}</Alert>
      {said && (
        <Alert kind="ok">
          {said.words}{" "}
          {said.undo && (
            <button
              type="button"
              className="link"
              disabled={busy}
              onClick={() => void act(said.undo!, tr("Undone."))}
            >
              {tr("Undo")}
            </button>
          )}
        </Alert>
      )}
      {isRight && <Alert kind="ok">{howItStands(data)}</Alert>}

      {alone.length > 0 && (
        <div className="card">
          <div className="card-title">{tr("Money without a sale")}</div>
          <Arrivals
            rows={alone}
            sum={sum}
            under={(one) => (one.state === "new" ? tr("just came, still looking") : null)}
            action={
              canWrite
                ? (one) => (
                    <button type="button" className="link" disabled={busy} onClick={() => setArrival(one)}>
                      {tr("Choose the sale")}
                    </button>
                  )
                : undefined
            }
          />
        </div>
      )}

      {data.payments.length > 0 && (
        <div className="card">
          <div className="card-title">{tr("Sales without money")}</div>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th data-fold="meta">{tr("Time")}</th>
                  <th data-fold="title">{tr("Sale")}</th>
                  <th data-fold="meta">{tr("Paid by")}</th>
                  <th data-fold="meta">{tr("Customer")}</th>
                  <th data-fold="meta">{tr("Recorded by")}</th>
                  <th className="num" data-fold="amount">{tr("Amount")}</th>
                  {canWrite && <th data-fold="actions" />}
                </tr>
              </thead>
              <tbody>
                {data.payments.map((one) => (
                  <tr key={one.payment_id}>
                    <td className="nowrap">{timeOfDay(one.at)}</td>
                    <td>
                      <What payment={one} mayOpen={mayOpen} />
                      {one.came_in && (
                        <div className="cell-note">
                          {tr("only {amount} came in", { amount: sum(one.came_in) })}
                        </div>
                      )}
                      {one.is_new && (
                        <div className="cell-note">{tr("just now, may still come")}</div>
                      )}
                    </td>
                    <td>{facts(paymentMethodLabel(one.method), one.reference)}</td>
                    {/* A debt is named after whose it is already. */}
                    <td>{one.is_debt ? "" : (one.customer_name ?? "")}</td>
                    <td>{one.taken_by ?? ""}</td>
                    <td className="num">{sum(one.amount)}</td>
                    {canWrite && (
                      <td className="num">
                        <button
                          type="button"
                          className="link"
                          disabled={busy}
                          onClick={() => setPayment(one)}
                        >
                          {tr("Choose the money")}
                        </button>
                      </td>
                    )}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {tied.length > 0 && (
        <details className="card fold-card">
          <summary>
            {tr("With a sale")} · {tied.length}
          </summary>
          <Arrivals
            rows={tied}
            sum={sum}
            under={(one) =>
              one.over ? tr("{amount} too much", { amount: sum(one.over) }) : null
            }
            sale={(one) =>
              one.payment && (
                <>
                  <What payment={one.payment} mayOpen={mayOpen} />
                  {one.payment.is_debt && !one.payment.taken_by && (
                    <div className="cell-note">{tr("by itself, from the bank's message")}</div>
                  )}
                </>
              )
            }
            action={
              canWrite
                ? (one) => (
                    <button
                      type="button"
                      className="link"
                      disabled={busy}
                      onClick={() =>
                        void act(
                          () => api.untieMoney(one.id, one.payment!.payment_id),
                          tr("Taken apart."),
                          // One that the message wrote down is gone with it:
                          // it is given back to the customer, not tied again.
                          one.payment!.is_debt && !one.payment!.taken_by
                            ? () => api.moneyForDebt(one.id, one.payment!.customer_id!)
                            : () => api.tieMoney(one.id, one.payment!.payment_id),
                        )
                      }
                    >
                      {one.payment!.is_debt
                        ? tr("It was not for this debt")
                        : tr("It was not for this sale")}
                    </button>
                  )
                : undefined
            }
          />
        </details>
      )}

      {aside.length > 0 && (
        <details className="card fold-card">
          <summary>
            {tr("Not the shop's money")} · {aside.length}
          </summary>
          <Arrivals
            rows={aside}
            sum={sum}
            action={
              canWrite && data.may_decide
                ? (one) => (
                    <button
                      type="button"
                      className="link"
                      disabled={busy}
                      onClick={() =>
                        void act(
                          () => api.setMoneyAside(one.id, false),
                          tr("Counted with the shop's money again."),
                          () => api.setMoneyAside(one.id, true),
                        )
                      }
                    >
                      {tr("It is the shop's money")}
                    </button>
                  )
                : undefined
            }
          />
        </details>
      )}

      {arrival && (
        <Drawer
          title={`${sum(arrival.amount)} · ${payerOf(arrival)}`}
          onClose={() => setArrival(null)}
        >
          <p>
            {data.payments.length > 0
              ? tr("Which sale was it for?")
              : tr("No sale of this day is waiting for its money.")}
          </p>
          <PickList>
            {nearest(data.payments, arrival.amount, arrival.arrived_at, (one) => one).map((one) => (
              <Pick
                key={one.payment_id}
                name={`${sum(one.amount)} · ${whatFor(one)}`}
                meta={facts(
                  paymentMethodLabel(one.method),
                  one.taken_by,
                  timeOfDay(one.at),
                  one.reference,
                )}
                action={tr("This one")}
                onPick={() => tie(arrival, one)}
              />
            ))}
          </PickList>
          {can("credit:payment") && (
            <WhoOwes arrival={arrival} sum={sum} onPick={(payer) => giveToDebt(arrival, payer)} />
          )}
          {data.may_decide && (
            <button
              type="button"
              className="secondary"
              onClick={() =>
                void act(
                  () => api.setMoneyAside(arrival.id, true),
                  tr("Left out of the shop's money."),
                  () => api.setMoneyAside(arrival.id, false),
                )
              }
            >
              {tr("It is not the shop's money")}
            </button>
          )}
        </Drawer>
      )}

      {payment && (
        <Drawer
          title={`${sum(payment.amount)} · ${whatFor(payment)}`}
          onClose={() => setPayment(null)}
        >
          <p>
            {alone.length > 0
              ? tr("Which money was for it?")
              : tr("No money of this day is left without a sale.")}
          </p>
          <PickList>
            {nearest(alone, payment.amount, payment.at, (one) => ({
              amount: one.amount,
              at: one.arrived_at,
            })).map((one) => (
              <Pick
                key={one.id}
                name={`${sum(one.amount)} · ${payerOf(one)}`}
                meta={facts(bankOf(one), timeOfDay(one.arrived_at), one.reference)}
                action={tr("This one")}
                onPick={() => tie(one, payment)}
              />
            ))}
          </PickList>
          {data.may_decide && (
            <button
              type="button"
              className="secondary"
              onClick={() =>
                void act(
                  () => api.saySeen(payment.payment_id, true),
                  tr("Kept: you saw it yourself."),
                  () => api.saySeen(payment.payment_id, false),
                )
              }
            >
              {tr("I saw this money in the account")}
            </button>
          )}
        </Drawer>
      )}
    </>
  );
}

/** Or it was for a debt: who owes, those it may be from before the others. */
function WhoOwes({
  arrival,
  sum,
  onPick,
}: {
  arrival: Arrival;
  sum: (value: string) => string;
  onPick: (payer: LikelyPayer) => void;
}) {
  const [payers, setPayers] = useState<LikelyPayer[] | null>(null);
  const [showsAll, setShowsAll] = useState(false);

  useEffect(() => {
    let gone = false;
    api
      .likelyPayers(arrival.id)
      .then((answer) => {
        if (!gone) setPayers(answer);
      })
      .catch(() => undefined);
    return () => {
      gone = true;
    };
  }, [arrival.id]);

  if (!payers || payers.length === 0) return null;
  const shown = showsAll ? payers : payers.slice(0, 5);
  return (
    <>
      <p>{tr("Or was it for a debt? Whose?")}</p>
      <PickList>
        {shown.map((payer) => (
          <Pick
            key={payer.customer_id}
            name={payer.name}
            meta={facts(tr("owes {amount}", { amount: sum(payer.owed) }), whyThem(payer))}
            action={tr("This one")}
            onPick={() => onPick(payer)}
          />
        ))}
      </PickList>
      {shown.length < payers.length && (
        <p>
          <button type="button" className="link" onClick={() => setShowsAll(true)}>
            {tr("Everybody who owes")}
          </button>
        </p>
      )}
    </>
  );
}

/** What a payment was for, leading to its sale for whoever may see one. */
function What({ payment, mayOpen }: { payment: BookedPayment; mayOpen: boolean }) {
  if (payment.is_debt && payment.customer_id) {
    return <Link href={`/contacts?customer=${payment.customer_id}`}>{whatFor(payment)}</Link>;
  }
  if (!payment.sale_id || !mayOpen) return <>{whatFor(payment)}</>;
  return <Link href={`/sales/${payment.sale_id}`}>{whatFor(payment)}</Link>;
}

/** Money that came in, a row each. */
function Arrivals<Row extends MoneyArrival>({
  rows,
  sum,
  under,
  sale,
  action,
}: {
  rows: Row[];
  sum: (value: string) => string;
  /** What to know about one, under who sent it. */
  under?: (one: Row) => string | null;
  sale?: (one: Row) => ReactNode;
  action?: (one: Row) => ReactNode;
}) {
  return (
    <div className="table-wrap">
      <table>
        <thead>
          <tr>
            <th data-fold="meta">{tr("Time")}</th>
            <th data-fold="title">{tr("Who paid")}</th>
            {sale && <th data-fold="meta">{tr("Sale")}</th>}
            <th data-fold="meta">{tr("Bank")}</th>
            <th data-fold="meta">{tr("Payment number")}</th>
            <th className="num" data-fold="amount">{tr("Amount")}</th>
            {action && <th data-fold="actions" />}
          </tr>
        </thead>
        <tbody>
          {rows.map((one) => {
            const note = under?.(one);
            return (
              <tr key={one.id}>
                <td className="nowrap">{timeOfDay(one.arrived_at)}</td>
                <td>
                  {payerOf(one)}
                  {note && <div className="cell-note">{note}</div>}
                </td>
                {sale && <td>{sale(one)}</td>}
                <td>{bankOf(one)}</td>
                <td>{one.reference ?? ""}</td>
                <td className="num">{sum(one.amount)}</td>
                {action && <td className="num">{action(one)}</td>}
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}
