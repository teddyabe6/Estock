"use client";

/**
 * Reports (PRD 15). Every figure states its period, currency and basis. A
 * ranking is a data view for the stated period, not a verdict on a branch or
 * a person.
 */

import { useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { Alert, Empty, PageHead, Stat, Tabs } from "@/components/ui";
import {
  api,
  type BranchReport,
  type CreditReport,
  type InventoryReport,
  type ProductReport,
  type ReportPeriod,
  type SalesReport,
} from "@/lib/api";
import { currencySymbol, datesIn, money, paymentMethodLabel, quantity, serverNote, shortDate, timezoneName } from "@/lib/format";
import { describeError, useSession } from "@/lib/session";
import { countOf, english, translated, tr } from "@/lib/i18n";

const PERIODS: Array<{ value: ReportPeriod; label: string }> = [
  { value: "today", label: english("Today") },
  { value: "7d", label: english("Last 7 days") },
  { value: "30d", label: english("Last 30 days") },
  { value: "month", label: english("This month") },
  { value: "year", label: english("This year") },
];

type Tab = "sales" | "products" | "branches" | "inventory" | "credit";

export default function ReportsPage() {
  return (
    <AppShell>
      <Reports />
    </AppShell>
  );
}

function Reports() {
  const { can } = useSession();
  const [tab, setTab] = useState<Tab>("sales");
  const [period, setPeriod] = useState<ReportPeriod>("30d");
  const tabs = [
    { value: "sales" as const, label: tr("Sales"), show: can("report:sales") },
    { value: "products" as const, label: tr("Products"), show: can("report:sales") },
    { value: "branches" as const, label: tr("Branches"), show: can("report:branch_compare") },
    { value: "inventory" as const, label: tr("Inventory"), show: can("report:inventory") },
    { value: "credit" as const, label: tr("Credit"), show: can("report:credit") },
  ].filter((t) => t.show);
  const periodic = tab === "sales" || tab === "products" || tab === "branches";

  return (
    <>
      <PageHead
        title={tr("Reports")}
        actions={
          periodic ? (
            <Tabs value={period} options={translated(PERIODS)} onChange={setPeriod} />
          ) : null
        }
      />
      <Tabs value={tab} options={tabs} onChange={setTab} />
      {tab === "sales" && <Sales period={period} />}
      {tab === "products" && <Products period={period} />}
      {tab === "branches" && <Branches period={period} />}
      {tab === "inventory" && <Inventory />}
      {tab === "credit" && <Credit />}
    </>
  );
}

function useReport<T>(loader: () => Promise<T>, deps: unknown[]) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    setData(null);
    loader()
      .then((result) => {
        setData(result);
        setError(null);
      })
      .catch((cause) => setError(describeError(cause, tr("Could not load the report"))));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps);
  return { data, error, setError };
}

function PeriodLine({ period, currency, extra }: { period: { start: string; end: string; timezone?: string }; currency: string; extra?: string }) {
  return (
    <p className="muted" style={{ fontSize: "0.85rem" }}>
      {tr("{start} to {end}", { start: shortDate(period.start), end: shortDate(period.end) })} ·{" "}
      {currencySymbol(currency)}
      {period.timezone ? ` · ${tr("days counted in {timezone} time", { timezone: timezoneName(period.timezone) })}` : ""}
      {extra ? ` · ${datesIn(serverNote(extra))}` : ""}
    </p>
  );
}

/** Profit is worked out after returns, so a report that has some says so. */
function cameBack(value: string | undefined, currency: string): string | undefined {
  return Number(value ?? 0) > 0
    ? tr("{amount} of it came back", { amount: money(value, currency) })
    : undefined;
}

function Sales({ period }: { period: ReportPeriod }) {
  const { session } = useSession();
  const { data: report, error, setError } = useReport<SalesReport>(() => api.salesReport(period), [period]);
  const currency = report?.summary.currency ?? session?.currency ?? "ETB";
  const maxDay = Math.max(1, ...(report?.by_day ?? []).map((row) => Number(row.total)));

  return (
    <>
      <Alert>{error}</Alert>
      {!report && !error && <Empty title={tr("Loading…")} />}
      {report && (
        <>
          <div className="grid">
            <Stat
              label={tr("Net sales")}
              value={money(report.summary.net_sales, currency)}
              note={cameBack(report.summary.returns_value, currency)}
            />
            <Stat label={tr("Orders")} value={report.summary.sale_count} />
            <Stat label={tr("Items sold")} value={quantity(report.summary.items_sold)} />
            <Stat label={tr("Discounts")} value={money(report.summary.discounts, currency)} />
            {report.summary.gross_profit !== undefined && (
              <Stat label={tr("Gross profit")} value={money(report.summary.gross_profit, currency)} note={serverNote(report.summary.profit_basis)} />
            )}
            {/* What running the shop cost over the same days, and what the
                sales left after it: the owner's "did we make money?". */}
            {report.summary.expenses !== undefined && (
              <Stat label={tr("Expenses")} value={money(report.summary.expenses, currency)} href="/expenses" />
            )}
            {report.summary.profit_after_expenses !== undefined && (
              <Stat
                label={tr("Profit after expenses")}
                value={money(report.summary.profit_after_expenses, currency)}
                tone={Number(report.summary.profit_after_expenses) < 0 ? "danger" : "muted"}
              />
            )}
          </div>
          <PeriodLine period={report.summary.period} currency={currency} />

          <div className="card">
            <div className="row" style={{ justifyContent: "space-between" }}>
              <div className="card-title">{tr("By day")}</div>
              <button type="button" className="link" onClick={() => api.exportSalesReport(period).catch((c) => setError(describeError(c)))}>
                {tr("Export CSV")}
              </button>
            </div>
            {report.by_day.length === 0 ? (
              <Empty title={tr("No sales in this period")} />
            ) : (
              <div className="table-wrap">
                <table>
                  <thead>
                    <tr>
                      <th data-fold="title">{tr("Date")}</th>
                      <th className="num" data-fold="fact">{tr("Orders")}</th>
                      <th className="num" data-fold="amount">{tr("Total")}</th>
                      <th className="bar-col" data-fold="body" />
                    </tr>
                  </thead>
                  <tbody>
                    {report.by_day.map((row) => (
                      <tr key={row.date}>
                        {/* The day as it is read everywhere else, in the
                            calendar the reader counts in: "2026-11-22" is
                            how a database writes a day. */}
                        <td className="nowrap">{shortDate(row.date)}</td>
                        <td className="num">{row.sale_count}</td>
                        <td className="num">{money(row.total, currency)}</td>
                        <td>
                          <div
                            aria-hidden
                            style={{
                              height: 8,
                              borderRadius: 4,
                              background: "var(--brand)",
                              opacity: 0.85,
                              width: `${(Number(row.total) / maxDay) * 100}%`,
                              minWidth: 2,
                            }}
                          />
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          <div className="card">
            <div className="card-title">{tr("By payment method")}</div>
            {report.by_payment_method.length === 0 ? (
              <Empty title={tr("No payments in this period")} />
            ) : (
              <div className="table-wrap">
                <table>
                  <thead>
                    <tr>
                      <th data-fold="title">{tr("Method")}</th>
                      <th className="num" data-fold="fact">{tr("Payments")}</th>
                      <th className="num" data-fold="amount">{tr("Total")}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {report.by_payment_method.map((row) => (
                      <tr key={row.method}>
                        <td>{paymentMethodLabel(row.method)}</td>
                        <td className="num">{row.count}</td>
                        <td className="num">{money(row.total, currency)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
          <p className="muted" style={{ fontSize: "0.85rem" }}>{serverNote(report.basis)}</p>
        </>
      )}
    </>
  );
}

function Products({ period }: { period: ReportPeriod }) {
  const { data: report, error } = useReport<ProductReport>(() => api.productReport(period), [period]);
  const currency = report?.currency ?? "ETB";
  return (
    <>
      <Alert>{error}</Alert>
      {!report && !error && <Empty title={tr("Loading…")} />}
      {report && (
        <>
          <PeriodLine period={report.period} currency={currency} extra={report.note} />
          <div className="card">
            <div className="card-title">{tr("Products")}</div>
            {report.products.length === 0 ? (
              <Empty title={tr("No sales in this period")} />
            ) : (
              <div className="table-wrap">
                <table>
                  <thead>
                    <tr>
                      <th data-fold="title">{tr("Product")}</th>
                      <th className="num" data-fold="fact">{tr("Sold|quantity")}</th>
                      <th className="num" data-fold="amount">{tr("Revenue")}</th>
                      {report.products[0]?.gross_profit !== undefined && (
                        <th className="num" data-fold="fact">{tr("Gross profit")}</th>
                      )}
                    </tr>
                  </thead>
                  <tbody>
                    {report.products.map((row) => (
                      <tr key={row.product_id}>
                        <td>{row.name}</td>
                        <td className="num">{quantity(row.quantity_sold)}</td>
                        <td className="num">{money(row.revenue, currency)}</td>
                        {row.gross_profit !== undefined && <td className="num">{money(row.gross_profit, currency)}</td>}
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
          <div className="card">
            <div className="card-title">{tr("Categories")}</div>
            {report.categories.length === 0 ? (
              <Empty title={tr("No sales in this period")} />
            ) : (
              <div className="table-wrap">
                <table>
                  <thead>
                    <tr>
                      <th data-fold="title">{tr("Category")}</th>
                      <th className="num" data-fold="fact">{tr("Sold|quantity")}</th>
                      <th className="num" data-fold="amount">{tr("Revenue")}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {report.categories.map((row) => (
                      <tr key={row.category}>
                        <td>{row.category}</td>
                        <td className="num">{quantity(row.quantity_sold)}</td>
                        <td className="num">{money(row.revenue, currency)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        </>
      )}
    </>
  );
}

function Branches({ period }: { period: ReportPeriod }) {
  const { data: report, error } = useReport<BranchReport>(() => api.branchReport(period), [period]);
  const currency = report?.currency ?? "ETB";
  return (
    <>
      <Alert>{error}</Alert>
      {!report && !error && <Empty title={tr("Loading…")} />}
      {report && (
        <div className="card">
          <div className="card-title">{tr("Branch comparison")}</div>
          <PeriodLine period={report.period} currency={currency} extra={report.note} />
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th data-fold="title">{tr("Branch")}</th>
                  <th className="num" data-fold="fact">{tr("Orders")}</th>
                  <th className="num" data-fold="amount">{tr("Sales")}</th>
                  {report.branches[0]?.gross_profit !== undefined && (
                    <th className="num" data-fold="fact">{tr("Gross profit")}</th>
                  )}
                </tr>
              </thead>
              <tbody>
                {report.branches.map((row) => (
                  <tr key={row.branch_id}>
                    <td>{row.branch_name}</td>
                    <td className="num">{row.sale_count}</td>
                    <td className="num">
                      {money(row.total_sales, currency)}
                      {cameBack(row.returns_value, currency) && (
                        <div className="muted">{cameBack(row.returns_value, currency)}</div>
                      )}
                    </td>
                    {row.gross_profit !== undefined && <td className="num">{money(row.gross_profit, currency)}</td>}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}
    </>
  );
}

function Inventory() {
  const { data: report, error, setError } = useReport<InventoryReport>(() => api.inventoryReport(), []);
  const currency = report?.currency ?? "ETB";
  return (
    <>
      <Alert>{error}</Alert>
      {!report && !error && <Empty title={tr("Loading…")} />}
      {report && (
        <>
          <div className="grid">
            <Stat label={tr("Products in stock")} value={report.product_count} />
            <Stat label={tr("Units on hand")} value={quantity(report.total_quantity)} />
            {report.value_at_cost !== null && (
              <Stat label={tr("Value at cost")} value={money(report.value_at_cost, currency)} note={serverNote(report.valuation_basis)} />
            )}
            <Stat label={tr("Potential sales value")} value={money(report.potential_sales_value, currency)} note={tr("at current selling prices")} />
            <Stat label={tr("Low stock")} value={report.low_stock_count} tone={report.low_stock_count > 0 ? "warn" : "muted"} />
          </div>
          <p className="muted" style={{ fontSize: "0.85rem" }}>
            {tr("As of {date}", { date: shortDate(report.as_of) })} · {currencySymbol(currency)} ·{" "}
            <button type="button" className="link" onClick={() => api.exportStock().catch((c) => setError(describeError(c)))}>
              {tr("Export stock on hand (CSV)")}
            </button>
          </p>
        </>
      )}
    </>
  );
}

function Credit() {
  const { can } = useSession();
  const [kind, setKind] = useState<"receivable" | "payable">("receivable");
  const { data: report, error } = useReport<CreditReport>(() => api.creditReport(kind), [kind]);
  const currency = report?.summary.currency ?? "ETB";
  const labels: Record<string, string> = {
    not_due: tr("Not yet due"),
    no_due_date: tr("No due date"),
    "1_30": tr("1–30 days overdue"),
    "31_60": tr("31–60 days overdue"),
    "61_90": tr("61–90 days overdue"),
    over_90: tr("Over 90 days overdue"),
  };
  return (
    <>
      {can("purchase:view") && (
        <Tabs
          value={kind}
          options={[
            { value: "receivable", label: tr("Receivables") },
            { value: "payable", label: tr("Payables") },
          ]}
          onChange={setKind}
        />
      )}
      <Alert>{error}</Alert>
      {!report && !error && <Empty title={tr("Loading…")} />}
      {report && (
        <>
          <div className="grid">
            <Stat label={tr("Outstanding")} value={money(report.summary.total_outstanding, currency)} note={countOf(report.summary.transaction_count, "1 balance", "{count} balances")} />
            <Stat label={tr("Due today")} value={money(report.summary.due_today, currency)} />
            <Stat label={tr("Due within 7 days")} value={money(report.summary.due_within_7_days, currency)} />
            <Stat label={tr("Overdue")} value={money(report.summary.overdue, currency)} tone={Number(report.summary.overdue) > 0 ? "danger" : "muted"} />
          </div>
          <div className="card">
            <div className="card-title">{tr("How late")}</div>
            <div className="table-wrap">
              <table>
                <thead>
                  <tr>
                    <th data-fold="title">{tr("Due")}</th>
                    <th className="num" data-fold="amount">{tr("Amount ({currency})", { currency: currencySymbol(currency) })}</th>
                  </tr>
                </thead>
                <tbody>
                  {report.aging.map((row) => (
                    <tr key={row.bucket}>
                      <td>{labels[row.bucket] ?? row.bucket}</td>
                      <td className="num">{money(row.amount, currency)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <p className="muted" style={{ fontSize: "0.85rem", marginBottom: 0 }}>
              {tr("As of {date}.", { date: shortDate(report.as_of) })} {serverNote(report.basis)}
            </p>
          </div>
        </>
      )}
    </>
  );
}
