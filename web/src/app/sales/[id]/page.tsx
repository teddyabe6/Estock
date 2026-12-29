"use client";

/**
 * One sale: a printable receipt, its payments, what has come back off it, and
 * the two ways to undo it (PRD 10).
 *
 * Taking goods back keeps the sale and gives part of it back; voiding
 * reverses all of it. Neither deletes anything — both post compensating
 * movements and leave the record standing.
 */

import Link from "next/link";
import { use, useCallback, useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { Alert, Badge, Field, PageHead, Stat } from "@/components/ui";
import { api, type Receipt, type ReturnableLine, type Sale } from "@/lib/api";
import { amount, cancelling, customerName, dateTime, money, paymentMethodLabel, quantity, unitLabel } from "@/lib/format";
import { isMeasured, packLabel, saidQuantity } from "@/lib/units";
import { describeError, useSession } from "@/lib/session";
import { countOf, tr } from "@/lib/i18n";

export default function SalePage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = use(params);
  return (
    <AppShell>
      <SaleDetail id={id} />
    </AppShell>
  );
}

function SaleDetail({ id }: { id: string }) {
  const { can, canWrite } = useSession();
  const [sale, setSale] = useState<Sale | null>(null);
  const [receipt, setReceipt] = useState<Receipt | null>(null);
  const [error, setError] = useState<string | null>(null);
  /** Which of the two undo forms is open, if either. */
  const [panel, setPanel] = useState<"return" | "void" | null>(null);

  const load = useCallback(async () => {
    try {
      const [saleResult, receiptResult] = await Promise.all([api.sale(id), api.receipt(id)]);
      setSale(saleResult);
      setReceipt(receiptResult);
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not load this sale")));
    }
  }, [id]);

  useEffect(() => {
    void load();
  }, [load]);

  if (!sale || !receipt) {
    return (
      <>
        <PageHead title={tr("Sale")} subtitle={tr("Loading…")} />
        <Alert>{error}</Alert>
      </>
    );
  }

  const currency = receipt.sale.currency;
  // Gross profit comes back net of returns, so the cost standing beside it
  // has to be too: otherwise a sale that came back in full reads as cost
  // with no revenue behind it.
  const returnedCost = (sale.returns ?? []).reduce(
    (total, each) => total + Number(each.cost_total ?? 0),
    0,
  );
  const costKept = Number(sale.cost_total ?? 0) - returnedCost;

  return (
    <>
      <div className="no-print">
        <PageHead
          title={tr("Sale {number}", { number: sale.number })}
          subtitle={
            <>
              {dateTime(sale.sold_at)} · <Badge status={sale.status} />
            </>
          }
          actions={
            <>
              <Link href="/sales">
                <button type="button" className="secondary">
                  {tr("All sales")}
                </button>
              </Link>
              <button type="button" className="secondary" onClick={() => window.print()}>
                {tr("Print receipt")}
              </button>
              {sale.status === "completed" && canWrite && can("sale:refund") && (
                <button
                  type="button"
                  className="secondary"
                  onClick={() => setPanel(panel === "return" ? null : "return")}
                >
                  {tr("Take goods back")}
                </button>
              )}
              {sale.status === "completed" && canWrite && can("sale:void") && (
                <button
                  type="button"
                  className="secondary"
                  onClick={() => setPanel(panel === "void" ? null : "void")}
                >
                  {tr("Void sale")}
                </button>
              )}
            </>
          }
        />
        <Alert>{error}</Alert>
        {sale.status === "voided" && (
          <Alert kind="warn">
            {tr("This sale was voided. Its stock went back and the record is kept for the audit trail.")}
            {sale.voided_at && (
              <>
                <br />
                {cancelling(sale)}
              </>
            )}
          </Alert>
        )}
        {panel === "return" && (
          <TakeGoodsBack
            saleId={id}
            onDone={() => {
              setPanel(null);
              void load();
            }}
            onCancel={() => setPanel(null)}
          />
        )}
        {panel === "void" && (
          <VoidSale
            saleId={id}
            onDone={() => {
              setPanel(null);
              void load();
            }}
            onCancel={() => setPanel(null)}
          />
        )}
        {sale.returns.length > 0 && <CameBack sale={sale} />}
      </div>

      {/* A receipt is a receipt: it keeps its columns at any width. */}
      <div className="card receipt" data-keep-grid>
        <div className="centre">
          {receipt.business.logo_url && (
            // eslint-disable-next-line @next/next/no-img-element -- served by the API
            <img className="receipt-logo" src={receipt.business.logo_url} alt="" />
          )}
          <strong>{receipt.business.name}</strong>
          <div className="muted" style={{ fontSize: "0.85rem" }}>
            {[receipt.branch.name, receipt.business.address, receipt.business.phone]
              .filter(Boolean)
              .join(" · ")}
          </div>
          {receipt.business.tin && (
            <div className="muted" style={{ fontSize: "0.85rem" }}>
              {tr("TIN {tin}", { tin: receipt.business.tin })}
            </div>
          )}
        </div>
        <hr />
        <div className="row" style={{ justifyContent: "space-between" }}>
          <span>{receipt.sale.number}</span>
          <span>{dateTime(receipt.sale.sold_at)}</span>
        </div>
        {receipt.customer && (
          <div className="muted" style={{ fontSize: "0.85rem" }}>
            {tr("Customer: {name}", { name: customerName(receipt.customer.name) })}
            {receipt.customer.phone ? ` · ${receipt.customer.phone}` : ""}
          </div>
        )}
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>{tr("Item")}</th>
                <th className="num">{tr("Qty")}</th>
                <th className="num">{tr("Price")}</th>
                <th className="num">{tr("Total")}</th>
              </tr>
            </thead>
            <tbody>
              {receipt.lines.map((line, index) => (
                <tr key={`${line.description}-${index}`}>
                  <td>
                    {line.description}
                    {/* The pack under the name, so the narrow receipt keeps its columns. */}
                    {line.pack_name && (
                      <div className="muted" style={{ fontSize: "0.8rem" }}>
                        {packLabel({ name: line.pack_name, units: line.units_per_pack ?? "1" }, line.unit)}
                      </div>
                    )}
                    {Number(line.discount_amount) > 0 && (
                      <div className="muted" style={{ fontSize: "0.8rem" }}>
                        {tr("discount −{amount}", { amount: amount(line.discount_amount) })}
                      </div>
                    )}
                  </td>
                  <td className="num">{saidQuantity(line.quantity, { unit: line.unit })}</td>
                  <td className="num">{amount(line.unit_price)}</td>
                  <td className="num">{amount(line.line_total)}</td>
                </tr>
              ))}
            </tbody>
            <tfoot>
              {Number(receipt.sale.discount_total) > 0 && (
                <tr>
                  <td colSpan={3} className="num muted">{tr("Discount")}</td>
                  <td className="num">−{amount(receipt.sale.discount_total)}</td>
                </tr>
              )}
              {Number(receipt.sale.tax_total) > 0 && (
                <tr>
                  <td colSpan={3} className="num muted">{tr("Tax")}</td>
                  <td className="num">{amount(receipt.sale.tax_total)}</td>
                </tr>
              )}
              <tr>
                <td colSpan={3} className="num"><strong>{tr("Total")}</strong></td>
                <td className="num"><strong>{money(receipt.sale.total_amount, currency)}</strong></td>
              </tr>
              {/* A refund is a payment on this sale too; listing it as money
                  taken would read as if the customer paid twice. */}
              {receipt.payments.map((payment, index) => (
                <tr key={`${payment.method}-${index}`}>
                  <td colSpan={3} className="num muted">
                    {payment.direction === "out" ? tr("Refunded by") : tr("Paid by")}{" "}
                    {paymentMethodLabel(payment.method)}
                  </td>
                  <td className="num">
                    {payment.direction === "out" ? "−" : ""}
                    {amount(payment.amount)}
                  </td>
                </tr>
              ))}
              {Number(receipt.sale.balance_due) > 0 && (
                <tr>
                  <td colSpan={3} className="num"><strong>{tr("Balance on credit")}</strong></td>
                  <td className="num"><strong>{amount(receipt.sale.balance_due)}</strong></td>
                </tr>
              )}
            </tfoot>
          </table>
        </div>
        <p className="centre muted" style={{ fontSize: "0.82rem", marginBottom: 0 }}>
          {tr("Thank you for your business.")}
        </p>
        {/* Until an accountant says what an Ethiopian receipt must carry, a
            paper from Suqe must not pass for a tax receipt. The operator can
            turn this off in the console. */}
        {receipt.tax_notice !== false && (
          <p className="centre receipt-tax-note">{tr("This is not a tax receipt.")}</p>
        )}
      </div>

      {/* Below the receipt and not on it: it is the shop's to know. */}
      {sale.payments
        .filter((payment) => payment.money_seen_at && !payment.is_reversed)
        .map((payment) => (
          <p key={payment.id} className="money-seen no-print">
            {tr("The money came in: {amount} by {method}", {
              amount: money(payment.amount, currency),
              method: paymentMethodLabel(payment.method),
            })}
          </p>
        ))}

      {sale.gross_profit !== undefined && sale.gross_profit !== null && (
        <div className="card no-print">
          <div className="card-title">{tr("For the books")}</div>
          <div className="grid">
            <Stat
              label={tr("Cost of goods")}
              value={money(costKept, currency)}
              note={
                returnedCost > 0
                  ? tr("{amount} of it came back", { amount: money(returnedCost, currency) })
                  : undefined
              }
            />
            <Stat
              label={tr("Gross profit")}
              value={money(sale.gross_profit, currency)}
              note={tr("Sale-time cost snapshots, excluding tax")}
            />
          </div>
        </div>
      )}
    </>
  );
}

/**
 * A customer bringing part of a sale back (PRD 1, 10).
 *
 * Driven by what each line can still give back, so the same goods cannot come
 * back twice. Stock, value and money all follow on the server from the sale's
 * own lines: an outstanding balance absorbs the value before any cash leaves
 * the till.
 */
function TakeGoodsBack({
  saleId,
  onDone,
  onCancel,
}: {
  saleId: string;
  onDone: () => void;
  onCancel: () => void;
}) {
  const [lines, setLines] = useState<ReturnableLine[] | null>(null);
  /** What has been typed, and whether each line can be sold again. */
  const [coming, setComing] = useState<Record<string, string>>({});
  const [restock, setRestock] = useState<Record<string, boolean>>({});
  /** Lines sold by the pack where single pieces are coming back instead. */
  const [inPieces, setInPieces] = useState<Record<string, boolean>>({});

  /** Sold by the pack, so part of one can come back as single pieces. */
  const byPack = (line: ReturnableLine) => Boolean(line.pack_name) && Number(line.units_per_pack ?? 1) !== 1;
  const pieces = (line: ReturnableLine) => {
    if (!byPack(line)) return false;
    const chosenWay = inPieces[line.sale_line_id];
    if (chosenWay !== undefined) return chosenWay;
    // Part of a pack already back leaves a part only pieces can say.
    const packsLeft = Number(line.base_quantity_returnable ?? 0) / Number(line.units_per_pack ?? 1);
    return packsLeft !== Math.round(packsLeft);
  };
  /** What can still come back, in what is being typed. */
  const limit = (line: ReturnableLine) =>
    Number(pieces(line) ? line.base_quantity_returnable ?? 0 : line.quantity_returnable);
  const [reason, setReason] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [idempotencyKey, setIdempotencyKey] = useState(() => crypto.randomUUID());

  useEffect(() => {
    api
      .returnableLines(saleId)
      .then((result) => setLines(result.lines.filter((line) => Number(line.quantity_returnable) > 0)))
      .catch((cause) => setError(describeError(cause, tr("Could not load this sale's lines"))));
  }, [saleId]);

  // Only what somebody typed, and never more than the line can give back.
  const chosen = Object.entries(coming).filter(([, value]) => Number(value) > 0);
  const over = (line: ReturnableLine) => Number(coming[line.sale_line_id] ?? 0) > limit(line);
  const ready = chosen.length > 0 && reason.trim().length >= 3 && !(lines ?? []).some(over);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (!ready) return;
    setBusy(true);
    setError(null);
    try {
      await api.recordReturn(saleId, {
        lines: chosen.map(([sale_line_id, qty]) => {
          const line = (lines ?? []).find((item) => item.sale_line_id === sale_line_id);
          return {
            sale_line_id,
            quantity: qty,
            restock: restock[sale_line_id] ?? true,
            ...(line && pieces(line) ? { in_product_unit: true } : {}),
          };
        }),
        reason: reason.trim(),
        idempotency_key: idempotencyKey,
      });
      setIdempotencyKey(crypto.randomUUID());
      onDone();
    } catch (cause) {
      setError(describeError(cause, tr("Could not record the return")));
    } finally {
      setBusy(false);
    }
  }

  if (lines !== null && lines.length === 0) {
    return (
      <div className="card">
        <div className="card-title">{tr("Take goods back")}</div>
        <Alert kind="warn">{tr("Every line of this sale has already come back.")}</Alert>
        <button type="button" className="secondary" onClick={onCancel}>
          {tr("Close")}
        </button>
      </div>
    );
  }

  return (
    <form className="card" onSubmit={submit}>
      <div className="card-title">{tr("Take goods back")}</div>
      <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
        {tr("Enter how many of each are coming back. Anything not fit to sell again still comes back on the ledger and is then written off, so the loss has a reason. A customer who still owes on this sale has the value taken off what they owe before any cash is handed over.")}
      </p>
      <Alert>{error}</Alert>
      {lines === null ? (
        <p className="muted">{tr("Loading…")}</p>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>{tr("Item")}</th>
                <th className="num">{tr("Sold|quantity")}</th>
                <th className="num">{tr("Already back")}</th>
                <th className="num">{tr("Coming back")}</th>
                <th>{tr("Fit to sell again")}</th>
              </tr>
            </thead>
            <tbody>
              {lines.map((line) => (
                <tr key={line.sale_line_id}>
                  <td>
                    {line.description}
                    <div className="muted" style={{ fontSize: "0.8rem" }}>
                      {isMeasured(line.unit) && !line.pack_name
                        ? `${amount(line.unit_price)} / ${unitLabel(line.unit ?? "")}`
                        : tr("{amount} each", {
                            amount: amount(
                              pieces(line)
                                ? Number(line.unit_price) / Number(line.units_per_pack ?? 1)
                                : line.unit_price,
                            ),
                          })}
                    </div>
                    {/* Sold by the carton: the whole carton, or loose pieces of it. */}
                    {byPack(line) && (
                      <select
                        aria-label={tr("Coming back as")}
                        value={pieces(line) ? "pieces" : "packs"}
                        onChange={(e) => {
                          setInPieces((all) => ({ ...all, [line.sale_line_id]: e.target.value === "pieces" }));
                          setComing((all) => ({ ...all, [line.sale_line_id]: "" }));
                        }}
                      >
                        <option value="packs">{line.pack_name}</option>
                        <option value="pieces">{tr("Single pieces")}</option>
                      </select>
                    )}
                  </td>
                  <td className="num muted">{saidQuantity(line.quantity_sold, line)}</td>
                  <td className="num muted">
                    {pieces(line)
                      ? `${quantity(line.base_quantity_returned ?? 0)} ${unitLabel(line.unit ?? "")}`.trim()
                      : quantity(line.quantity_returned)}
                  </td>
                  <td className="num nowrap">
                    <input
                      style={{ width: 90, textAlign: "right" }}
                      inputMode="decimal"
                      aria-label={tr("How many {product} are coming back", { product: line.description })}
                      placeholder="0"
                      value={coming[line.sale_line_id] ?? ""}
                      onChange={(e) =>
                        setComing((all) => ({ ...all, [line.sale_line_id]: e.target.value }))
                      }
                    />{" "}
                    {/* Most returns are the whole line, so it is one click.
                        Plainly, not formatted: the field has to parse it
                        back, and a thousands separator would not. */}
                    <button
                      type="button"
                      className="link"
                      onClick={() =>
                        setComing((all) => ({
                          ...all,
                          [line.sale_line_id]: String(limit(line)),
                        }))
                      }
                    >
                      {tr("All")}
                    </button>
                    {over(line) && (
                      <div className="muted" style={{ fontSize: "0.8rem", color: "var(--danger)" }}>
                        {tr("Only {quantity} can come back", { quantity: quantity(limit(line)) })}
                      </div>
                    )}
                  </td>
                  <td>
                    {/* The label says what the tick does rather than
                        repeating the header, so the consequence is on
                        screen before the return is saved. */}
                    <label className="toggle" style={{ padding: 0 }}>
                      <input
                        type="checkbox"
                        aria-label={tr("{product} can be sold again", { product: line.description })}
                        checked={restock[line.sale_line_id] ?? true}
                        disabled={!(Number(coming[line.sale_line_id] ?? 0) > 0)}
                        onChange={(e) =>
                          setRestock((all) => ({ ...all, [line.sale_line_id]: e.target.checked }))
                        }
                      />
                      <span className="muted nowrap" style={{ fontSize: "0.82rem" }}>
                        {restock[line.sale_line_id] ?? true ? tr("back on the shelf") : tr("written off")}
                      </span>
                    </label>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      <Field label={tr("Why it is coming back")} hint={tr("the customer and the audit trail both see this")}>
        <input value={reason} onChange={(e) => setReason(e.target.value)} placeholder={tr("e.g. wrong size")} />
      </Field>
      <div className="row">
        <button type="submit" disabled={busy || !ready}>
          {busy
            ? tr("Saving…")
            : chosen.length === 0
              ? tr("Enter what is coming back")
              : reason.trim().length < 3
                ? tr("Say why it is coming back")
                : countOf(chosen.length, "Take back 1 line", "Take back {count} lines")}
        </button>
        <button type="button" className="secondary" onClick={onCancel}>
          {tr("Cancel")}
        </button>
      </div>
    </form>
  );
}

/** Reversing the whole sale, with the reason that goes on the record. */
function VoidSale({
  saleId,
  onDone,
  onCancel,
}: {
  saleId: string;
  onDone: () => void;
  onCancel: () => void;
}) {
  const [reason, setReason] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (reason.trim().length < 3) return;
    setBusy(true);
    setError(null);
    try {
      await api.voidSale(saleId, reason.trim());
      onDone();
    } catch (cause) {
      setError(describeError(cause, tr("Could not void the sale")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <form className="card" onSubmit={submit}>
      <div className="card-title">{tr("Void this sale")}</div>
      <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
        {tr("The whole sale is reversed: the goods go back on the shelf and the sale is kept as a record. Nothing is deleted. To take back only part of it, use Take goods back instead.")}
      </p>
      <Alert>{error}</Alert>
      <Field label={tr("Why")}>
        <input
          value={reason}
          onChange={(e) => setReason(e.target.value)}
          placeholder={tr("e.g. rung up twice")}
          autoFocus
        />
      </Field>
      <div className="row">
        <button type="submit" disabled={busy || reason.trim().length < 3}>
          {busy ? tr("Voiding…") : tr("Void the sale")}
        </button>
        <button type="button" className="secondary" onClick={onCancel}>
          {tr("Cancel")}
        </button>
      </div>
    </form>
  );
}

/** What has already come back off this sale. */
function CameBack({ sale }: { sale: Sale }) {
  return (
    <div className="card">
      <div className="card-title">{tr("Came back")}</div>
      <div className="table-wrap">
        <table>
          <thead>
            <tr>
              <th data-fold="meta">{tr("Return")}</th>
              <th data-fold="meta">{tr("When")}</th>
              <th data-fold="title">{tr("Items")}</th>
              <th data-fold="body">{tr("Why")}</th>
              <th className="num" data-fold="amount">{tr("Value")}</th>
              <th className="num" data-fold="body">{tr("Given back")}</th>
            </tr>
          </thead>
          <tbody>
            {sale.returns.map((item) => (
              <tr key={item.id}>
                <td className="nowrap">{item.number}</td>
                <td className="muted nowrap">{dateTime(item.returned_at)}</td>
                <td>
                  {item.lines.map((line) => (
                    <div key={line.id} style={{ fontSize: "0.88rem" }}>
                      {line.description} × {saidQuantity(line.quantity, line)}
                      {!line.restock && (
                        <span className="badge warn" style={{ marginLeft: 6 }}>
                          {tr("written off")}
                        </span>
                      )}
                    </div>
                  ))}
                </td>
                <td className="muted">{item.reason}</td>
                <td className="num">{amount(item.total_amount)}</td>
                <td className="num">
                  {/* Money handed over and value taken off a balance are not
                      the same thing, and a shop needs to tell them apart. */}
                  {Number(item.refunded_amount) > 0 && (
                    <div>{tr("{amount} refunded", { amount: amount(item.refunded_amount) })}</div>
                  )}
                  {Number(item.credited_amount) > 0 && (
                    <div className="muted">
                      {tr("{amount} off what was owed", { amount: amount(item.credited_amount) })}
                    </div>
                  )}
                  {Number(item.refunded_amount) === 0 && Number(item.credited_amount) === 0 && (
                    <span className="muted">—</span>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
