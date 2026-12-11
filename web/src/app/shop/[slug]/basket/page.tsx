"use client";

/**
 * The basket and the checkout: the visitor's items become a numbered proforma
 * request the seller reviews. No payment online and no stock reserved (PRD 13).
 */

import Link from "next/link";
import { useRouter } from "next/navigation";
import { use, useEffect, useState } from "react";

import { ContactSellers } from "@/components/ContactSellers";
import { ProductImage, Stepper, StorefrontShell } from "@/components/Storefront";
import { Alert, Empty, Field } from "@/components/ui";
import { money, unitLabel } from "@/lib/format";
import { shopApi, useBasket, useMyRequests, type Shop } from "@/lib/storefront";
import { tr, trRich } from "@/lib/i18n";

export default function BasketPage({ params }: { params: Promise<{ slug: string }> }) {
  const { slug } = use(params);
  const router = useRouter();
  const [shop, setShop] = useState<Shop | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [form, setForm] = useState({
    contact_name: "",
    contact_phone: "",
    contact_email: "",
    company: "",
    delivery_location: "",
    message: "",
  });
  const basket = useBasket(slug);
  const requests = useMyRequests(slug);
  const currency = shop?.currency ?? "ETB";

  useEffect(() => {
    shopApi
      .shop(slug)
      .then(setShop)
      .catch((cause) => setError(cause instanceof Error ? cause.message : tr("Shop not found")));
    try {
      const saved = window.localStorage.getItem("estock.visitor");
      if (saved) setForm((prev) => ({ ...prev, ...(JSON.parse(saved) as Partial<typeof form>) }));
    } catch {
      // No remembered details; the form starts empty.
    }
  }, [slug]);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const result = await shopApi.requestProforma(slug, {
        items: basket.lines.map((line) => ({ variant_id: line.variantId, quantity: String(line.quantity) })),
        contact_name: form.contact_name,
        contact_phone: form.contact_phone,
        contact_email: form.contact_email || undefined,
        company: form.company || undefined,
        delivery_location: form.delivery_location || undefined,
        message: form.message || undefined,
      });
      try {
        const { contact_name, contact_phone, contact_email, company, delivery_location } = form;
        window.localStorage.setItem(
          "estock.visitor",
          JSON.stringify({ contact_name, contact_phone, contact_email, company, delivery_location }),
        );
      } catch {
        // Remembering the details is a convenience only.
      }
      requests.remember({ number: result.number, token: result.token });
      basket.clear();
      router.push(`/q/${result.token}?requested=1`);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : tr("Could not send your request"));
      setBusy(false);
    }
  }

  return (
    <StorefrontShell slug={slug} shop={shop} basketCount={basket.count} basketTotal={basket.total} showBar={false}>
      <h1 style={{ marginTop: 0 }}>{tr("Your basket")}</h1>
      <Alert>{error}</Alert>

      {basket.loaded && basket.lines.length === 0 ? (
        <Empty title={tr("Your basket is empty")}>
          <p>
            {trRich("{browse} and add what you need.", {
              browse: <Link href={`/shop/${slug}`}>{tr("Browse the products")}</Link>,
            })}
          </p>
        </Empty>
      ) : (
        <>
          <div className="card basket-lines">
            {basket.lines.map((line) => (
              <div key={line.variantId} className="line">
                <ProductImage src={line.imageUrl} name={line.name} className="thumb small" />
                <div>
                  <Link href={`/shop/${slug}/p/${line.productId}`} className="name">
                    {line.name}
                    {line.variantName ? ` — ${line.variantName}` : ""}
                  </Link>
                  <div className="muted" style={{ fontSize: "0.85rem" }}>
                    {line.price ? `${money(line.price, currency)} / ${unitLabel(line.unit)}` : tr("Price on request")}
                  </div>
                  <div className="row" style={{ marginTop: 6 }}>
                    <Stepper value={line.quantity} onChange={(q) => basket.setQuantity(line.variantId, q)} />
                    <button type="button" className="link" onClick={() => basket.remove(line.variantId)}>
                      {tr("Remove")}
                    </button>
                  </div>
                </div>
                <div className="num line-total">
                  {line.price ? money(Number(line.price) * line.quantity, currency) : "—"}
                </div>
              </div>
            ))}
            <div className="totals">
              <span className="muted">{tr("Estimated total, before delivery")}</span>
              <strong>{basket.total !== null ? money(basket.total, currency) : tr("On request")}</strong>
            </div>
            <p className="muted" style={{ fontSize: "0.85rem", margin: "8px 0 0" }}>
              {tr("The seller confirms prices, tax and delivery on the proforma. Nothing is paid or reserved yet.")}
            </p>
          </div>

          {shop && (
            <ContactSellers
              sellers={1}
              load={async () => [
                { name: shop.display_name, phone: shop.contact_phone, telegram: shop.telegram_username },
              ]}
            />
          )}

          <form className="card" onSubmit={submit}>
            <div className="card-title">{tr("Request a proforma")}</div>
            {shop?.checkout_note && <Alert kind="ok">{shop.checkout_note}</Alert>}
            <div className="grid">
              <Field label={tr("Your name")}>
                <input
                  value={form.contact_name}
                  onChange={(e) => setForm({ ...form, contact_name: e.target.value })}
                  required
                  autoComplete="name"
                />
              </Field>
              <Field label={tr("Phone")} hint={tr("the seller confirms by phone")}>
                <input
                  value={form.contact_phone}
                  onChange={(e) => setForm({ ...form, contact_phone: e.target.value })}
                  inputMode="tel"
                  autoComplete="tel"
                  required
                />
              </Field>
              <Field label={tr("Email")} hint={tr("optional, to receive the proforma")}>
                <input
                  type="email"
                  value={form.contact_email}
                  onChange={(e) => setForm({ ...form, contact_email: e.target.value })}
                  autoComplete="email"
                />
              </Field>
              <Field label={tr("Company")} hint={tr("optional")}>
                <input value={form.company} onChange={(e) => setForm({ ...form, company: e.target.value })} />
              </Field>
              <Field label={tr("Delivery location")} hint={tr("optional")}>
                <input
                  value={form.delivery_location}
                  onChange={(e) => setForm({ ...form, delivery_location: e.target.value })}
                  placeholder={tr("e.g. Bole, near Edna Mall")}
                />
              </Field>
            </div>
            <Field label={tr("Note to the seller")} hint={tr("optional")}>
              <textarea
                rows={2}
                value={form.message}
                onChange={(e) => setForm({ ...form, message: e.target.value })}
                placeholder={tr("Delivery day, packaging, anything else")}
              />
            </Field>
            <div className="row">
              <button type="submit" disabled={busy || basket.lines.length === 0}>
                {busy ? tr("Sending…") : tr("Request proforma")}
              </button>
              <Link href={`/shop/${slug}`} className="btn secondary">
                {tr("Add more products")}
              </Link>
            </div>
          </form>
        </>
      )}
    </StorefrontShell>
  );
}
