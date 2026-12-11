"use client";

/**
 * The cross-shop basket and checkout.
 *
 * Grouped by shop, because that is what happens when it is sent: each shop
 * receives only its own lines and prices them independently. Showing the
 * grouping here means the buyer is never surprised by getting several
 * separate quotations back.
 */

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";

import { ContactSellers, type SellerContact } from "@/components/ContactSellers";
import { MarketShell } from "@/components/Market";
import { ProductImage, Stepper } from "@/components/Storefront";
import { Alert, Empty, Field } from "@/components/ui";
import { money, unitLabel } from "@/lib/format";
import { describeError } from "@/lib/session";
import { marketApi, useMarketBasket, useMyMarketRequests } from "@/lib/market";
import { countOf, tr, trRich } from "@/lib/i18n";

export default function MarketBasketPage() {
  const basket = useMarketBasket();
  const { remember } = useMyMarketRequests();
  const router = useRouter();

  const [name, setName] = useState("");
  const [phone, setPhone] = useState("");
  const [email, setEmail] = useState("");
  const [company, setCompany] = useState("");
  const [delivery, setDelivery] = useState("");
  const [message, setMessage] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  /** Each shop's phone and Telegram, in the order the basket shows them. */
  async function sellerContacts(): Promise<SellerContact[]> {
    const found = await Promise.allSettled(basket.groups.map((group) => marketApi.shop(group.slug)));
    if (found.every((result) => result.status === "rejected")) throw new Error("no contacts");
    return basket.groups.map((group, index) => {
      const result = found[index];
      const shop = result.status === "fulfilled" ? result.value : null;
      return {
        name: shop?.name ?? group.name,
        phone: shop?.phone ?? null,
        telegram: shop?.telegram_username ?? null,
      };
    });
  }

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    setError(null);
    setBusy(true);
    try {
      const result = await marketApi.submitRequest({
        items: basket.lines.map((line) => ({
          variant_id: line.variantId,
          quantity: String(line.quantity),
        })),
        contact_name: name,
        contact_phone: phone,
        contact_email: email || undefined,
        company: company || undefined,
        delivery_location: delivery || undefined,
        message: message || undefined,
      });
      remember({
        reference: result.reference,
        token: result.token,
        shopCount: result.shop_count,
      });
      basket.clear();
      router.push(`/market/requests/${result.token}`);
    } catch (cause) {
      setError(describeError(cause));
    } finally {
      setBusy(false);
    }
  }

  if (!basket.loaded) {
    return (
      <MarketShell basketCount={0} shopCount={0} basketTotal={null} showBar={false}>
        <p className="muted">{tr("Loading your basket…")}</p>
      </MarketShell>
    );
  }

  if (basket.lines.length === 0) {
    return (
      <MarketShell basketCount={0} shopCount={0} basketTotal={null} showBar={false}>
        <Empty title={tr("Your basket is empty")}>
          <p className="muted">
            {trRich("{browse} and add what you need, from as many shops as you like.", {
              browse: <Link href="/market">{tr("Browse the marketplace")}</Link>,
            })}
          </p>
        </Empty>
      </MarketShell>
    );
  }

  return (
    <MarketShell
      basketCount={basket.count}
      shopCount={basket.shopCount}
      basketTotal={basket.total}
      showBar={false}
    >
      <h1>{tr("Your basket")}</h1>
      <p className="muted">
        {basket.shopCount === 1
          ? countOf(basket.count, "1 item from 1 shop.", "{count} items from 1 shop.")
          : tr("{count} items from {shops} shops.", { count: basket.count, shops: basket.shopCount })}{" "}
        {tr("Each shop below prices its own part and replies on its own.")}
      </p>

      {basket.groups.map((group) => (
        <section key={group.slug} className="basket-group">
          <header>
            <h2>{group.name}</h2>
            <span className="muted small">
              {countOf(group.lines.length, "1 item", "{count} items")}
              {group.total !== null ? ` · ${money(group.total)}` : ` · ${tr("prices on request")}`}
            </span>
          </header>
          <ul className="basket-lines">
            {group.lines.map((line) => (
              <li key={line.variantId} className="line">
                <ProductImage src={line.imageUrl} name={line.name} className="thumb small" />
                <div className="line-body">
                  <Link href={`/market/p/${line.productId}`} className="name">
                    {line.name}
                  </Link>
                  {line.variantName ? (
                    <span className="muted small"> · {line.variantName}</span>
                  ) : null}
                  <p className="muted small">
                    {line.price ? `${money(line.price)} / ${unitLabel(line.unit)}` : tr("Price on request")}
                  </p>
                  {/* Under the line rather than beside it: on a phone there is
                      no room for a picture, a name, a stepper and a button
                      across one row, and the name is what gets squeezed. */}
                  <div className="row" style={{ marginTop: 6 }}>
                    <Stepper
                      value={line.quantity}
                      onChange={(next) => basket.setQuantity(line.variantId, next)}
                    />
                    <button
                      type="button"
                      className="link"
                      onClick={() => basket.remove(line.variantId)}
                      aria-label={tr("Remove {product}", { product: line.name })}
                    >
                      {tr("Remove")}
                    </button>
                  </div>
                </div>
              </li>
            ))}
          </ul>
        </section>
      ))}

      {basket.total !== null ? (
        <p className="basket-total">
          {trRich("About {total} in all", { total: <strong>{money(basket.total)}</strong> })}
          <span className="muted small">
            {" "}
            — {tr("each shop confirms its own prices, which may differ.")}
          </span>
        </p>
      ) : (
        <p className="muted">
          {tr("Some shops do not show prices online. They will quote when they reply.")}
        </p>
      )}

      <ContactSellers sellers={basket.shopCount} load={sellerContacts} />

      <form className="checkout" onSubmit={submit}>
        <h2>{tr("Where should the shops reply?")}</h2>
        <p className="muted small">
          {tr("Your details go to each shop in this basket, so they can quote and reach you. Nothing is ordered and nothing is reserved.")}
        </p>

        <Field label={tr("Your name")}>
          <input value={name} onChange={(e) => setName(e.target.value)} required />
        </Field>
        <Field label={tr("Phone")} hint={tr("The shops will call or message you on this.")}>
          <input
            value={phone}
            onChange={(e) => setPhone(e.target.value)}
            inputMode="tel"
            required
          />
        </Field>
        <Field label={tr("Email")} hint={tr("Optional.")}>
          <input value={email} onChange={(e) => setEmail(e.target.value)} type="email" />
        </Field>
        <Field label={tr("Company")} hint={tr("Optional.")}>
          <input value={company} onChange={(e) => setCompany(e.target.value)} />
        </Field>
        <Field label={tr("Where to deliver")} hint={tr("Optional, but it helps them quote.")}>
          <input value={delivery} onChange={(e) => setDelivery(e.target.value)} />
        </Field>
        <Field label={tr("Anything else they should know")}>
          <textarea value={message} onChange={(e) => setMessage(e.target.value)} rows={3} />
        </Field>

        {error ? <Alert>{error}</Alert> : null}

        <div className="row">
          <button type="submit" disabled={busy}>
            {busy
              ? tr("Sending…")
              : countOf(basket.shopCount, "Ask 1 shop for prices", "Ask {count} shops for prices")}
          </button>
          <Link href="/market" className="btn secondary">
            {tr("Add more products")}
          </Link>
        </div>
        <p className="disclaimer">
          {tr("You will get one link that tracks every shop's reply. You can accept one shop's quotation and leave another's.")}
        </p>
      </form>
    </MarketShell>
  );
}
