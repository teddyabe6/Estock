"use client";

/**
 * End of the day: the money taken by each way of paying — at the till and on
 * debts paid back — and what went out, and for one branch what should be in
 * its drawer. Somebody counts what is really there; the count and the
 * difference are kept, and a recount replaces it.
 */

import Link from "next/link";
import { Suspense, useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { DayAndBranch, useDayAndBranch } from "@/components/DayAndBranch";
import { Alert, Field, PageHead, Stat } from "@/components/ui";
import { api, type CashDay, type CashWay, type MoneyDay } from "@/lib/api";
import { money, paymentMethodLabel, shortDate } from "@/lib/format";
import { howItStands, TRANSFERS } from "@/lib/money-in";
import { describeError, useSession } from "@/lib/session";
import { english, tr } from "@/lib/i18n";

export default function CashPage() {
  return (
    <AppShell>
      <Suspense fallback={<p className="muted">{tr("Loading…")}</p>}>
        <EndOfDay />
      </Suspense>
    </AppShell>
  );
}

const PARTS: Array<{ key: keyof CashWay; label: string; out?: boolean }> = [
  { key: "sales", label: english("Taken at the till") },
  { key: "debts", label: english("Debts paid back") },
  { key: "refunds", label: english("Given back"), out: true },
  { key: "suppliers", label: english("Paid to suppliers"), out: true },
  { key: "expenses", label: english("Expenses"), out: true },
];

/** What a day's answer says of the shop, whatever the day. */
type Shop = { today: string; branches: Array<{ id: string; name: string }> };

function EndOfDay() {
  const { can } = useSession();
  const { day, branchId, asked, turnTo } = useDayAndBranch();
  const [shop, setShop] = useState<Shop>({ today: "", branches: [] });

  if (!can("report:sales")) {
    return <Alert kind="warn">{tr("Only the owner or a manager sees the day's money.")}</Alert>;
  }

  return (
    <>
      <PageHead
        title={tr("End of day")}
        subtitle={tr("The day's money by each way of paying, and what should be in the drawer.")}
      />
      <DayAndBranch
        day={day || shop.today}
        today={shop.today}
        branchId={branchId}
        branches={shop.branches}
        onTurn={turnTo}
      />
      {/* Begun again for another day or branch, so that no figure of one ever
          stands under the date of another, however slow the answer. */}
      <Figures key={`${day}:${branchId}`} day={day} branchId={branchId} asked={asked} onShop={setShop} />
    </>
  );
}

function Figures({
  day,
  branchId,
  asked,
  onShop,
}: {
  day: string;
  branchId: string;
  asked: string;
  onShop: (change: (was: Shop) => Shop) => void;
}) {
  const [data, setData] = useState<CashDay | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let gone = false;
    api
      .cashDay(day || undefined, branchId || undefined)
      .then((answer) => {
        if (gone) return;
        setData(answer);
        onShop((was) => ({ today: answer.today, branches: answer.branches ?? was.branches }));
      })
      .catch((problem) => {
        if (!gone) setError(describeError(problem));
      });
    return () => {
      gone = true;
    };
  }, [day, branchId, onShop]);

  if (error) return <Alert>{error}</Alert>;
  if (!data) return <p className="muted">{tr("Loading…")}</p>;

  const currency = data.currency;
  // Only the ways that had money, but cash always: it is what is counted.
  const ways = data.methods.filter(
    (way) => way.method === "cash" || Number(way.money_in) !== 0 || Number(way.money_out) !== 0,
  );
  const shown = PARTS.filter((part) => ways.some((way) => Number(way[part.key]) !== 0));

  return (
    <>
      <div className="card">
        <div className="card-title">{tr("Money by each way of paying")}</div>
        <div className="table-wrap">
          <table className="cash-ways">
            <thead>
              <tr>
                <th>{tr("Way")}</th>
                {shown.map((part) => (
                  <th key={part.key} className="num">
                    {tr(part.label)}
                  </th>
                ))}
                <th className="num">{tr("Left")}</th>
              </tr>
            </thead>
            <tbody>
              {ways.map((way) => (
                <tr key={way.method}>
                  <td>{paymentMethodLabel(way.method)}</td>
                  {shown.map((part) => (
                    <td key={part.key} className="num">
                      {Number(way[part.key]) === 0
                        ? "—"
                        : `${part.out ? "− " : ""}${money(way[part.key], currency)}`}
                    </td>
                  ))}
                  <td className="num">
                    <strong>{money(way.net, currency)}</strong>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {shown.length === 0 && (
          <p className="muted" style={{ margin: "10px 0 0" }}>
            {tr("No money came in or went out on this day.")}
          </p>
        )}
      </div>

      <MoneyInCard
        day={data.day}
        branchId={branchId}
        href={asked ? `/cash/money-in?${asked}` : "/cash/money-in"}
        hasTransfers={ways.some(
          (way) => TRANSFERS.includes(way.method) && Number(way.money_in) > 0,
        )}
      />

      {data.branch_id ? (
        <Drawer data={data} onCounted={setData} />
      ) : (
        <p className="muted">{tr("Choose a branch to count its drawer.")}</p>
      )}

      <HowItWent day={data.day} />
    </>
  );
}

/** The day in one answer, once it is counted; and that Telegram can bring it. */
function HowItWent({ day }: { day: string }) {
  const { session } = useSession();
  const evening = session?.evening_message;
  return (
    <div className="card" style={{ marginTop: 16 }}>
      <div className="card-title">{tr("How did the day go?")}</div>
      <p className="muted" style={{ margin: 0 }}>
        {evening?.is_ready && !evening.is_on
          ? tr("All is good, or where to look. It can come on Telegram every evening.")
          : tr("All is good, or where to look.")}{" "}
        <Link href={`/evening?day=${day}`}>{tr("See the day's answer")} →</Link>
      </p>
    </div>
  );
}

/**
 * Whether the day's transfers really came in. Nothing at all for a shop that
 * does not check and has nothing to check, or while it cannot be asked: the
 * day's figures stand without it.
 */
function MoneyInCard({
  day,
  branchId,
  href,
  hasTransfers,
}: {
  day: string;
  branchId: string;
  href: string;
  hasTransfers: boolean;
}) {
  const [data, setData] = useState<MoneyDay | null>(null);

  useEffect(() => {
    let gone = false;
    api
      .moneyDay(day, branchId || undefined)
      .then((answer) => {
        if (!gone) setData(answer);
      })
      .catch(() => undefined);
    return () => {
      gone = true;
    };
  }, [day, branchId]);

  if (!data) return null;
  if (!data.is_on) {
    if (!data.may_decide || !hasTransfers) return null;
    return (
      <div className="card">
        <div className="card-title">{tr("Did this money really come in?")}</div>
        <p className="muted" style={{ margin: 0 }}>
          {tr("Let the bank's messages on your phone tell you.")}{" "}
          <Link href="/settings#payment-check">{tr("Payment check")} →</Link>
        </p>
      </div>
    );
  }

  const wrong = [
    data.no_sale.count > 0
      ? tr("{amount} came in without a sale", { amount: money(data.no_sale.total, data.currency) })
      : null,
    data.no_money.count > 0
      ? tr("{amount} of sales without money", { amount: money(data.no_money.total, data.currency) })
      : null,
  ].filter(Boolean);
  return (
    <div className="grid" style={{ margin: "14px 0 16px" }}>
      <Stat
        label={tr("Money that came in")}
        value={money(data.came_in.total, data.currency)}
        note={wrong.length > 0 ? wrong.join(" · ") : howItStands(data)}
        tone={wrong.length > 0 ? "warn" : "muted"}
        href={href}
      />
    </div>
  );
}

function Drawer({ data, onCounted }: { data: CashDay; onCounted: (day: CashDay) => void }) {
  const currency = data.currency;
  const count = data.count;
  const [float, setFloat] = useState(count?.opening_float ?? data.usual_float ?? "0");
  const [counted, setCounted] = useState("");
  const [note, setNote] = useState(count?.note ?? "");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const cashNet = Number(data.cash_in) - Number(data.cash_out);
  const expected = Number(float || 0) + cashNet;

  async function save(event: React.FormEvent) {
    event.preventDefault();
    if (counted.trim() === "") return;
    setBusy(true);
    setError(null);
    try {
      const answer = await api.countCash({
        day: data.day,
        branch_id: data.branch_id!,
        opening_float: String(Number(float || 0)),
        counted: String(Number(counted)),
        note: note.trim() || undefined,
      });
      setCounted("");
      onCounted(answer);
    } catch (problem) {
      setError(describeError(problem));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="card">
      <div className="card-title">
        {tr("The drawer at {branch}", { branch: data.branch_name ?? "" })}
      </div>
      <div className="grid">
        <Stat label={tr("Cash in")} value={money(data.cash_in, currency)} />
        <Stat label={tr("Cash out")} value={money(data.cash_out, currency)} />
        <Stat
          label={tr("Should be in the drawer")}
          value={money(expected, currency)}
          note={tr("What was in it this morning, plus cash in, less cash out.")}
        />
      </div>

      {count && <Counted count={count} currency={currency} />}

      <form onSubmit={save} className="cash-count">
        <div className="grid">
          <Field label={tr("In the drawer this morning")} hint={tr("the change it started with")}>
            <input
              value={float}
              onChange={(event) => setFloat(event.target.value)}
              inputMode="decimal"
              aria-label={tr("In the drawer this morning")}
            />
          </Field>
          <Field label={tr("Counted now")}>
            <input
              value={counted}
              onChange={(event) => setCounted(event.target.value)}
              inputMode="decimal"
              placeholder={money(expected, currency)}
              aria-label={tr("Counted now")}
            />
          </Field>
        </div>
        <Field label={tr("Note")} hint={tr("optional")}>
          <input
            value={note}
            onChange={(event) => setNote(event.target.value)}
            placeholder={tr("e.g. a 100 birr note was torn")}
          />
        </Field>
        {error && <Alert>{error}</Alert>}
        <button type="submit" disabled={busy || counted.trim() === ""}>
          {busy ? tr("Saving…") : count ? tr("Count again") : tr("Save the count")}
        </button>
      </form>
    </div>
  );
}

function Counted({ count, currency }: { count: NonNullable<CashDay["count"]>; currency: string }) {
  const difference = Number(count.difference);
  const said =
    difference === 0
      ? tr("Exactly right.")
      : difference > 0
        ? tr("{amount} more than expected.", { amount: money(difference, currency) })
        : tr("{amount} short.", { amount: money(-difference, currency) });
  return (
    <Alert kind={difference === 0 ? "ok" : difference > 0 ? "warn" : "error"}>
      <strong>
        {tr("Counted {counted} against {expected}.", {
          counted: money(count.counted, currency),
          expected: money(count.expected, currency),
        })}{" "}
        {said}
      </strong>
      <br />
      {tr("By {name}, {when}.", {
        name: count.counted_by_name ?? tr("someone"),
        when: shortDate(count.counted_at),
      })}
      {count.note ? ` ${count.note}` : ""}
    </Alert>
  );
}
