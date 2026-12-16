"use client";

/**
 * One purchase: what was bought, from whom, at what cost, and what is still
 * owed for it. Its number is the reference on the stock it added and on the
 * supplier's balance.
 */

import Link from "next/link";
import { use, useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { Alert, PageHead, Stat } from "@/components/ui";
import { api, type Purchase } from "@/lib/api";
import { amount, dateTime, money, quantity } from "@/lib/format";
import { describeError } from "@/lib/session";
import { tr } from "@/lib/i18n";

export default function PurchasePage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = use(params);
  return (
    <AppShell>
      <PurchaseDetail id={id} />
    </AppShell>
  );
}

function PurchaseDetail({ id }: { id: string }) {
  const [purchase, setPurchase] = useState<Purchase | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    api
      .purchase(id)
      .then((result) => {
        setPurchase(result);
        setError(null);
      })
      .catch((cause) => setError(describeError(cause, tr("Could not load this purchase"))));
  }, [id]);

  if (!purchase) {
    return (
      <>
        <PageHead title={tr("Purchase")} subtitle={error ? "" : tr("Loading…")} />
        <Alert>{error}</Alert>
      </>
    );
  }

  const currency = purchase.currency;
  const shared = Number(purchase.transport_cost) + Number(purchase.other_costs);

  return (
    <>
      <div className="no-print">
        <PageHead
          title={tr("Purchase {number}", { number: purchase.number })}
          subtitle={dateTime(purchase.received_at)}
          actions={
            <>
              <Link href="/purchases">
                <button type="button" className="secondary">
                  {tr("All purchases")}
                </button>
              </Link>
              <button type="button" className="secondary" onClick={() => window.print()}>
                {tr("Print")}
              </button>
            </>
          }
        />
      </div>

      <div className="grid">
        <Stat label={tr("Total")} value={money(purchase.total_amount, currency)} />
        <Stat label={tr("Paid|amount")} value={money(purchase.amount_paid, currency)} />
        <Stat
          label={tr("Still owed")}
          value={money(purchase.balance_due, currency)}
          tone={Number(purchase.balance_due) > 0 ? "warn" : "muted"}
        />
      </div>

      <div className="card">
        <dl className="facts">
          <div>
            <dt>{tr("Supplier")}</dt>
            <dd>{purchase.supplier_name ?? tr("No supplier")}</dd>
          </div>
          {purchase.supplier_invoice_ref && (
            <div>
              <dt>{tr("Supplier invoice")}</dt>
              <dd>{purchase.supplier_invoice_ref}</dd>
            </div>
          )}
          <div>
            <dt>{tr("Branch")}</dt>
            <dd>{purchase.branch_name ?? ""}</dd>
          </div>
          {purchase.received_by_name && (
            <div>
              <dt>{tr("Recorded by")}</dt>
              <dd>{purchase.received_by_name}</dd>
            </div>
          )}
          {purchase.note && (
            <div>
              <dt>{tr("Note")}</dt>
              <dd>{purchase.note}</dd>
            </div>
          )}
        </dl>
      </div>

      <div className="card">
        <div className="card-title">{tr("What you bought")}</div>
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th data-fold="title">{tr("Product")}</th>
                <th className="num" data-fold="fact">{tr("Quantity")}</th>
                <th className="num" data-fold="fact">{tr("Unit cost")}</th>
                <th className="num" data-fold="amount">{tr("Line")}</th>
              </tr>
            </thead>
            <tbody>
              {purchase.lines.map((line) => (
                <tr key={line.id}>
                  <td>{line.description}</td>
                  <td className="num nowrap">
                    {quantity(line.quantity)}
                    {line.pack_name ? ` ${line.pack_name}` : ""}
                    {line.pack_name && line.base_quantity && (
                      <div className="cart-sub muted">
                        {tr("{quantity} on the shelf", { quantity: quantity(line.base_quantity) })}
                      </div>
                    )}
                  </td>
                  <td className="num">{amount(line.unit_cost)}</td>
                  <td className="num">
                    {amount(line.line_total)}
                    {Number(line.allocated_cost) > 0 && (
                      <div className="cart-sub muted">
                        {tr("{amount} of it transport and other costs", {
                          amount: amount(line.allocated_cost),
                        })}
                      </div>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {/* The total says it all when nothing was added to the goods. */}
        {shared > 0 && (
          <div className="grid" style={{ marginTop: 10 }}>
            <Stat label={tr("Goods")} value={money(purchase.goods_total, currency)} />
            <Stat label={tr("Transport cost")} value={money(purchase.transport_cost, currency)} />
            <Stat label={tr("Other costs")} value={money(purchase.other_costs, currency)} />
          </div>
        )}
      </div>
    </>
  );
}
