"use client";

import Link from "next/link";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { WriteToCustomer } from "@/components/CustomerDebt";
import { useMoneyWait, type MoneySeen } from "@/components/MoneyWait";
import { Alert, Empty, Field, PageHead, Pick, PickList, Stat } from "@/components/ui";
import { api, ApiError, type Customer, type Pack, type Product, type Variant } from "@/lib/api";
import { customerName, money, quantity, unitLabel } from "@/lib/format";
import { describeError, useSession } from "@/lib/session";
import { english, tr, trRich } from "@/lib/i18n";
import { isMeasured, lineTax, lineTotal, packLabel, roundQuantity, weighHint } from "@/lib/units";

type CartLine = {
  /** The variant and the pack: a carton and a loose bar are two lines. */
  key: string;
  variantId: string;
  productId: string;
  name: string;
  /** The price of one of what the line counts: a bar, a kilo, a carton. */
  unitPrice: number;
  quantity: number;
  /** The product's own unit — pcs, kg — which stock is counted in. */
  unit: string;
  /** Sold by this pack, so the line counts cartons; null for the product's own unit. */
  pack: Pack | null;
  /** Its stock is counted, and the reader may see the count. */
  tracked: boolean;
  /** What was last known to be on the shelf of the branch selling, in the
   *  product's own unit; null where that is not known. */
  available: number | null;
  /** The product's own tax, as a share; null to take the shop's. */
  taxRate: number | null;
  /** The money typed for something weighed, while it is being typed. */
  moneyTyped?: string;
};

/** Weighed or measured, and so asked as an amount rather than counted. */
function weighed(line: CartLine): boolean {
  return line.pack === null && isMeasured(line.unit);
}

/** The branch this person last sold from in this browser, if any. */
function rememberedBranch(key: string): string | null {
  try {
    return window.localStorage.getItem(key);
  } catch {
    return null;
  }
}

function rememberBranch(key: string, branchId: string): void {
  try {
    window.localStorage.setItem(key, branchId);
  } catch {
    // Private mode or a full store: the choice lasts until the page closes.
  }
}

const PAYMENT_METHODS = [
  { value: "cash", label: english("Cash") },
  { value: "telebirr", label: english("Telebirr") },
  { value: "cbe_birr", label: english("CBE Birr") },
  { value: "bank_transfer", label: english("Bank transfer") },
  { value: "card", label: english("Card") },
  { value: "cheque", label: english("Cheque") },
];

type PaymentRow = { key: string; method: string; amount: string };

/** Paid one way, the whole total; paid several, the last takes what the others leave. */
function fillRest(rows: PaymentRow[], total: number): PaymentRow[] {
  const text = (value: number) => (value > 0 ? value.toFixed(2) : "");
  if (rows.length === 1) return [{ ...rows[0], amount: text(total) }];
  const others = rows.slice(0, -1).reduce((sum, row) => sum + Number(row.amount || 0), 0);
  return [...rows.slice(0, -1), { ...rows[rows.length - 1], amount: text(total - others) }];
}

type Paid = { method: string; amount: string };

/**
 * What goes in the books: the amounts as typed, less the change, which comes
 * off the cash. A sale is worth its total however big the note was, and the
 * server refuses payments above it.
 */
function recordedPayments(rows: PaymentRow[], change: number): Paid[] {
  let left = Math.round(change * 100);
  const cents = rows.map((row) => Math.round(Number(row.amount || 0) * 100));
  // Paid one way, what was handed over less the change, whatever the way.
  if (rows.length === 1) {
    const amount = Math.max(0, cents[0] - left);
    return amount > 0 ? [{ method: rows[0].method, amount: (amount / 100).toFixed(2) }] : [];
  }
  for (let index = rows.length - 1; index >= 0 && left > 0; index--) {
    if (rows[index].method !== "cash") continue;
    const taken = Math.min(left, cents[index]);
    cents[index] -= taken;
    left -= taken;
  }
  return rows
    .map((row, index) => ({ method: row.method, amount: (cents[index] / 100).toFixed(2) }))
    .filter((row) => Number(row.amount) > 0);
}

const DUE_PRESETS = [
  { value: "", label: english("No due date") },
  { value: "today", label: english("Today") },
  { value: "tomorrow", label: english("Tomorrow") },
  { value: "7_days", label: english("In 7 days") },
  { value: "15_days", label: english("In 15 days") },
  { value: "30_days", label: english("In 30 days") },
];

export default function NewSalePage() {
  return (
    <AppShell>
      <NewSale />
    </AppShell>
  );
}

function NewSale() {
  const { session, can, canWrite } = useSession();
  const currency = session?.currency ?? "ETB";
  // Suggestions after an item is added are the owner's choice, off unless
  // turned on in Settings.
  const relatedOn = Boolean(session?.related_at_till);

  // The branches this till may sell from: the open ones among the reader's
  // own.  A salesperson of one branch has one and is offered no other; the
  // server refuses any other all the same.
  const tillBranches = useMemo(
    () => (session?.branches ?? []).filter((branch) => branch.is_active),
    [session],
  );
  // The choice is kept in this browser for this person in this business
  // only: whoever signs in next starts from their own.
  const memoryKey = session ? `estock.till.branch.v1.${session.tenant_id}.${session.user.id}` : null;
  const [chosenBranch, setChosenBranch] = useState<string | null>(null);
  useEffect(() => {
    setChosenBranch(memoryKey ? rememberedBranch(memoryKey) : null);
  }, [memoryKey]);
  // Where the goods come off the shelf: the branch chosen while it is still
  // one of theirs and open; otherwise the main branch, where it is one of
  // theirs; otherwise their first.  Empty with no open branch, and then the
  // server picks this person's own.
  const branchId = (
    tillBranches.find((branch) => branch.id === chosenBranch) ??
    tillBranches.find((branch) => branch.is_default) ??
    tillBranches[0]
  )?.id ?? "";

  const [search, setSearch] = useState("");
  const [results, setResults] = useState<Product[]>([]);
  const [cart, setCart] = useState<CartLine[]>([]);
  const [customers, setCustomers] = useState<Customer[]>([]);
  const [customerId, setCustomerId] = useState("");
  const [addingCustomer, setAddingCustomer] = useState(false);
  // How the customer pays: one way, or split across two or three (part
  // cash, part Telebirr). The first row starts at the whole total.
  const [payments, setPayments] = useState<PaymentRow[]>([{ key: "p0", method: "cash", amount: "" }]);
  const [duePreset, setDuePreset] = useState("");
  const [creditNote, setCreditNote] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [warnings, setWarnings] = useState<string[]>([]);
  const [lastSale, setLastSale] = useState<{
    id: string;
    number: string;
    balance: string;
    /** What a customer with a name took on credit, to be sent to them. */
    debt: { id: string; customerId: string; name: string } | null;
  } | null>(null);
  const [isWriting, setIsWriting] = useState(false);
  const [busy, setBusy] = useState(false);
  // Generated once per cart, so a retried submission cannot post twice.
  const [idempotencyKey, setIdempotencyKey] = useState(() => crypto.randomUUID());
  const { seeMoney, moneyWait } = useMoneyWait();
  // The money seen for a sale whose answer was lost. It may be saved already
  // with that money, which would then be waited for in vain.
  const seenBefore = useRef<{ sale: string; payments: Array<Paid & MoneySeen> } | null>(null);
  // The item last found by name or barcode, and what goes with it. Picking
  // a suggestion leaves them be, so two or three can be picked in a row.
  const [suggestFor, setSuggestFor] = useState<{ id: string; name: string } | null>(null);
  const [related, setRelated] = useState<Product[]>([]);

  useEffect(() => {
    // Results belong to one query: clear them the moment the query changes so
    // a fast tap can never add an item from the previous list.
    setResults([]);
    if (!search.trim()) return;
    let stale = false;
    const timer = setTimeout(() => {
      api
        // What is on hand is what is on the shelf of the branch selling.
        .products({ q: search, limit: 20, branch_id: branchId || undefined })
        .then((page) => {
          if (!stale) setResults(page.items);
        })
        .catch(() => setResults([]));
    }, 200);
    return () => {
      stale = true;
      clearTimeout(timer);
    };
  }, [search, branchId]);

  useEffect(() => {
    // Cleared first, as the results are, so a fast tap never adds what went
    // with the item before.
    setRelated([]);
    if (!relatedOn || !suggestFor) return;
    let stale = false;
    api
      // Counted on the shelf of the branch selling, like everything here.
      .relatedProducts(suggestFor.id, branchId || undefined)
      .then((answer) => {
        if (!stale) setRelated(answer.items);
      })
      .catch(() => {
        if (!stale) setRelated([]);
      });
    return () => {
      stale = true;
    };
  }, [relatedOn, suggestFor, branchId]);

  const loadCustomers = useCallback(
    () =>
      api
        .customers({ limit: 200 })
        .then((page) => setCustomers(page.items))
        .catch(() => setCustomers([])),
    [],
  );

  useEffect(() => {
    void loadCustomers();
  }, [loadCustomers]);

  // The shop's tax, for a product with no rate of its own.
  const shopTax = Number(session?.default_tax_rate ?? 0) || 0;

  // Summed as the server sums it, to the cent, so the money taken here is
  // the money the sale is recorded at.  The server adds each line's tax on
  // top of its price; a total without it would take too little, and leave
  // the tax as a debt or the sale refused.
  const tax = useMemo(
    () =>
      Math.round(
        cart.reduce(
          (sum, line) =>
            sum + lineTax(lineTotal(line.quantity, line.unitPrice), line.taxRate ?? shopTax) * 100,
          0,
        ),
      ) / 100,
    [cart, shopTax],
  );
  const total = useMemo(
    () =>
      Math.round(
        cart.reduce((sum, line) => sum + lineTotal(line.quantity, line.unitPrice) * 100, 0) + tax * 100,
      ) / 100,
    [cart, tax],
  );

  /** How many of the product's own unit the cart holds of one variant, across its lines. */
  const inCart = useCallback(
    (variantId: string) =>
      cart
        .filter((line) => line.variantId === variantId)
        .reduce((sum, line) => sum + line.quantity * (line.pack ? Number(line.pack.units) : 1), 0),
    [cart],
  );

  // A weighed line just added has its quantity chosen, so the weight off the
  // scale is typed straight over it.
  const [focusKey, setFocusKey] = useState<string | null>(null);
  useEffect(() => {
    if (!focusKey) return;
    const field = document.getElementById(`qty-${focusKey}`) as HTMLInputElement | null;
    field?.focus();
    field?.select();
    setFocusKey(null);
  }, [focusKey, cart]);

  function changeLine(key: string, change: Partial<CartLine>) {
    setCart((lines) => lines.map((item) => (item.key === key ? { ...item, ...change } : item)));
  }

  // Default to "paid in full": the one row is the total, or the last of
  // several takes what the others leave. The cashier can lower it to sell
  // part on credit.
  useEffect(() => {
    setPayments((rows) => fillRest(rows, total));
  }, [total]);

  const received = payments.reduce((sum, row) => sum + Number(row.amount || 0), 0);
  const balance = Math.max(0, total - received);
  // More than the total is change, handed back from the cash.
  const change = Math.max(0, received - total);
  const cashReceived = payments
    .filter((row) => row.method === "cash")
    .reduce((sum, row) => sum + Number(row.amount || 0), 0);

  function setPayment(key: string, edit: Partial<PaymentRow>) {
    setPayments((rows) => {
      const next = rows.map((row) => (row.key === key ? { ...row, ...edit } : row));
      // Lowering one way leaves the rest to the last one.
      const last = next.length - 1;
      if (edit.amount === undefined || last < 1 || next[last].key === key) return next;
      return fillRest(next, total);
    });
  }

  /** Take a way off: one way left is paid in full again. */
  function removePayment(key: string) {
    setPayments((rows) => fillRest(rows.filter((row) => row.key !== key), total));
  }

  /** Another way to pay, for what is left: the first method not used yet. */
  function splitPayment() {
    setPayments((rows) => {
      const used = new Set(rows.map((row) => row.method));
      const next = PAYMENT_METHODS.find((option) => !used.has(option.value))?.value ?? "cash";
      const left = Math.max(0, total - rows.reduce((sum, row) => sum + Number(row.amount || 0), 0));
      return [...rows, { key: `p${Date.now()}`, method: next, amount: left ? left.toFixed(2) : "" }];
    });
  }

  const addVariant = useCallback(
    (
      variant: Variant,
      productId: string,
      name: string,
      trackStock: boolean,
      unit: string,
      pack: Pack | null = null,
    ) => {
      const key = `${variant.id}:${pack?.id ?? ""}`;
      setCart((lines) => {
        const existing = lines.find((line) => line.key === key);
        if (existing) {
          return lines.map((line) =>
            line.key === key ? { ...line, quantity: roundQuantity(line.quantity + 1), moneyTyped: undefined } : line,
          );
        }
        return [
          ...lines,
          {
            key,
            variantId: variant.id,
            productId,
            name,
            unitPrice: Number((pack ? pack.price : variant.selling_price) ?? 0),
            quantity: 1,
            unit,
            pack,
            tracked: trackStock && variant.quantity_on_hand !== null,
            available:
              trackStock && variant.quantity_on_hand !== null
                ? Number(variant.quantity_on_hand)
                : null,
            taxRate:
              variant.tax_rate === null || variant.tax_rate === undefined
                ? null
                : Number(variant.tax_rate),
          },
        ];
      });
      if (!pack && isMeasured(unit)) setFocusKey(key);
      setLastSale(null);
    },
    [],
  );

  const addProduct = useCallback(
    (product: Product, pack: Pack | null = null) => {
      const variant = product.variants[0];
      if (!variant) return;
      addVariant(variant, product.id, product.name, product.track_stock, product.unit_of_measure, pack);
    },
    [addVariant],
  );

  /** Added from what was searched or scanned: suggest what goes with it. */
  function found(product: Product, pack: Pack | null = null) {
    addProduct(product, pack);
    setSuggestFor({ id: product.id, name: product.name });
  }

  // What goes with the item last found, less what the cart has already and
  // what has run out on this shelf; shown while that item is in the cart.
  const suggestions = useMemo(() => {
    if (!suggestFor || !cart.some((line) => line.productId === suggestFor.id)) return [];
    const taken = new Set(cart.map((line) => line.productId));
    return related.filter(
      (item) =>
        !taken.has(item.id) &&
        item.variants.length > 0 &&
        !(item.track_stock && item.quantity_on_hand !== null && Number(item.quantity_on_hand) <= 0),
    );
  }, [related, cart, suggestFor]);

  async function scanBarcode(code: string) {
    try {
      // A carton's own code finds the carton, not a single bar.
      const variant = await api.lookupBarcode(code, branchId || undefined);
      addVariant(
        variant,
        variant.product_id ?? variant.id,
        variant.display_name ?? variant.product_name ?? variant.sku ?? tr("Scanned item"),
        variant.quantity_on_hand !== null,
        variant.unit_of_measure ?? "pcs",
        variant.pack ?? null,
      );
      if (variant.product_id) {
        setSuggestFor({
          id: variant.product_id,
          name: variant.product_name ?? variant.display_name ?? tr("Scanned item"),
        });
      }
      setSearch("");
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Barcode not found")));
    }
  }

  // Only the answer to the latest choice of branch counts the cart again.
  const recount = useRef(0);

  /** Sell from another of the reader's branches, from now on in this
   *  browser.  What is already in the cart is counted again, on that
   *  branch's shelf. */
  function chooseBranch(id: string) {
    setChosenBranch(id);
    if (memoryKey) rememberBranch(memoryKey, id);
    const asked = ++recount.current;
    const productIds = [...new Set(cart.filter((line) => line.tracked).map((line) => line.productId))];
    if (productIds.length === 0) return;
    void Promise.all(productIds.map((productId) => api.productStock(productId).catch(() => null))).then(
      (answers) => {
        if (asked !== recount.current) return;
        const counted = new Set<string>();
        const onShelf = new Map<string, number>();
        answers.forEach((rows, index) => {
          if (!rows) return;
          counted.add(productIds[index]);
          for (const row of rows) {
            if (row.branch_id !== id) continue;
            onShelf.set(row.variant_id, (onShelf.get(row.variant_id) ?? 0) + Number(row.quantity));
          }
        });
        // A line added since was counted on the new shelf already.
        setCart((lines) =>
          lines.map((line) =>
            line.tracked && productIds.includes(line.productId)
              ? {
                  ...line,
                  // Not known rather than wrong, where the count did not come back.
                  available: counted.has(line.productId) ? (onShelf.get(line.variantId) ?? 0) : null,
                }
              : line,
          ),
        );
      },
    );
  }

  /** The customer every new shop starts with: the "nobody chosen" choice. */
  const walkIn = customers.find((customer) => customer.is_walk_in);

  /** The payments, each with the money seen for it, where the shop's own phone
   *  reads the bank's messages; null when somebody went back to change one. */
  async function seenPayments(): Promise<Array<Paid & MoneySeen> | null> {
    const recorded = recordedPayments(payments, change);
    const sale = JSON.stringify([idempotencyKey, recorded]);
    if (seenBefore.current?.sale === sale) return seenBefore.current.payments;
    const seen: Array<Paid & MoneySeen> = [];
    for (const payment of recorded) {
      const theirs = await seeMoney({
        method: payment.method,
        // What was sent, change and all: 1,300 for a sale of 1,250 comes in
        // as 1,300.
        amount: payments.length === 1 ? Number(payments[0].amount).toFixed(2) : payment.amount,
      });
      if (!theirs) return null;
      seen.push({ ...payment, ...theirs });
    }
    seenBefore.current = { sale, payments: seen };
    return seen;
  }

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (cart.length === 0) return;
    setBusy(true);
    setError(null);
    setWarnings([]);
    try {
      // Paid two ways, the change has to come out of the cash.
      if (payments.length > 1 && change > cashReceived + 0.004) {
        setError(tr("Change can only be given from cash. Lower the other amounts."));
        return;
      }
      const paid = await seenPayments();
      if (!paid) return;
      const result = await api.createSale({
        lines: cart.map((line) => ({
          variant_id: line.variantId,
          ...(line.pack ? { pack_id: line.pack.id } : {}),
          quantity: String(roundQuantity(line.quantity)),
        })),
        payments: paid,
        branch_id: branchId || undefined,
        // Nobody chosen is the walk-in customer, where the shop has one.
        customer_id: customerId || walkIn?.id || undefined,
        due_date_preset: balance > 0 && duePreset ? duePreset : undefined,
        credit_note: balance > 0 && creditNote ? creditNote : undefined,
        idempotency_key: idempotencyKey,
      });
      setWarnings(result.warnings ?? []);
      setLastSale({
        id: result.sale.id,
        number: result.sale.number,
        balance: result.sale.balance_due,
        // Bought on credit by somebody with a name, who can be sent what
        // they took.
        debt:
          result.credit_transaction_id && result.sale.customer_id && can("credit:followup")
            ? {
                id: result.credit_transaction_id,
                customerId: result.sale.customer_id,
                name: result.sale.customer_name ?? "",
              }
            : null,
      });
      // Straight on to the next customer: the cart clears, the screen stays.
      setCart([]);
      setPayments([{ key: "p0", method: "cash", amount: "" }]);
      setCustomerId("");
      setDuePreset("");
      setCreditNote("");
      setSuggestFor(null);
      setIdempotencyKey(crypto.randomUUID());
      seenBefore.current = null;
    } catch (cause) {
      // Refused, it was not saved, and the money is there to be seen again.
      if (cause instanceof ApiError && cause.isRefusal) seenBefore.current = null;
      setError(describeError(cause, tr("Could not complete the sale")));
    } finally {
      setBusy(false);
    }
  }

  if (!canWrite || !can("sale:create")) {
    return (
      <>
        <PageHead title={tr("New sale")} />
        <Alert kind="warn">{tr("You cannot record sales with this account.")}</Alert>
      </>
    );
  }

  return (
    <>
      <PageHead title={tr("New sale")} subtitle={tr("Find products, take payment, done.")} />

      <Alert>{error}</Alert>
      {lastSale && (
        <Alert kind="ok">
          {Number(lastSale.balance) > 0
            ? tr("Sale {number} recorded with {amount} on credit.", {
                number: lastSale.number,
                amount: money(lastSale.balance, currency),
              })
            : tr("Sale {number} recorded.", { number: lastSale.number })}{" "}
          <Link href={`/sales/${lastSale.id}`}>{tr("Receipt →")}</Link>
          {lastSale.debt && (
            <>
              {" "}
              <button type="button" className="link" onClick={() => setIsWriting(true)}>
                {tr("Send it to {name}", { name: lastSale.debt.name })}
              </button>
            </>
          )}
        </Alert>
      )}
      {isWriting && lastSale?.debt && (
        <WriteToCustomer
          customerId={lastSale.debt.customerId}
          name={lastSale.debt.name}
          kind="taken"
          creditId={lastSale.debt.id}
          onClose={() => setIsWriting(false)}
        />
      )}
      {warnings.map((warning) => (
        <Alert key={warning} kind="warn">
          {warning}
        </Alert>
      ))}

      {/* Side by side on a wide screen: finding on the left, the cart and the
          money on the right, so neither scrolls the other out of sight. */}
      <div className="pos">
        <div className="card pos-find">
          {/* Said before anything is found, for somebody who may sell from
              more than one branch: the stock shown is that branch's. */}
          {tillBranches.length > 1 && (
            <Field label={tr("Selling from")} hint={tr("the goods come off its shelf")}>
              <select value={branchId} onChange={(e) => chooseBranch(e.target.value)}>
                {tillBranches.map((branch) => (
                  <option key={branch.id} value={branch.id}>
                    {branch.is_default ? tr("{branch} · main branch", { branch: branch.name }) : branch.name}
                  </option>
                ))}
              </select>
            </Field>
          )}
          <Field label={tr("Find a product")} hint={tr("name, or scan a barcode")}>
            <input
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              onKeyDown={(e) => {
                // A barcode scanner types fast and ends with Enter.
                if (e.key === "Enter" && search.trim()) {
                  e.preventDefault();
                  void scanBarcode(search.trim());
                }
              }}
              placeholder={tr("Start typing or scan…")}
              autoFocus
            />
          </Field>

          {search && results.length > 0 && (
            <PickList>
              {results.slice(0, 8).map((product) => {
                const unit = product.unit_of_measure;
                const packs = product.variants[0]?.packs ?? [];
                const price = money(product.variants[0]?.selling_price, currency);
                return (
                  <Pick
                    key={product.id}
                    onPick={() => found(product)}
                    name={product.name}
                    meta={[
                      // What is weighed is priced by the kilo, and says so.
                      isMeasured(unit) ? `${price} / ${unitLabel(unit)}` : price,
                      product.track_stock
                        ? tr("{quantity} on hand", {
                            quantity: `${quantity(product.quantity_on_hand ?? "0")} ${unitLabel(unit)}`.trim(),
                          })
                        : null,
                    ]
                      .filter(Boolean)
                      .join(" · ")}
                    // Each pack it comes in is a button of its own, so a
                    // whole carton is one click too.
                    extra={
                      packs.length > 0 ? (
                        <div className="pick-packs">
                          {packs.map((pack) => (
                            <button
                              key={pack.id}
                              type="button"
                              className="pick-pack"
                              onClick={() => found(product, pack)}
                            >
                              + {packLabel(pack, unit)} · {money(pack.price, currency)}
                            </button>
                          ))}
                        </div>
                      ) : null
                    }
                  />
                );
              })}
            </PickList>
          )}

          {suggestFor && suggestions.length > 0 && (
            <section className="till-related" aria-labelledby="till-related-title">
              <div id="till-related-title" className="till-related-title">
                {tr("Goes well with {name}", { name: suggestFor.name })}
              </div>
              <div className="till-related-items">
                {suggestions.map((item) => {
                  const unit = item.unit_of_measure;
                  const price = money(item.variants[0]?.selling_price, currency);
                  return (
                    <button
                      key={item.id}
                      type="button"
                      className="till-related-item"
                      onClick={() => addProduct(item)}
                    >
                      <span>+ {item.name}</span>
                      <span className="meta">
                        {[
                          isMeasured(unit) ? `${price} / ${unitLabel(unit)}` : price,
                          item.track_stock && item.quantity_on_hand !== null
                            ? tr("{quantity} on hand", {
                                quantity: `${quantity(item.quantity_on_hand)} ${unitLabel(unit)}`.trim(),
                              })
                            : null,
                        ]
                          .filter(Boolean)
                          .join(" · ")}
                      </span>
                    </button>
                  );
                })}
              </div>
            </section>
          )}
        </div>

        <form onSubmit={submit} className="pos-till">
          <div className="card">
            <div className="card-title">{tr("Cart")}</div>
            {cart.length === 0 ? (
              <Empty title={tr("Nothing added yet")}>
                <p>{tr("Find a product by its name, or scan its barcode.")}</p>
              </Empty>
            ) : (
              <div className="table-wrap">
                <table>
                  <thead>
                    <tr>
                      {/* On a phone a line of the cart is two lines, as it
                          is in the phone app: what and what it comes to,
                          then its price, how many, and the way to drop it. */}
                      <th data-fold="title">{tr("Item")}</th>
                      <th className="num" data-fold="meta">{tr("Price")}</th>
                      <th className="num" data-fold="side">{tr("Qty")}</th>
                      <th className="num" data-fold="amount">{tr("Total")}</th>
                      <th data-fold="side" />
                    </tr>
                  </thead>
                  <tbody>
                    {cart.map((line) => (
                      <tr key={line.key}>
                        <td>
                          {line.name}
                          {line.available !== null && inCart(line.variantId) > line.available && (
                            <>
                              {" "}
                              <span className="badge danger">
                                {tr("only {quantity} in stock", {
                                  quantity: `${quantity(line.available)} ${unitLabel(line.unit)}`.trim(),
                                })}
                              </span>
                            </>
                          )}
                          {line.pack && <div className="cart-sub muted">{packLabel(line.pack, line.unit)}</div>}
                          {weighed(line) && <div className="cart-sub muted">{weighHint(line.unit)}</div>}
                        </td>
                        <td className="num">
                          {money(line.unitPrice, currency)}
                          {weighed(line) && <span className="muted"> / {unitLabel(line.unit)}</span>}
                        </td>
                        <td className="num" style={{ width: 90 }}>
                          <input
                            id={`qty-${line.key}`}
                            type="number"
                            min="0.001"
                            step="any"
                            value={line.quantity}
                            aria-label={weighed(line) ? unitLabel(line.unit) : tr("Qty")}
                            onChange={(e) =>
                              changeLine(line.key, { quantity: Number(e.target.value), moneyTyped: undefined })
                            }
                            style={{ textAlign: "right" }}
                          />
                        </td>
                        <td className="num">
                          {weighed(line) ? (
                            // Fifty birr's worth: the money typed, the weight worked out.
                            <input
                              className="cart-money"
                              inputMode="decimal"
                              aria-label={tr("For how much money?")}
                              value={line.moneyTyped ?? lineTotal(line.quantity, line.unitPrice).toFixed(2)}
                              onChange={(e) => {
                                const typed = e.target.value;
                                const amount = Number(typed);
                                changeLine(line.key, {
                                  moneyTyped: typed,
                                  ...(amount > 0 && line.unitPrice > 0
                                    ? { quantity: roundQuantity(amount / line.unitPrice) }
                                    : {}),
                                });
                              }}
                              onBlur={() => changeLine(line.key, { moneyTyped: undefined })}
                              style={{ textAlign: "right" }}
                            />
                          ) : (
                            money(lineTotal(line.quantity, line.unitPrice), currency)
                          )}
                        </td>
                        <td className="num">
                          <button
                            type="button"
                            className="link"
                            onClick={() => setCart((lines) => lines.filter((item) => item.key !== line.key))}
                          >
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

          {cart.length > 0 && (
            <div className="card">
              <div className="card-title">{tr("Payment")}</div>
              {payments.map((row, index) => (
                <div className="grid payment-row" key={row.key}>
                  <Field label={index === 0 ? tr("Method") : tr("Another way to pay")}>
                    <select
                      value={row.method}
                      onChange={(e) => setPayment(row.key, { method: e.target.value })}
                      aria-label={index === 0 ? tr("Method") : tr("Another way to pay")}
                    >
                      {PAYMENT_METHODS.map((option) => (
                        <option key={option.value} value={option.value}>
                          {tr(option.label)}
                        </option>
                      ))}
                    </select>
                  </Field>
                  <Field
                    label={index === 0 ? tr("Amount received") : tr("Amount")}
                    hint={index === 0 ? tr("lower it to sell on credit") : undefined}
                  >
                    <div className="row" style={{ gap: 6, flexWrap: "nowrap" }}>
                      <input
                        value={row.amount}
                        onChange={(e) => setPayment(row.key, { amount: e.target.value })}
                        inputMode="decimal"
                        aria-label={index === 0 ? tr("Amount received") : tr("Amount")}
                      />
                      {index > 0 && (
                        <button
                          type="button"
                          className="secondary"
                          aria-label={tr("Remove this payment")}
                          onClick={() => removePayment(row.key)}
                        >
                          ×
                        </button>
                      )}
                    </div>
                  </Field>
                </div>
              ))}
              {payments.length < 3 && (
                <button type="button" className="link split-payment" onClick={splitPayment}>
                  {tr("+ Split the payment (part cash, part Telebirr…)")}
                </button>
              )}
              <div className="grid">
                <Field label={tr("Customer")} hint={balance > 0 ? tr("required for credit") : tr("optional")}>
                  <select
                    value={customerId}
                    onChange={(e) => {
                      if (e.target.value === "__new__") {
                        setAddingCustomer(true);
                      } else {
                        setCustomerId(e.target.value);
                      }
                    }}
                    required={balance > 0}
                  >
                    <option value="">{walkIn ? customerName(walkIn.name) : tr("Walk-in customer")}</option>
                    {customers.filter((customer) => !customer.is_walk_in).map((customer) => (
                      <option key={customer.id} value={customer.id}>
                        {customer.name}
                        {customer.phone ? ` · ${customer.phone}` : ""}
                      </option>
                    ))}
                    {can("customer:manage") && <option value="__new__">{tr("+ New customer…")}</option>}
                  </select>
                </Field>
                {balance > 0 && (
                  <>
                    <Field label={tr("Payment due")} hint={tr("optional")}>
                      <select value={duePreset} onChange={(e) => setDuePreset(e.target.value)}>
                        {DUE_PRESETS.map((option) => (
                          <option key={option.value} value={option.value}>
                            {tr(option.label)}
                          </option>
                        ))}
                      </select>
                    </Field>
                    <Field label={tr("Agreement")} hint={tr("optional")}>
                      <input
                        value={creditNote}
                        onChange={(e) => setCreditNote(e.target.value)}
                        placeholder={tr("e.g. pays after delivery")}
                      />
                    </Field>
                  </>
                )}
              </div>

              {addingCustomer && (
                <QuickCustomer
                  onDone={(customer) => {
                    setAddingCustomer(false);
                    if (customer) {
                      setCustomers((all) =>
                        [...all, customer].sort((a, b) => a.name.localeCompare(b.name)),
                      );
                      setCustomerId(customer.id);
                    }
                  }}
                />
              )}

              <div className="grid" style={{ marginTop: 6 }}>
                <Stat
                  label={tr("Total")}
                  value={money(total, currency)}
                  note={tax > 0 ? `${tr("Tax")}: ${money(tax, currency)}` : undefined}
                />
                <Stat
                  label={balance > 0 ? tr("On credit") : tr("Change due")}
                  value={money(balance > 0 ? balance : change, currency)}
                  tone={balance > 0 ? "warn" : "muted"}
                  note={
                    balance <= 0
                      ? undefined
                      : duePreset
                        ? tr("A reminder is scheduled for staff. Nothing is sent to the customer.")
                        : tr("No due date: stays outstanding, never marked overdue.")
                  }
                />
              </div>

              <button type="submit" disabled={busy} style={{ marginTop: 10 }}>
                {busy ? tr("Recording…") : tr("Complete sale · {amount}", { amount: money(total, currency) })}
              </button>
            </div>
          )}
        </form>
        </div>
        {moneyWait}
      </>
    );
  }

  /** Name and phone are enough for a walk-in who wants credit (PRD 12). */
  function QuickCustomer({ onDone }: { onDone: (customer: Customer | null) => void }) {
    const [name, setName] = useState("");
    const [phone, setPhone] = useState("");
    const [error, setError] = useState<string | null>(null);
    const [busy, setBusy] = useState(false);

    async function save() {
      if (!name.trim()) return;
      setBusy(true);
      setError(null);
      try {
        const customer = await api.createCustomer({ name: name.trim(), phone: phone || undefined });
        onDone(customer);
      } catch (cause) {
        setError(describeError(cause, tr("Could not save the customer")));
      } finally {
        setBusy(false);
      }
    }

    return (
      <div className="card" style={{ marginTop: 0, marginBottom: 12 }}>
        <div className="card-title">{tr("New customer")}</div>
        <Alert>{error}</Alert>
        <div className="grid">
          <Field label={tr("Name")}>
            <input value={name} onChange={(e) => setName(e.target.value)} autoFocus />
          </Field>
          <Field label={tr("Phone")} hint={tr("optional")}>
            <input
              value={phone}
              onChange={(e) => setPhone(e.target.value)}
              inputMode="tel"
              placeholder="0911234567"
            />
          </Field>
        </div>
        <div className="row">
          <button type="button" disabled={busy || !name.trim()} onClick={() => void save()}>
            {busy ? tr("Saving…") : tr("Save customer")}
          </button>
          <button type="button" className="secondary" onClick={() => onDone(null)}>
            {tr("Cancel")}
          </button>
      </div>
    </div>
  );
}
