"use client";

/**
 * Every sale, newest first (PRD 10).
 *
 * A shop that takes fifty sales a day has fifteen thousand a year here, so
 * the list is narrowed before it is read and read a page at a time.  A
 * voided sale is kept rather than deleted, so it stays findable — under the
 * status filter, where it is not in the way of the question somebody
 * usually opens this to ask.
 */

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { Fragment, Suspense, useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import {
  Alert,
  Badge,
  Empty,
  EthiopianDay,
  FilterBar,
  GroupRow,
  nextOrder,
  ordering,
  PageHead,
  Pager,
  Picker,
  SortableHead,
} from "@/components/ui";
import { api, type Page, type Sale, type SaleSort } from "@/lib/api";
import { amount, cancelling, currencySymbol, customerName, dateTime, shortDate } from "@/lib/format";
import { describeError, useSession } from "@/lib/session";
import { english, translated, tr } from "@/lib/i18n";

const PAGE = 50;

/**
 * An order as one choice rather than a column and a direction to assemble:
 * "biggest first" is a thing somebody wants.
 */
const ORDERS = [
  { value: "newest", label: english("Newest first"), sort: "when", direction: "desc" },
  { value: "oldest", label: english("Oldest first"), sort: "when", direction: "asc" },
  { value: "biggest", label: english("Biggest first"), sort: "total", direction: "desc" },
  { value: "smallest", label: english("Smallest first"), sort: "total", direction: "asc" },
  { value: "branch", label: english("By branch"), sort: "branch", direction: "asc" },
] as const satisfies ReadonlyArray<{
  value: string;
  label: string;
  sort: SaleSort;
  direction: "asc" | "desc";
}>;

const STATUSES = [
  { value: "completed", label: english("Completed") },
  { value: "voided", label: english("Voided") },
  { value: "all", label: english("Both") },
] as const;

export default function SalesPage() {
  return (
    <AppShell>
      <Suspense fallback={<p className="muted">{tr("Loading…")}</p>}>
        <Sales />
      </Suspense>
    </AppShell>
  );
}

function Sales() {
  const { session, can, canWrite } = useSession();
  const params = useSearchParams();
  // Opened from a figure on the dashboard, the list arrives already showing
  // the rows that figure was added up from.
  const [page, setPage] = useState<Page<Sale> | null>(null);
  const [search, setSearch] = useState(() => params.get("q") ?? "");
  const [branchId, setBranchId] = useState(() => params.get("branch_id") ?? "");
  const [status, setStatus] = useState<"completed" | "voided" | "all">(() => {
    const asked = params.get("status");
    return asked === "voided" || asked === "all" ? asked : "completed";
  });
  const [from, setFrom] = useState(() => params.get("date_from") ?? "");
  const [to, setTo] = useState(() => params.get("date_to") ?? "");
  // What was cancelled on one day, whenever it was sold: where the evening
  // message leads. It stands in the place of the status and the dates.
  const [cancelledOn, setCancelledOn] = useState(() => params.get("cancelled_on") ?? "");
  const [order, setOrder] = useState("newest");
  const [offset, setOffset] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);

  const chosen = ordering(ORDERS, order);
  const branches = session?.branches ?? [];
  const currency = session?.currency ?? "ETB";

  // Narrowing the list invalidates where you were in it.
  useEffect(() => {
    setOffset(0);
  }, [search, branchId, status, from, to, cancelledOn, order]);

  useEffect(() => {
    setLoading(true);
    const timer = setTimeout(() => {
      api
        .sales({
          q: search || undefined,
          branch_id: branchId || undefined,
          ...(cancelledOn
            ? { cancelled_on: cancelledOn }
            : { status, date_from: from || undefined, date_to: to || undefined }),
          sort: chosen.sort,
          direction: chosen.direction,
          limit: PAGE,
          offset,
        })
        .then((result) => {
          setPage(result);
          setError(null);
        })
        .catch((cause) => setError(describeError(cause, tr("Could not load sales"))))
        .finally(() => setLoading(false));
    }, 200);
    return () => clearTimeout(timer);
  }, [search, branchId, status, from, to, cancelledOn, chosen.sort, chosen.direction, offset]);

  const headSort = (by: SaleSort) => setOrder(nextOrder(ORDERS, chosen, by).value);

  const nameOf = (id: string) => branches.find((b) => b.id === id)?.name ?? tr("Another branch");
  const rows = page?.items ?? [];
  const narrowed = Boolean(
    search || branchId || cancelledOn || from || to || status !== "completed",
  );

  return (
    <>
      <PageHead
        title={tr("Sales")}
        subtitle={loading && !page ? tr("Loading…") : tr("{count} recorded", { count: page?.total ?? 0 })}
        actions={
          canWrite && can("sale:create") ? (
            <Link href="/sales/new">
              <button type="button">{tr("New sale")}</button>
            </Link>
          ) : null
        }
      />

      <Alert>{error}</Alert>

      <div className="card">
        <FilterBar
          active={
            (cancelledOn
              ? [branchId, cancelledOn, order === "newest" ? "" : order]
              : [branchId, status === "completed" ? "" : status, from, to,
                  order === "newest" ? "" : order]
            ).filter(Boolean).length
          }
          primary={
            <label className="field filter wide">
              <span>
                {tr("Search")} <em className="hint">{tr("number or customer")}</em>
              </span>
              <input
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                placeholder="S-2026-000012"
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
          {cancelledOn ? (
            <label className="field filter">
              <span>{tr("Cancelled on")}</span>
              <input
                type="date"
                value={cancelledOn}
                onChange={(e) => setCancelledOn(e.target.value)}
              />
              <EthiopianDay value={cancelledOn} />
            </label>
          ) : (
            <>
              <Picker
                label={tr("Status")}
                value={status}
                onChange={(value) => setStatus(value as typeof status)}
                options={translated(STATUSES)}
              />
              <label className="field filter">
                <span>{tr("From|date")}</span>
                <input
                  type="date"
                  value={from}
                  max={to || undefined}
                  onChange={(e) => setFrom(e.target.value)}
                />
                <EthiopianDay value={from} />
              </label>
              <label className="field filter">
                <span>{tr("To|date")}</span>
                <input
                  type="date"
                  value={to}
                  min={from || undefined}
                  onChange={(e) => setTo(e.target.value)}
                />
                <EthiopianDay value={to} />
              </label>
            </>
          )}
          <Picker label={tr("Order|sort")} value={order} onChange={setOrder} options={translated(ORDERS)} />
        </FilterBar>

        {cancelledOn && (
          <p className="filter-note">
            {tr("Cancelled · {day}", { day: shortDate(cancelledOn) })}{" "}
            <button type="button" className="link" onClick={() => setCancelledOn("")}>
              {tr("Show all sales")}
            </button>
          </p>
        )}

        {rows.length === 0 && !loading ? (
          <Empty
            title={
              cancelledOn && !search && !branchId
                ? tr("Nothing was cancelled on this day")
                : narrowed
                  ? tr("Nothing matches that")
                  : tr("No sales yet")
            }
          >
            <p>
              {cancelledOn && !search && !branchId
                ? null
                : narrowed
                ? tr("Widen the dates, or clear the search.")
                : tr("Your first sale will appear here.")}
            </p>
          </Empty>
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  {/* On a phone the row leads with whose sale it was, as the
                      phone app's list does: a number tells one sale from
                      another only to somebody who already knows it. */}
                  <th data-fold="meta">{tr("Number")}</th>
                  <th data-fold="title">{tr("Customer")}</th>
                  <SortableHead
                    label={tr("When")}
                    by="when"
                    sort={chosen.sort}
                    direction={chosen.direction}
                    onSort={headSort}
                    fold="meta"
                  />
                  <SortableHead
                    label={tr("Total ({currency})", { currency: currencySymbol(currency) })}
                    by="total"
                    className="num"
                    sort={chosen.sort}
                    direction={chosen.direction}
                    onSort={headSort}
                    fold="amount"
                  />
                  <th className="num" data-fold="hide">{tr("Paid|amount")}</th>
                  <th className="num" data-fold="fact">{tr("Balance")}</th>
                  <th data-fold="status">{tr("Status")}</th>
                </tr>
              </thead>
              <tbody>
                {rows.map((sale, index) => {
                  const heading =
                    chosen.sort === "branch" &&
                    (index === 0 || rows[index - 1].branch_id !== sale.branch_id)
                      ? nameOf(sale.branch_id)
                      : null;
                  return (
                    <Fragment key={sale.id}>
                      {heading && <GroupRow label={heading} span={7} />}
                      <tr>
                        <td className="nowrap">
                          <Link href={`/sales/${sale.id}`} className="row-link">
                            {sale.number}
                          </Link>
                        </td>
                        {/* You can search by customer; without the column
                            the results do not say which one you found. */}
                        <td>
                          {sale.customer_name ? (
                            customerName(sale.customer_name)
                          ) : (
                            <span className="muted">{tr("Walk-in")}</span>
                          )}
                          {sale.voided_at && <div className="cell-note">{cancelling(sale)}</div>}
                        </td>
                        <td className="muted nowrap">{dateTime(sale.sold_at)}</td>
                        <td className="num">{amount(sale.total_amount)}</td>
                        <td className="num">{amount(sale.amount_paid)}</td>
                        <td className="num" data-fold-as={Number(sale.balance_due) > 0 ? undefined : "hide"}>
                          {Number(sale.balance_due) > 0 ? (
                            <strong>{amount(sale.balance_due)}</strong>
                          ) : (
                            <span className="muted">—</span>
                          )}
                        </td>
                        {/* Nearly every sale is completed; on a phone the
                            badge is kept for the ones that are not. */}
                        <td
                          className="nowrap"
                          data-fold-as={sale.status === "completed" ? "hide" : undefined}
                        >
                          <Badge status={sale.status} />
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
            noun={tr("sales|count")}
          />
        )}
      </div>
    </>
  );
}
