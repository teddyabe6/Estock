"use client";

/**
 * A purchase: what was bought, from whom, what it cost and what was paid.
 *
 * Saving it puts the stock on the shelf at once, at its landed cost, and
 * gives it a number — P-2026-000014 — that stays on the stock movements and
 * on what is owed to the supplier.  Used on the Purchases page and on the
 * Stock page.
 */

import Link from "next/link";
import { useEffect, useRef, useState } from "react";

import { PricesOfPurchase } from "@/components/PriceWarning";
import { ProductPicker, useLocations } from "@/components/StockPickers";
import { Alert, Field, Stat } from "@/components/ui";
import { api, type Pack, type Purchase, type Supplier, type TooCheap } from "@/lib/api";
import { money, price, quantity, unitLabel } from "@/lib/format";
import { nameOf } from "@/lib/goods";
import { describeError, useSession } from "@/lib/session";
import { tr } from "@/lib/i18n";
import { lineTotal, packLabel, roundQuantity } from "@/lib/units";

type ReceiveLine = {
  variantId: string;
  name: string;
  quantity: string;
  /** The cost of one of what the line counts: a carton's, or a piece's. */
  unitCost: string;
  /** The product's own unit, which stock is counted in. */
  unit: string;
  /** The packs it comes in, to count the delivery in. */
  packs: Pack[];
  /** Counted in this pack — cartons — or null for the product's own unit. */
  packId: string | null;
  /** What one piece cost last time, for a pack that has no cost of its own yet. */
  pieceCost: string | null;
  /** What one piece sells for. */
  piecePrice: string | null;
};

/** What one of [packId] — or one piece, with none — cost last time. */
function costOf(line: ReceiveLine, packId: string | null): string {
  if (!packId) return line.pieceCost ?? "";
  const pack = line.packs.find((p) => p.id === packId);
  if (pack?.purchase_price) return String(Number(pack.purchase_price));
  return line.pieceCost && pack ? lineTotal(Number(pack.units), Number(line.pieceCost)).toFixed(2) : "";
}

/**
 * Said while the cost is typed: at this cost there is nothing to earn at the
 * price it has. Either the cost is a slip, or the price has to go up, and
 * that is what comes next.
 */
function noGain(line: ReceiveLine, currency: string): string | null {
  const pack = line.packs.find((one) => one.id === line.packId);
  const [sells, costs] = [Number(pack ? pack.price : line.piecePrice), Number(line.unitCost)];
  if (!(sells > 0) || !(costs >= sells)) return null;
  const said = { price: price(sells, currency) };
  return costs === sells
    ? tr("You sell it for {price}, so you make nothing on it.", said)
    : tr("You sell it for {price}. That is less than this cost.", said);
}

export function PurchaseForm({
  onDone,
  doneLabel,
}: {
  /** Where to go next once it is saved, if anywhere: the stock history, say. */
  onDone?: () => void;
  doneLabel?: string;
}) {
  const { session, can } = useSession();
  const currency = session?.currency ?? "ETB";
  const locations = useLocations();
  const [suppliers, setSuppliers] = useState<Supplier[]>([]);
  const [supplierId, setSupplierId] = useState("");
  const [newSupplier, setNewSupplier] = useState("");
  const [locationId, setLocationId] = useState("");
  const [lines, setLines] = useState<ReceiveLine[]>([]);
  const [transport, setTransport] = useState("");
  const [other, setOther] = useState("");
  const [allocation, setAllocation] = useState("by_value");
  const [amountPaid, setAmountPaid] = useState("");
  const [method, setMethod] = useState("cash");
  const [invoiceRef, setInvoiceRef] = useState("");
  const [duePreset, setDuePreset] = useState("");
  const [reprice, setReprice] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState<string | null>(null);
  const [saved, setSaved] = useState<Purchase | null>(null);
  /** What of it sells too cheaply now, until that is looked at or put off. */
  const [tooLow, setTooLow] = useState<TooCheap[]>([]);
  const top = useRef<HTMLDivElement>(null);
  const [busy, setBusy] = useState(false);
  const [idempotencyKey, setIdempotencyKey] = useState(() => crypto.randomUUID());

  useEffect(() => {
    api.suppliers({ limit: 200 }).then((page) => setSuppliers(page.items)).catch(() => setSuppliers([]));
  }, []);

  useEffect(() => {
    if (!locationId && locations.length > 0) setLocationId(locations[0].id);
  }, [locations, locationId]);

  // Saved from the bottom of a long form: what came of it stands at the top.
  useEffect(() => {
    if (tooLow.length > 0) top.current?.scrollIntoView();
  }, [tooLow]);

  const goodsTotal = lines.reduce((sum, l) => sum + lineTotal(Number(l.quantity || 0), Number(l.unitCost || 0)), 0);
  const total = goodsTotal + Number(transport || 0) + Number(other || 0);
  const balance = Math.max(0, total - Number(amountPaid || 0));

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (lines.length === 0) return;
    setBusy(true);
    setError(null);
    try {
      let supplier = supplierId;
      if (supplier === "__new__" && newSupplier.trim()) {
        const created = await api.createSupplier({ name: newSupplier.trim() });
        supplier = created.id;
      }
      const location = locations.find((l) => l.id === locationId);
      const result = await api.receivePurchase({
        lines: lines.map((l) => ({
          variant_id: l.variantId,
          quantity: l.quantity,
          unit_cost: l.unitCost,
          ...(l.packId ? { pack_id: l.packId } : {}),
        })),
        supplier_id: supplier && supplier !== "__new__" ? supplier : undefined,
        branch_id: location?.branch_id,
        location_id: locationId || undefined,
        transport_cost: transport || "0",
        other_costs: other || "0",
        cost_allocation_method: allocation,
        amount_paid: amountPaid || "0",
        payment_method: method,
        supplier_invoice_ref: invoiceRef || undefined,
        due_date_preset: balance > 0 && duePreset ? duePreset : undefined,
        reprice_from_cost: reprice,
        idempotency_key: idempotencyKey,
      });
      setSaved(result.purchase);
      setTooLow(result.too_low);
      setDone(
        result.credit_transaction_id
          ? tr("Purchase {number} saved: {amount}. {owed} is owed to the supplier. The stock is added.", {
              number: result.purchase.number,
              amount: money(result.purchase.total_amount, currency),
              owed: money(result.purchase.balance_due, currency),
            })
          : tr("Purchase {number} saved: {amount}. The stock is added.", {
              number: result.purchase.number,
              amount: money(result.purchase.total_amount, currency),
            }),
      );
      setLines([]);
      setTransport("");
      setOther("");
      setAmountPaid("");
      setInvoiceRef("");
      setIdempotencyKey(crypto.randomUUID());
    } catch (cause) {
      setError(describeError(cause, tr("Could not save the purchase")));
    } finally {
      setBusy(false);
    }
  }

  const saidDone = done && (
    <Alert kind="ok">
      {done}{" "}
      {saved && can("purchase:view") && can("cost:view") && (
        <Link href={`/purchases/${saved.id}`} className="link">
          {tr("Open {number} →", { number: saved.number })}
        </Link>
      )}{" "}
      {onDone && (
        <button type="button" className="link" onClick={onDone}>
          {doneLabel ?? tr("See the movements →")}
        </button>
      )}
    </Alert>
  );

  // Before the next purchase: a price that no longer pays for what was bought.
  if (tooLow.length > 0) {
    return (
      <div ref={top} className="after-purchase">
        {saidDone}
        <PricesOfPurchase bought={tooLow} onDone={() => setTooLow([])} />
      </div>
    );
  }

  return (
    <form onSubmit={submit}>
      <Alert>{error}</Alert>
      {saidDone}
      <div className="card">
        <div className="card-title">{tr("What you bought")}</div>
        <ProductPicker
          onPick={(product) => {
            const variant = product.variants[0];
            if (!variant) return;
            const packs = variant.packs ?? [];
            const line: ReceiveLine = {
              variantId: variant.id,
              name: nameOf(product),
              quantity: "1",
              unitCost: "",
              unit: product.unit_of_measure,
              packs,
              // A delivery of something that comes in packs usually comes in
              // the biggest of them: cartons, not loose bars.
              packId: packs.length > 0 ? packs[packs.length - 1].id : null,
              pieceCost: variant.purchase_price ? String(Number(variant.purchase_price)) : null,
              piecePrice: variant.selling_price,
            };
            line.unitCost = costOf(line, line.packId);
            setLines((all) => (all.some((l) => l.variantId === variant.id) ? all : [...all, line]));
            setDone(null);
            setSaved(null);
          }}
        />
        {lines.length > 0 && (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>{tr("Product")}</th>
                  <th className="num">{tr("Quantity")}</th>
                  <th className="num">{tr("Unit cost")}</th>
                  <th className="num">{tr("Line")}</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {lines.map((line) => (
                  <tr key={line.variantId}>
                    <td>
                      {line.name}
                      <p className="price-is-loss price-small" role="status">
                        {noGain(line, currency)}
                      </p>
                      {/* What the delivery note counts it in: loose, or by the pack. */}
                      {line.packs.length > 0 && (
                        <div>
                          <select
                            aria-label={tr("Counted in")}
                            value={line.packId ?? ""}
                            onChange={(e) => {
                              const packId = e.target.value || null;
                              setLines((all) =>
                                all.map((l) => {
                                  if (l.variantId !== line.variantId) return l;
                                  // The cost follows, unless somebody typed one of their own.
                                  const typedOwn = l.unitCost !== costOf(l, l.packId);
                                  return { ...l, packId, unitCost: typedOwn ? l.unitCost : costOf(l, packId) };
                                }),
                              );
                            }}
                          >
                            <option value="">{unitLabel(line.unit)}</option>
                            {line.packs.map((pack) => (
                              <option key={pack.id} value={pack.id}>
                                {packLabel(pack, line.unit)}
                              </option>
                            ))}
                          </select>
                        </div>
                      )}
                    </td>
                    <td className="num" style={{ width: 110 }}>
                      <input
                        inputMode="decimal"
                        value={line.quantity}
                        onChange={(e) => setLines((all) => all.map((l) => (l.variantId === line.variantId ? { ...l, quantity: e.target.value } : l)))}
                        style={{ textAlign: "right" }}
                      />
                    </td>
                    <td className="num" style={{ width: 130 }}>
                      <input
                        inputMode="decimal"
                        value={line.unitCost}
                        onChange={(e) => setLines((all) => all.map((l) => (l.variantId === line.variantId ? { ...l, unitCost: e.target.value } : l)))}
                        style={{ textAlign: "right" }}
                        required
                      />
                    </td>
                    <td className="num">
                      {money(lineTotal(Number(line.quantity || 0), Number(line.unitCost || 0)), currency)}
                      {/* Cartons on the note, pieces on the shelf. */}
                      {line.packId && (
                        <div className="cart-sub muted">
                          {tr("{quantity} on the shelf", {
                            quantity: `${quantity(
                              roundQuantity(
                                Number(line.quantity || 0) *
                                  Number(line.packs.find((p) => p.id === line.packId)?.units ?? 1),
                              ),
                            )} ${unitLabel(line.unit)}`,
                          })}
                        </div>
                      )}
                    </td>
                    <td className="num">
                      <button type="button" className="link" onClick={() => setLines((all) => all.filter((l) => l.variantId !== line.variantId))}>
                        {tr("Remove")}
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>

      {lines.length > 0 && (
        <div className="card">
          <div className="card-title">{tr("Supplier, costs and payment")}</div>
          <div className="grid">
            <Field label={tr("Supplier")} hint={tr("optional")}>
              <select value={supplierId} onChange={(e) => setSupplierId(e.target.value)}>
                <option value="">{tr("Not recorded")}</option>
                {suppliers.map((s) => (
                  <option key={s.id} value={s.id}>
                    {s.name}
                  </option>
                ))}
                {can("supplier:manage") && <option value="__new__">{tr("+ New supplier…")}</option>}
              </select>
            </Field>
            {supplierId === "__new__" && (
              <Field label={tr("New supplier name")}>
                <input value={newSupplier} onChange={(e) => setNewSupplier(e.target.value)} required />
              </Field>
            )}
            {locations.length > 1 && (
              <Field label={tr("Received into")}>
                <select value={locationId} onChange={(e) => setLocationId(e.target.value)}>
                  {locations.map((l) => (
                    <option key={l.id} value={l.id}>
                      {l.name}
                    </option>
                  ))}
                </select>
              </Field>
            )}
            <Field label={tr("Supplier invoice")} hint={tr("optional")}>
              <input value={invoiceRef} onChange={(e) => setInvoiceRef(e.target.value)} />
            </Field>
            <Field label={tr("Transport cost")} hint={tr("shared across the lines")}>
              <input value={transport} onChange={(e) => setTransport(e.target.value)} inputMode="decimal" />
            </Field>
            <Field label={tr("Other costs")} hint={tr("loading, duty, …")}>
              <input value={other} onChange={(e) => setOther(e.target.value)} inputMode="decimal" />
            </Field>
            {(Number(transport) > 0 || Number(other) > 0) && lines.length > 1 && (
              <Field label={tr("Share costs")} hint={tr("how transport and other costs are split")}>
                <select value={allocation} onChange={(e) => setAllocation(e.target.value)}>
                  <option value="by_value">{tr("In proportion to line value")}</option>
                  <option value="by_quantity">{tr("In proportion to quantity")}</option>
                </select>
              </Field>
            )}
            <Field label={tr("Amount paid now")} hint={tr("leave it short to record supplier credit")}>
              <input value={amountPaid} onChange={(e) => setAmountPaid(e.target.value)} inputMode="decimal" />
            </Field>
            {Number(amountPaid) > 0 && (
              <Field label={tr("Paid by")}>
                <select value={method} onChange={(e) => setMethod(e.target.value)}>
                  <option value="cash">{tr("Cash")}</option>
                  <option value="bank_transfer">{tr("Bank transfer")}</option>
                  <option value="telebirr">{tr("Telebirr")}</option>
                  <option value="cbe_birr">{tr("CBE Birr")}</option>
                  <option value="cheque">{tr("Cheque")}</option>
                </select>
              </Field>
            )}
            {balance > 0 && (
              <Field label={tr("Payment due")} hint={tr("optional")}>
                <select value={duePreset} onChange={(e) => setDuePreset(e.target.value)}>
                  <option value="">{tr("No due date")}</option>
                  <option value="7_days">{tr("In 7 days")}</option>
                  <option value="15_days">{tr("In 15 days")}</option>
                  <option value="30_days">{tr("In 30 days")}</option>
                </select>
              </Field>
            )}
          </div>
          {can("pricing:manage") && (
            <label className="toggle">
              <input type="checkbox" checked={reprice} onChange={(e) => setReprice(e.target.checked)} />
              <span>
                {tr("Update selling prices from the new landed cost using the pricing rule")}
                <em className="hint"> — {tr("you will see the result on each product")}</em>
              </span>
            </label>
          )}
          <div className="grid" style={{ marginTop: 6 }}>
            <Stat label={tr("Goods")} value={money(goodsTotal, currency)} />
            <Stat label={tr("Total landed")} value={money(total, currency)} />
            <Stat
              label={tr("Owed to supplier")}
              value={money(balance, currency)}
              tone={balance > 0 ? "warn" : "muted"}
            />
          </div>
          <button type="submit" disabled={busy} style={{ marginTop: 10 }}>
            {busy ? tr("Saving…") : tr("Save purchase")}
          </button>
        </div>
      )}
    </form>
  );
}
