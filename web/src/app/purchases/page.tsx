"use client";

/**
 * Every purchase, newest first.
 *
 * A purchase is goods bought to sell. Saving one puts the stock on the shelf
 * at once and gives it a number — P-2026-000014 — which is how it is found
 * again here: by that number, by the supplier, or by the number on the
 * supplier's own invoice.
 */

import Link from "next/link";
import { Suspense, useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { Alert, Empty, EthiopianDay, FilterBar, PageHead, Pager, Picker } from "@/components/ui";
import { api, type Page, type Purchase } from "@/lib/api";
import { amount, currencySymbol, dateTime } from "@/lib/format";
import { describeError, useSession } from "@/lib/session";
import { tr } from "@/lib/i18n";

const PAGE = 50;

export default function PurchasesPage() {
  return (
    <AppShell>
      <Suspense fallback={<p className="muted">{tr("Loading…")}</p>}>
        <Purchases />
      </Suspense>
    </AppShell>
  );
}

function Purchases() {
  const { session, can, canWrite } = useSession();
  const [page, setPage] = useState<Page<Purchase> | null>(null);
  const [search, setSearch] = useState("");
  const [branchId, setBranchId] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [offset, setOffset] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);

  const branches = session?.branches ?? [];
  const currency = session?.currency ?? "ETB";
  // A purchase is a cost document: reading one back needs cost access too.
  const mayRead = can("purchase:view") && can("cost:view");
  const mayBuy = canWrite && can("purchase:create") && can("stock:receive");

  // Narrowing the list invalidates where you were in it.
  useEffect(() => {
    setOffset(0);
  }, [search, branchId, from, to]);

  useEffect(() => {
    if (!mayRead) {
      setLoading(false);
      return;
    }
    setLoading(true);
    const timer = setTimeout(() => {
      api
        .purchases({
          q: search.trim() || undefined,
          branch_id: branchId || undefined,
          date_from: from || undefined,
          date_to: to || undefined,
          limit: PAGE,
          offset,
        })
        .then((result) => {
          setPage(result);
          setError(null);
        })
        .catch((cause) => setError(describeError(cause, tr("Could not load the purchases"))))
        .finally(() => setLoading(false));
    }, 200);
    return () => clearTimeout(timer);
  }, [mayRead, search, branchId, from, to, offset]);

  const rows = page?.items ?? [];
  const narrowed = Boolean(search || branchId || from || to);
  const manyBranches = branches.length > 1;

  return (
    <>
      <PageHead
        title={tr("Purchases")}
        subtitle={
          mayRead
            ? loading && !page
              ? tr("Loading…")
              : tr("{count} recorded", { count: page?.total ?? 0 })
            : tr("Goods bought to sell. Saving one adds the stock.")
        }
        actions={
          mayBuy ? (
            <Link href="/purchases/new">
              <button type="button">{tr("New purchase")}</button>
            </Link>
          ) : null
        }
      />

      <Alert>{error}</Alert>

      {!mayRead ? (
        <div className="card">
          <Empty title={tr("You can record purchases, but not see their costs.")}>
            <p>{tr("Ask the owner if you need to see past purchases.")}</p>
          </Empty>
        </div>
      ) : (
        <div className="card">
          <FilterBar
            active={[branchId, from, to].filter(Boolean).length}
            primary={
              <label className="field filter wide">
                <span>
                  {tr("Search")} <em className="hint">{tr("number, supplier or their invoice")}</em>
                </span>
                <input
                  value={search}
                  onChange={(e) => setSearch(e.target.value)}
                  placeholder="P-2026-000014"
                />
              </label>
            }
          >
            {manyBranches && (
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
            <Empty title={narrowed ? tr("Nothing matches that") : tr("No purchases yet")}>
              <p>
                {narrowed
                  ? tr("Widen the dates, or clear the search.")
                  : tr("Record what you buy from suppliers. The stock goes up as you save.")}
              </p>
            </Empty>
          ) : (
            <div className="table-wrap">
              <table>
                <thead>
                  <tr>
                    <th data-fold="meta">{tr("Number")}</th>
                    <th data-fold="title">{tr("Supplier")}</th>
                    <th data-fold="meta">{tr("When")}</th>
                    {manyBranches && <th data-fold="note">{tr("Branch")}</th>}
                    <th className="num" data-fold="amount">
                      {tr("Total ({currency})", { currency: currencySymbol(currency) })}
                    </th>
                    <th className="num" data-fold="fact">{tr("Still owed")}</th>
                  </tr>
                </thead>
                <tbody>
                  {rows.map((purchase) => (
                    <tr key={purchase.id}>
                      <td className="nowrap">
                        <Link href={`/purchases/${purchase.id}`} className="row-link">
                          {purchase.number}
                        </Link>
                      </td>
                      <td>
                        {purchase.supplier_name ?? <span className="muted">{tr("No supplier")}</span>}
                        <div className="cart-sub muted">
                          {purchase.lines.length === 1
                            ? purchase.lines[0].description
                            : tr("{count} products", { count: purchase.lines.length })}
                        </div>
                      </td>
                      <td className="muted nowrap">{dateTime(purchase.received_at)}</td>
                      {manyBranches && <td className="muted">{purchase.branch_name ?? ""}</td>}
                      <td className="num">{amount(purchase.total_amount)}</td>
                      <td
                        className="num"
                        data-fold-as={Number(purchase.balance_due) > 0 ? undefined : "hide"}
                      >
                        {Number(purchase.balance_due) > 0 ? (
                          <strong>{amount(purchase.balance_due)}</strong>
                        ) : (
                          <span className="muted">—</span>
                        )}
                      </td>
                    </tr>
                  ))}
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
              noun={tr("purchases|count")}
            />
          )}
        </div>
      )}
    </>
  );
}
