"use client";

/**
 * End of the day: the money taken by each way of paying — at the till and on
 * debts paid back — and what went out, and for one branch what should be in
 * its drawer. Somebody counts what is really there; the count and the
 * difference are kept, and a recount replaces it.
 */

import { useCallback, useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { Alert, EthiopianDay, Field, PageHead, Stat } from "@/components/ui";
import { api, type CashDay, type CashWay } from "@/lib/api";
import { money, paymentMethodLabel, shortDate } from "@/lib/format";
import { describeError, useSession } from "@/lib/session";
import { english, tr } from "@/lib/i18n";

export default function CashPage() {
  return (
    <AppShell>
      <EndOfDay />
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

function EndOfDay() {
  const { can } = useSession();
  const [day, setDay] = useState("");
  const [branchId, setBranchId] = useState("");
  const [data, setData] = useState<CashDay | null>(null);
  const [branches, setBranches] = useState<Array<{ id: string; name: string }>>([]);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    try {
      const answer = await api.cashDay(day || undefined, branchId || undefined);
      setData(answer);
      setError(null);
      if (answer.branches) setBranches(answer.branches);
      if (!day) setDay(answer.day);
    } catch (problem) {
      setError(describeError(problem));
    }
  }, [day, branchId]);

  useEffect(() => {
    if (can("report:sales")) void load();
  }, [load, can]);

  if (!can("report:sales")) {
    return <Alert kind="warn">{tr("Only the owner or a manager sees the day's money.")}</Alert>;
  }

  const currency = data?.currency ?? "ETB";
  // Only the ways that had money, but cash always: it is what is counted.
  const ways = (data?.methods ?? []).filter(
    (way) => way.method === "cash" || Number(way.money_in) !== 0 || Number(way.money_out) !== 0,
  );
  const shown = PARTS.filter((part) => ways.some((way) => Number(way[part.key]) !== 0));

  return (
    <>
      <PageHead
        title={tr("End of day")}
        subtitle={tr("The day's money by each way of paying, and what should be in the drawer.")}
      />
      <div className="card">
        <div className="grid">
          <Field label={tr("Day")}>
            <input
              type="date"
              value={day}
              max={data?.today}
              onChange={(event) => setDay(event.target.value)}
              aria-label={tr("Day")}
            />
            <EthiopianDay value={day} />
          </Field>
          {branches.length > 1 && (
            <Field label={tr("Branch")}>
              <select value={branchId} onChange={(event) => setBranchId(event.target.value)}>
                <option value="">{tr("All branches")}</option>
                {branches.map((branch) => (
                  <option key={branch.id} value={branch.id}>
                    {branch.name}
                  </option>
                ))}
              </select>
            </Field>
          )}
        </div>
      </div>

      {error && <Alert>{error}</Alert>}

      {data && (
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

          {data.branch_id ? (
            <Drawer key={`${data.day}:${data.branch_id}`} data={data} onCounted={setData} />
          ) : (
            <p className="muted">{tr("Choose a branch to count its drawer.")}</p>
          )}
        </>
      )}
    </>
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
