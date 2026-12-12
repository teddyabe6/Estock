"use client";

/**
 * The online shop from the seller's side: storefront settings, questions from
 * customers, and proformas — including the requests customers make from
 * their basket on the shop page (PRD 13, 14). Same catalogue and stock as the
 * counter; a request or proforma never touches stock until it is converted.
 */

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { Suspense, useCallback, useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { Alert, Badge, Drawer, Empty, Field, PageHead, Tabs, Toggle } from "@/components/ui";
import {
  api,
  download,
  type Enquiry,
  type PaymentSlipRow,
  type Product,
  type Quotation,
  type Store,
} from "@/lib/api";
import { currencySymbol, dateTime, money, shortDate, statusLabel } from "@/lib/format";
import { describeError, useSession } from "@/lib/session";
import { countOf, english, tr, trRich } from "@/lib/i18n";

type Tab = "storefront" | "enquiries" | "proformas";

export default function ShopPage() {
  return (
    <AppShell>
      <Suspense fallback={<p className="muted">{tr("Loading…")}</p>}>
        <Shop />
      </Suspense>
    </AppShell>
  );
}

function Shop() {
  const { can } = useSession();
  const params = useSearchParams();
  const initial = params.get("tab");
  const [tab, setTab] = useState<Tab>(
    initial === "enquiries" || initial === "proformas" ? initial : "storefront",
  );
  const [summary, setSummary] = useState<{ proforma_requests: number; new_enquiries: number } | null>(null);

  const refreshSummary = useCallback(() => {
    api.shopSummary().then(setSummary).catch(() => setSummary(null));
  }, []);

  useEffect(() => {
    refreshSummary();
  }, [refreshSummary]);

  const tabs = [
    { value: "storefront" as const, label: tr("Storefront"), show: true },
    {
      value: "enquiries" as const,
      label: summary?.new_enquiries
        ? tr("Questions ({count})", { count: summary.new_enquiries })
        : tr("Questions"),
      show: can("enquiry:view"),
    },
    {
      value: "proformas" as const,
      label: summary?.proforma_requests
        ? tr("Proformas ({count} new)", { count: summary.proforma_requests })
        : tr("Proformas"),
      show: can("quotation:view"),
    },
  ].filter((t) => t.show);

  return (
    <>
      <PageHead title={tr("Online shop")} subtitle={tr("The same products and stock as the counter")} />
      <Tabs value={tab} options={tabs} onChange={setTab} />
      {tab === "storefront" && <Storefront />}
      {tab === "enquiries" && (
        <Enquiries openId={params.get("open")} onQuote={() => setTab("proformas")} onChanged={refreshSummary} />
      )}
      {tab === "proformas" && <Proformas openId={params.get("open")} onChanged={refreshSummary} />}
    </>
  );
}

// --------------------------------------------------------------------------- //
// Storefront settings and publishing
// --------------------------------------------------------------------------- //

function Storefront() {
  const { session, can, canWrite } = useSession();
  const currency = session?.currency ?? "ETB";
  const [store, setStore] = useState<Store | null>(null);
  const [products, setProducts] = useState<Product[]>([]);
  const [form, setForm] = useState<Record<string, string>>({});
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);
  const [busy, setBusy] = useState(false);

  const load = useCallback(async () => {
    try {
      const [s, page] = await Promise.all([api.store(), api.products({ limit: 200 })]);
      setStore(s);
      setProducts(page.items);
      setForm({
        display_name: s.display_name,
        tagline: s.tagline ?? "",
        about: s.about ?? "",
        contact_phone: s.contact_phone ?? "",
        contact_email: s.contact_email ?? "",
        telegram_username: s.telegram_username ?? "",
        address: s.address ?? "",
        checkout_note: s.checkout_note ?? "",
        default_terms: s.default_terms ?? "",
      });
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not load the shop")));
    }
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  async function save(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setSaved(false);
    try {
      const updated = await api.updateStore({
        ...form,
        tagline: form.tagline || null,
        about: form.about || null,
        contact_phone: form.contact_phone || null,
        contact_email: form.contact_email || null,
        telegram_username: form.telegram_username || null,
        address: form.address || null,
        checkout_note: form.checkout_note || null,
        default_terms: form.default_terms || null,
      });
      setStore(updated);
      // "@name" or a t.me link is kept as the bare name; show what was kept.
      setForm((prev) => ({ ...prev, telegram_username: updated.telegram_username ?? "" }));
      setSaved(true);
    } catch (cause) {
      setError(describeError(cause, tr("Could not save")));
    } finally {
      setBusy(false);
    }
  }

  async function setFlag(
    key: "is_published" | "show_prices" | "list_on_marketplace",
    value: boolean,
  ) {
    try {
      const updated = await api.updateStore({ [key]: value });
      setStore(updated);
      // Joining the marketplace lists what the shop already publishes, so the
      // rows under this switch are stale the moment it is flipped.
      if (key === "list_on_marketplace" && value) {
        const page = await api.products({ limit: 200 });
        setProducts(page.items);
      }
    } catch (cause) {
      setError(describeError(cause, tr("Could not save")));
    }
  }

  async function togglePublish(product: Product) {
    try {
      const updated = await api.publishProduct(product.id, !product.is_published);
      setProducts((all) => all.map((p) => (p.id === product.id ? updated : p)));
    } catch (cause) {
      setError(describeError(cause, tr("Could not change availability")));
    }
  }

  async function listPublished() {
    try {
      await api.listPublishedOnMarketplace();
      const page = await api.products({ limit: 200 });
      setProducts(page.items);
    } catch (cause) {
      setError(describeError(cause, tr("Could not list your products")));
    }
  }

  async function toggleMarketplace(product: Product) {
    try {
      const updated = await api.listProductOnMarketplace(product.id, !product.on_marketplace);
      setProducts((all) => all.map((p) => (p.id === product.id ? updated : p)));
    } catch (cause) {
      setError(describeError(cause, tr("Could not change the marketplace listing")));
    }
  }

  const manage = canWrite && can("shop:manage");
  const published = products.filter((p) => p.is_published);
  const unlisted = published.filter((p) => !p.on_marketplace);
  const withoutPhoto = published.filter((p) => !p.image_url).length;

  return (
    <>
      <Alert>{error}</Alert>
      {store && (
        <div className="card">
          <div className="row" style={{ justifyContent: "space-between" }}>
            <div>
              <div className="card-title" style={{ marginBottom: 2 }}>
                {store.is_published ? tr("Your shop is live") : tr("Your shop is not published yet")}
              </div>
              {store.public_url && (
                <a href={store.public_url} target="_blank" rel="noreferrer">
                  {store.public_url}
                </a>
              )}
            </div>
            {manage && (
              <button type="button" className={store.is_published ? "secondary" : undefined} onClick={() => void setFlag("is_published", !store.is_published)}>
                {store.is_published ? tr("Take the shop offline") : tr("Publish the shop")}
              </button>
            )}
          </div>
          <p className="muted" style={{ fontSize: "0.9rem", marginBottom: 0 }}>
            {tr("Customers browse by category, fill a basket and request a proforma. You review the prices and send it; nothing is reserved or sold until you convert it.")}
          </p>
          {manage && (
            <Toggle
              label={tr("Show prices to visitors")}
              hint={tr("off means visitors see 'ask for a price' and your proforma request arrives unpriced for them")}
              checked={store.show_prices}
              onChange={(v) => void setFlag("show_prices", v)}
            />
          )}
          {manage && (
            <Toggle
              label={tr("List on the central marketplace")}
              hint={tr("your products appear alongside other shops', where a buyer can put several shops in one basket and ask you all for prices; switching it on lists everything you have already published, and anything you publish afterwards")}
              checked={store.list_on_marketplace}
              onChange={(v) => void setFlag("list_on_marketplace", v)}
            />
          )}
          {manage && store.list_on_marketplace && unlisted.length > 0 && (
            <div className="alert warn" role="status">
              {/* The switch lists a catalogue as it is turned on, but a shop
                  that joined before it had one never gets that moment — and a
                  seller looking at a marketplace with none of their products
                  in it has nothing on the screen telling them why. */}
              {countOf(
                unlisted.length,
                "1 published product is not on the marketplace yet.",
                "{count} published products are not on the marketplace yet.",
              )}{" "}
              <button type="button" className="link" onClick={() => void listPublished()}>
                {unlisted.length === 1 ? tr("List it") : tr("List them")}
              </button>
            </div>
          )}
          {store.marketplace_url && (
            <p className="muted" style={{ fontSize: "0.9rem", marginBottom: 0 }}>
              {tr("Your listing:")}{" "}
              <a href={store.marketplace_url} target="_blank" rel="noreferrer">
                {store.marketplace_url}
              </a>
            </p>
          )}
        </div>
      )}

      {store && manage && (
        <form className="card" onSubmit={save}>
          <div className="card-title">{tr("Shop details")}</div>
          {saved && <Alert kind="ok">{tr("Saved.")}</Alert>}
          <div className="grid">
            <Field label={tr("Shop name")}>
              <input value={form.display_name ?? ""} onChange={(e) => setForm({ ...form, display_name: e.target.value })} required />
            </Field>
            <Field label={tr("Tagline")} hint={tr("optional")}>
              <input value={form.tagline ?? ""} onChange={(e) => setForm({ ...form, tagline: e.target.value })} />
            </Field>
            <Field label={tr("Phone")}>
              <input value={form.contact_phone ?? ""} onChange={(e) => setForm({ ...form, contact_phone: e.target.value })} inputMode="tel" />
            </Field>
            <Field label={tr("Email")} hint={tr("optional")}>
              <input type="email" value={form.contact_email ?? ""} onChange={(e) => setForm({ ...form, contact_email: e.target.value })} />
            </Field>
            <Field
              label={tr("Telegram username")}
              hint={tr("optional")}
              help={tr("Set this so buyers can contact you on Telegram. It shows on your shop page and in their basket.")}
            >
              <input
                value={form.telegram_username ?? ""}
                onChange={(e) => setForm({ ...form, telegram_username: e.target.value })}
                placeholder="@merkato_shop"
                autoCapitalize="none"
                autoCorrect="off"
                spellCheck={false}
              />
            </Field>
            <Field label={tr("Address")} hint={tr("optional")}>
              <input value={form.address ?? ""} onChange={(e) => setForm({ ...form, address: e.target.value })} />
            </Field>
          </div>
          <Field label={tr("About")} hint={tr("optional")}>
            <textarea rows={3} value={form.about ?? ""} onChange={(e) => setForm({ ...form, about: e.target.value })} />
          </Field>
          <Field label={tr("Shown at checkout")} hint={tr("how you confirm, delivery areas, pickup")}>
            <textarea
              rows={2}
              value={form.checkout_note ?? ""}
              onChange={(e) => setForm({ ...form, checkout_note: e.target.value })}
              placeholder={tr("e.g. We confirm prices and delivery by phone within one working day.")}
            />
          </Field>
          <Field label={tr("Terms on every requested proforma")} hint={tr("optional")}>
            <textarea
              rows={2}
              value={form.default_terms ?? ""}
              onChange={(e) => setForm({ ...form, default_terms: e.target.value })}
              placeholder={tr("e.g. Prices valid for 14 days. 50% advance before delivery.")}
            />
          </Field>
          <button type="submit" disabled={busy}>
            {busy ? tr("Saving…") : tr("Save shop details")}
          </button>
        </form>
      )}

      <div className="card">
        <div className="card-title">
          {tr("Published products ({published} of {count})", { published: published.length, count: products.length })}
        </div>
        <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
          {tr("Online, a product shows the same stock as at the counter. Tick it to show it.")}
          {withoutPhoto > 0 && (
            <>
              {" "}
              {withoutPhoto === 1
                ? trRich("1 published product has no photo yet. Add one from {products}.", {
                    products: <Link href="/products">{tr("Products")}</Link>,
                  })
                : trRich("{count} published products have no photo yet. Add them from {products}.", {
                    count: withoutPhoto,
                    products: <Link href="/products">{tr("Products")}</Link>,
                  })}
            </>
          )}
        </p>
        {products.length === 0 ? (
          <Empty title={tr("No products yet")}>
            <p>
              {trRich("{add} first, then publish the ones to show online.", {
                add: <Link href="/products">{tr("Add products")}</Link>,
              })}
            </p>
          </Empty>
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th data-fold="title">{tr("Product")}</th>
                  <th className="num" data-fold="amount">{tr("Price")}</th>
                  <th data-fold="status">{tr("Online")}</th>
                  {manage && <th data-fold="actions" />}
                </tr>
              </thead>
              <tbody>
                {products.map((product) => (
                  <tr key={product.id}>
                    <td>
                      {product.name}
                      {product.track_stock && Number(product.quantity_on_hand ?? 0) <= 0 && (
                        <>
                          {" "}
                          <span className="badge warn">{tr("out of stock")}</span>
                        </>
                      )}
                    </td>
                    <td className="num">{money(product.variants[0]?.selling_price, currency)}</td>
                    <td>
                      <Badge status={product.is_published ? "ok" : "muted"} label={statusLabel(product.is_published ? "published" : "hidden")} />
                      {store?.list_on_marketplace && (
                        <Badge
                          status={product.on_marketplace ? "ok" : "muted"}
                          label={product.on_marketplace ? tr("on marketplace") : tr("not listed")}
                        />
                      )}
                    </td>
                    {manage && (
                      <td className="num">
                        <button
                          type="button"
                          className="link"
                          title={
                            store?.list_on_marketplace && !product.is_published
                              ? tr("Puts it on your shop page and on the marketplace")
                              : undefined
                          }
                          onClick={() => void togglePublish(product)}
                        >
                          {product.is_published ? tr("Hide") : tr("Publish")}
                        </button>
                        {store?.list_on_marketplace && (
                          <>
                            <span className="muted sep"> · </span>
                            <button
                              type="button"
                              className="link"
                              onClick={() => void toggleMarketplace(product)}
                            >
                              {product.on_marketplace ? tr("Unlist") : tr("List")}
                            </button>
                          </>
                        )}
                      </td>
                    )}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </>
  );
}

// --------------------------------------------------------------------------- //
// Enquiries
// --------------------------------------------------------------------------- //

function Enquiries({
  openId,
  onQuote,
  onChanged,
}: {
  openId: string | null;
  onQuote: () => void;
  onChanged: () => void;
}) {
  const { can, canWrite } = useSession();
  const [items, setItems] = useState<Enquiry[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [selected, setSelected] = useState<string | null>(openId);

  const load = useCallback(async () => {
    try {
      setItems((await api.enquiries({ limit: 100 })).items);
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not load enquiries")));
    }
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  async function setStatus(enquiry: Enquiry, status: string) {
    try {
      const updated = await api.updateEnquiry(enquiry.id, status);
      setItems((all) => all.map((e) => (e.id === enquiry.id ? updated : e)));
      onChanged();
    } catch (cause) {
      setError(describeError(cause, tr("Could not update the enquiry")));
    }
  }

  const open = items.find((e) => e.id === selected) ?? null;
  const manage = canWrite && can("enquiry:manage");

  return (
    <>
      <Alert>{error}</Alert>
      <div className="card">
        {items.length === 0 ? (
          <Empty title={tr("No questions yet")}>
            <p>{tr("Customers can ask about a product from your shop page. Basket requests appear under Proformas.")}</p>
          </Empty>
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th data-fold="meta">{tr("When")}</th>
                  <th data-fold="title">{tr("From|sender")}</th>
                  <th data-fold="body">{tr("Message")}</th>
                  <th data-fold="status">{tr("Status")}</th>
                </tr>
              </thead>
              <tbody>
                {items.map((enquiry) => (
                  <tr key={enquiry.id}>
                    <td className="muted nowrap">{dateTime(enquiry.created_at)}</td>
                    <td>
                      <button type="button" className="link row-link" onClick={() => setSelected(enquiry.id)}>
                        {enquiry.contact_name}
                      </button>
                      <div className="muted" style={{ fontSize: "0.82rem" }}>
                        {enquiry.contact_phone}
                        {enquiry.wants_proforma ? tr(" · wants a proforma") : ""}
                      </div>
                    </td>
                    <td className="muted" data-fold-as={enquiry.message ? undefined : "hide"}>
                      {enquiry.message ?? "—"}
                    </td>
                    <td className="nowrap">
                      <Badge status={enquiry.status} />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
      {open && (
        <Drawer title={`${open.reference} · ${open.contact_name}`} onClose={() => setSelected(null)}>
          <p>
            <strong>{open.contact_name}</strong> · {open.contact_phone}
            {open.contact_email ? ` · ${open.contact_email}` : ""}
            {open.company ? ` · ${open.company}` : ""}
          </p>
          {open.delivery_location && (
            <p className="muted">{tr("Delivery: {place}", { place: open.delivery_location })}</p>
          )}
          {open.message && <p>{open.message}</p>}
          {open.items.length > 0 && (
            <ul>
              {open.items.map((item, index) => (
                <li key={index}>
                  {item.name ?? item.product_id} × {item.quantity ?? "1"}
                </li>
              ))}
            </ul>
          )}
          <p className="muted" style={{ fontSize: "0.85rem" }}>
            {open.contact_email
              ? tr("A question keeps no stock aside. Reply by phone or email, or prepare a proforma.")
              : tr("A question keeps no stock aside. Reply by phone, or prepare a proforma.")}
          </p>
          {manage && (
            <div className="row">
              {open.status === "new" && (
                <button type="button" className="secondary" onClick={() => void setStatus(open, "in_review")}>
                  {tr("Mark in review")}
                </button>
              )}
              {can("quotation:manage") && (
                <button
                  type="button"
                  onClick={() => {
                    void setStatus(open, "quoted");
                    onQuote();
                  }}
                >
                  {tr("Prepare a proforma")}
                </button>
              )}
              {open.status !== "closed" && (
                <button type="button" className="secondary" onClick={() => void setStatus(open, "closed")}>
                  {tr("Close")}
                </button>
              )}
            </div>
          )}
        </Drawer>
      )}
    </>
  );
}

// --------------------------------------------------------------------------- //
// Proformas
// --------------------------------------------------------------------------- //

type Filter = "all" | "requested" | "sent" | "accepted" | "converted" | "closed";

const FILTERS: Array<{ value: Filter; label: string }> = [
  { value: "requested", label: english("New requests") },
  { value: "sent", label: english("Sent") },
  { value: "accepted", label: english("Accepted") },
  { value: "converted", label: english("Sold|proformas") },
  { value: "closed", label: english("Declined, expired, cancelled") },
  { value: "all", label: english("All") },
];

function matches(filter: Filter, status: string): boolean {
  switch (filter) {
    case "all":
      return true;
    case "closed":
      return status === "declined" || status === "expired" || status === "cancelled";
    case "sent":
      return status === "sent" || status === "draft";
    default:
      return status === filter;
  }
}

function Proformas({ openId, onChanged }: { openId: string | null; onChanged: () => void }) {
  const { session, can, canWrite } = useSession();
  const currency = session?.currency ?? "ETB";
  const [items, setItems] = useState<Quotation[] | null>(null);
  const [filter, setFilter] = useState<Filter>("all");
  const [error, setError] = useState<string | null>(null);
  const [creating, setCreating] = useState(false);
  const [selectedId, setSelectedId] = useState<string | null>(openId);
  const [notice, setNotice] = useState<string | null>(null);

  const load = useCallback(async () => {
    try {
      const page = await api.quotations({ limit: 200 });
      setItems(page.items);
      setError(null);
      if (page.items.some((q) => q.status === "requested") && filter === "all" && !openId) {
        setFilter("requested");
      }
    } catch (cause) {
      setError(describeError(cause, tr("Could not load proformas")));
    }
    // The filter should settle on first load only.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [openId]);

  useEffect(() => {
    void load();
  }, [load]);

  function replace(updated: Quotation) {
    setItems((all) => (all ? all.map((q) => (q.id === updated.id ? updated : q)) : all));
    onChanged();
  }

  const manage = canWrite && can("quotation:manage");
  const selected = items?.find((q) => q.id === selectedId) ?? null;
  const shown = (items ?? []).filter((q) => matches(filter, q.status));
  const counts = (items ?? []).reduce<Record<string, number>>((acc, q) => {
    acc[q.status] = (acc[q.status] ?? 0) + 1;
    return acc;
  }, {});

  return (
    <>
      <Alert>{error}</Alert>
      {notice && <Alert kind="ok">{notice}</Alert>}
      <div className="row" style={{ justifyContent: "space-between", marginBottom: 10 }}>
        <div className="chips" style={{ marginBottom: 0, paddingBottom: 0 }}>
          {FILTERS.map((option) => (
            <button
              key={option.value}
              type="button"
              className={`chip${filter === option.value ? " is-active" : ""}`}
              onClick={() => setFilter(option.value)}
            >
              {tr(option.label)}
              {option.value === "requested" && counts.requested ? ` (${counts.requested})` : ""}
            </button>
          ))}
        </div>
        {manage && !creating && (
          <button type="button" onClick={() => setCreating(true)}>
            {tr("New proforma")}
          </button>
        )}
      </div>
      {creating && (
        <NewProforma
          onDone={(created) => {
            setCreating(false);
            if (created) {
              void load();
              setSelectedId(created.id);
            }
          }}
        />
      )}
      <div className="card">
        <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
          {tr("A proforma is a numbered quotation. Requests from your shop page arrive priced from your catalogue; review, then send. It is not a sale, a payment or a stock deduction until you convert it.")}
        </p>
        {items === null ? (
          <p className="muted">{tr("Loading…")}</p>
        ) : shown.length === 0 ? (
          <Empty title={filter === "all" ? tr("No proformas yet") : tr("Nothing here")} />
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th data-fold="meta">{tr("Number")}</th>
                  <th data-fold="title">{tr("Customer")}</th>
                  <th data-fold="meta">{tr("When")}</th>
                  <th className="num" data-fold="amount">
                    {tr("Total ({currency})", { currency: currencySymbol(currency) })}
                  </th>
                  <th data-fold="status">{tr("Status")}</th>
                </tr>
              </thead>
              <tbody>
                {shown.map((q) => (
                  <tr key={q.id}>
                    <td className="nowrap">
                      <button type="button" className="link row-link" onClick={() => setSelectedId(q.id)}>
                        {q.number}
                      </button>
                      {q.source === "storefront" && (
                        <>
                          {" "}
                          <span className="badge">{tr("online")}</span>
                        </>
                      )}
                      {q.source === "marketplace" && (
                        <>
                          {" "}
                          <span className="badge warn">{tr("marketplace")}</span>
                        </>
                      )}
                    </td>
                    <td>
                      {q.customer_company || q.customer_name}
                      {q.customer_message && (
                        <div className="muted" style={{ fontSize: "0.82rem" }}>
                          “{q.customer_message}”
                        </div>
                      )}
                    </td>
                    <td className="muted nowrap">{q.created_at ? dateTime(q.created_at) : shortDate(q.issued_on)}</td>
                    <td className="num">{money(q.total_amount, currency)}</td>
                    <td className="nowrap">
                      <Badge status={q.status} label={q.status === "requested" ? tr("new request") : undefined} />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
      {selected && (
        <ProformaDrawer
          quotation={selected}
          manage={manage}
          currency={currency}
          onClose={() => setSelectedId(null)}
          onChanged={replace}
          onConverted={(text) => {
            setNotice(text);
            setSelectedId(null);
            void load();
          }}
        />
      )}
    </>
  );
}

type EditableLine = { key: string; variantId: string | null; description: string; quantity: string; unitPrice: string; discount: string };

function toEditable(quotation: Quotation): EditableLine[] {
  return quotation.lines.map((line) => ({
    key: line.id,
    variantId: line.variant_id,
    description: line.description,
    quantity: line.quantity,
    unitPrice: line.unit_price,
    discount: Number(line.discount_amount) > 0 ? line.discount_amount : "",
  }));
}

function ProformaDrawer({
  quotation,
  manage,
  currency,
  onClose,
  onChanged,
  onConverted,
}: {
  quotation: Quotation;
  manage: boolean;
  currency: string;
  onClose: () => void;
  onChanged: (updated: Quotation) => void;
  onConverted: (notice: string) => void;
}) {
  const [editing, setEditing] = useState(false);
  const [lines, setLines] = useState<EditableLine[]>(() => toEditable(quotation));
  const [delivery, setDelivery] = useState(quotation.delivery_charge);
  const [validityDays, setValidityDays] = useState("14");
  const [terms, setTerms] = useState(quotation.terms ?? "");
  const [note, setNote] = useState(quotation.note ?? "");
  const [search, setSearch] = useState("");
  const [results, setResults] = useState<Product[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [copied, setCopied] = useState(false);

  useEffect(() => {
    setLines(toEditable(quotation));
    setDelivery(quotation.delivery_charge);
    setTerms(quotation.terms ?? "");
    setNote(quotation.note ?? "");
    setEditing(false);
  }, [quotation]);

  useEffect(() => {
    setResults([]);
    if (!search.trim()) return;
    let stale = false;
    const timer = setTimeout(() => {
      api
        .products({ q: search, limit: 8 })
        .then((page) => {
          if (!stale) setResults(page.items);
        })
        .catch(() => setResults([]));
    }, 200);
    return () => {
      stale = true;
      clearTimeout(timer);
    };
  }, [search]);

  const estimated =
    lines.reduce((sum, l) => sum + Math.max(Number(l.quantity || 0) * Number(l.unitPrice || 0) - Number(l.discount || 0), 0), 0) +
    Number(delivery || 0);

  async function run<T>(work: () => Promise<T>, fallback: string): Promise<T | null> {
    setBusy(true);
    setError(null);
    try {
      return await work();
    } catch (cause) {
      setError(describeError(cause, fallback));
      return null;
    } finally {
      setBusy(false);
    }
  }

  async function save(): Promise<Quotation | null> {
    const updated = await run(
      () =>
        api.updateQuotation(quotation.id, {
          lines: lines.map((l) => ({
            variant_id: l.variantId ?? undefined,
            description: l.variantId ? undefined : l.description,
            quantity: l.quantity,
            unit_price: l.unitPrice === "" ? undefined : l.unitPrice,
            discount_amount: l.discount === "" ? undefined : l.discount,
          })),
          delivery_charge: delivery || "0",
          validity_days: Number(validityDays) || 14,
          terms: terms || null,
          note: note || null,
        }),
      tr("Could not save the proforma"),
    );
    if (updated) {
      onChanged(updated);
      setEditing(false);
    }
    return updated;
  }

  async function send() {
    if (editing) {
      const saved = await save();
      if (!saved) return;
    }
    const sent = await run(() => api.sendQuotation(quotation.id), tr("Could not send"));
    if (sent) onChanged(sent);
  }

  async function cancel() {
    const reason = window.prompt(
      tr("Cancel {number}? The customer's link will stop working. Why? (optional)", { number: quotation.number }),
    );
    if (reason === null) return;
    const cancelled = await run(() => api.cancelQuotation(quotation.id, reason), tr("Could not cancel"));
    if (cancelled) onChanged(cancelled);
  }

  async function convert() {
    if (!window.confirm(tr("Record a sale for {number}? Stock goes down and the sale is recorded.", { number: quotation.number }))) return;
    const result = await run(() => api.convertQuotation(quotation.id, { payments: [] }), tr("Could not turn it into a sale"));
    if (result) {
      onConverted(
        tr("Sale {sale} recorded from {number}.", { sale: result.sale.number, number: quotation.number }) +
          (result.warnings.length ? ` ${result.warnings.join(" ")}` : ""),
      );
    }
  }

  function copyLink() {
    if (!quotation.share?.url) return;
    void navigator.clipboard?.writeText(quotation.share.url);
    setCopied(true);
  }

  const isRequest = quotation.status === "requested";
  const canEdit = manage && quotation.can_edit;
  const canSend = manage && quotation.can_edit;
  const canConvert = manage && quotation.status !== "converted" && quotation.status !== "cancelled";
  const canCancel = manage && quotation.status !== "converted" && quotation.status !== "cancelled";

  return (
    <Drawer title={quotation.number} onClose={onClose}>
      <Alert>{error}</Alert>
      <p>
        <strong>{quotation.customer_company || quotation.customer_name}</strong>
        {quotation.customer_phone ? ` · ${quotation.customer_phone}` : ""}
        {quotation.customer_email ? ` · ${quotation.customer_email}` : ""} ·{" "}
        <Badge status={quotation.status} label={isRequest ? tr("new request") : undefined} />
        {quotation.source === "storefront" && (
          <>
            {" "}
            <span className="badge">{tr("from your online shop")}</span>
          </>
        )}
        {quotation.source === "marketplace" && (
          <>
            {" "}
            <span className="badge warn">{tr("from the marketplace")}</span>
          </>
        )}
      </p>
      {quotation.source === "marketplace" && (
        <p className="muted" style={{ fontSize: "0.9rem" }}>
          {tr("The buyer asked several shops for this basket at once. Each replies separately, and they can take one shop's price and leave another's.")}
        </p>
      )}
      {quotation.delivery_location && (
        <p className="muted">{tr("Deliver to: {place}", { place: quotation.delivery_location })}</p>
      )}
      {quotation.customer_message && (
        <p>
          <span className="muted">{tr("Customer's note:")}</span> “{quotation.customer_message}”
        </p>
      )}
      {isRequest && (
        <Alert kind="ok">
          {tr("Check the prices and add a delivery charge if needed, then send. The customer already has the link and will see the priced proforma there.")}
        </Alert>
      )}

      {editing ? (
        <div className="card">
          <div className="card-title">{tr("Items")}</div>
          {lines.map((line) => (
            <div key={line.key} className="row" style={{ marginBottom: 8 }}>
              <span style={{ flex: 1, minWidth: 140 }}>{line.description}</span>
              <input
                style={{ width: 80, textAlign: "right" }}
                inputMode="decimal"
                aria-label={tr("Quantity")}
                value={line.quantity}
                onChange={(e) => setLines((all) => all.map((l) => (l.key === line.key ? { ...l, quantity: e.target.value } : l)))}
              />
              <input
                style={{ width: 110, textAlign: "right" }}
                inputMode="decimal"
                aria-label={tr("Unit price")}
                placeholder={tr("Unit price")}
                value={line.unitPrice}
                onChange={(e) => setLines((all) => all.map((l) => (l.key === line.key ? { ...l, unitPrice: e.target.value } : l)))}
              />
              <input
                style={{ width: 90, textAlign: "right" }}
                inputMode="decimal"
                aria-label={tr("Discount")}
                placeholder={tr("Discount")}
                value={line.discount}
                onChange={(e) => setLines((all) => all.map((l) => (l.key === line.key ? { ...l, discount: e.target.value } : l)))}
              />
              <button type="button" className="link" onClick={() => setLines((all) => all.filter((l) => l.key !== line.key))}>
                {tr("Remove")}
              </button>
            </div>
          ))}
          <Field label={tr("Add a product")}>
            <input value={search} onChange={(e) => setSearch(e.target.value)} placeholder={tr("Start typing…")} />
          </Field>
          {results.length > 0 && (
            <div className="table-wrap" style={{ marginBottom: 10 }}>
              <table>
                <tbody>
                  {results.map((p) => (
                    <tr key={p.id}>
                      <td>{p.name}</td>
                      <td className="num">{money(p.variants[0]?.selling_price, currency)}</td>
                      <td className="num">
                        <button
                          type="button"
                          className="secondary"
                          onClick={() => {
                            const v = p.variants[0];
                            if (v && !lines.some((l) => l.variantId === v.id)) {
                              setLines((all) => [
                                ...all,
                                { key: v.id, variantId: v.id, description: p.name, quantity: "1", unitPrice: v.selling_price ?? "", discount: "" },
                              ]);
                            }
                            setSearch("");
                            setResults([]);
                          }}
                        >
                          {tr("Add")}
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
          <div className="grid">
            <Field label={tr("Delivery charge")}>
              <input value={delivery} onChange={(e) => setDelivery(e.target.value)} inputMode="decimal" />
            </Field>
            <Field label={tr("Valid for (days)")}>
              <input value={validityDays} onChange={(e) => setValidityDays(e.target.value)} inputMode="numeric" />
            </Field>
          </div>
          <Field label={tr("Note to the customer")} hint={tr("optional, shown on the proforma")}>
            <textarea rows={2} value={note} onChange={(e) => setNote(e.target.value)} />
          </Field>
          <Field label={tr("Terms")} hint={tr("optional")}>
            <textarea rows={2} value={terms} onChange={(e) => setTerms(e.target.value)} />
          </Field>
          <div className="row">
            <button type="button" disabled={busy || lines.length === 0} onClick={() => void save()}>
              {busy ? tr("Saving…") : tr("Save · {amount}", { amount: money(estimated, currency) })}
            </button>
            <button type="button" className="secondary" disabled={busy} onClick={() => setEditing(false)}>
              {tr("Cancel")}
            </button>
          </div>
        </div>
      ) : (
        <>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th data-fold="title">{tr("Item")}</th>
                  <th className="num" data-fold="fact">{tr("Qty")}</th>
                  <th className="num" data-fold="fact">{tr("Unit")}</th>
                  <th className="num" data-fold="amount">{tr("Total")}</th>
                </tr>
              </thead>
              <tbody>
                {quotation.lines.map((line) => (
                  <tr key={line.id}>
                    <td>{line.description}</td>
                    <td className="num">{Number(line.quantity).toLocaleString()}</td>
                    <td className="num">{money(line.unit_price, currency)}</td>
                    <td className="num">{money(line.line_total, currency)}</td>
                  </tr>
                ))}
              </tbody>
              <tfoot>
                {Number(quotation.discount_total) > 0 && (
                  <tr>
                    <td colSpan={3} className="num muted">{tr("Discount")}</td>
                    <td className="num">−{money(quotation.discount_total, currency)}</td>
                  </tr>
                )}
                {Number(quotation.tax_total) > 0 && (
                  <tr>
                    <td colSpan={3} className="num muted">{tr("Tax")}</td>
                    <td className="num">{money(quotation.tax_total, currency)}</td>
                  </tr>
                )}
                {Number(quotation.delivery_charge) > 0 && (
                  <tr>
                    <td colSpan={3} className="num muted">{tr("Delivery|charge")}</td>
                    <td className="num">{money(quotation.delivery_charge, currency)}</td>
                  </tr>
                )}
                <tr>
                  <td colSpan={3} className="num"><strong>{tr("Total")}</strong></td>
                  <td className="num"><strong>{money(quotation.total_amount, currency)}</strong></td>
                </tr>
              </tfoot>
            </table>
          </div>
          <p className="muted" style={{ fontSize: "0.85rem" }}>
            {quotation.valid_until ? `${tr("Valid until {date}.", { date: shortDate(quotation.valid_until) })} ` : ""}
            {quotation.terms ? quotation.terms : ""}
          </p>
          {canEdit && (
            <p>
              <button type="button" className="secondary" onClick={() => setEditing(true)}>
                {isRequest ? tr("Adjust prices or items") : tr("Edit")}
              </button>
            </p>
          )}
        </>
      )}

      {!editing && <PaymentSlips quotationId={quotation.id} currency={currency} manage={manage} />}

      {!editing && (
        <div className="row" style={{ marginTop: 6 }}>
          {canSend && (
            <button type="button" disabled={busy} onClick={() => void send()}>
              {isRequest ? tr("Confirm and send proforma") : quotation.status === "sent" ? tr("Send again") : tr("Send and get a share link")}
            </button>
          )}
          {canConvert && !isRequest && (
            <button type="button" className="secondary" disabled={busy} onClick={() => void convert()}>
              {tr("Convert to a sale")}
            </button>
          )}
          {canCancel && (
            <button type="button" className="link" disabled={busy} onClick={() => void cancel()}>
              {tr("Cancel proforma")}
            </button>
          )}
        </div>
      )}

      {quotation.share?.url && (
        <div className="card">
          <div className="card-title">{isRequest ? tr("The customer's tracking link") : tr("Share")}</div>
          <p style={{ wordBreak: "break-all" }}>
            <a href={quotation.share.url} target="_blank" rel="noreferrer">
              {quotation.share.url}
            </a>
          </p>
          <div className="row">
            <button type="button" className="secondary" onClick={copyLink}>
              {copied ? tr("Copied") : tr("Copy link")}
            </button>
            {quotation.share.telegram && (
              <a href={quotation.share.telegram} target="_blank" rel="noreferrer" className="btn secondary">
                {tr("Share on Telegram")}
              </a>
            )}
            {quotation.share.mailto && (
              <a href={quotation.share.mailto} className="btn secondary">
                {tr("Send by email")}
              </a>
            )}
          </div>
          <p className="muted" style={{ fontSize: "0.85rem", marginBottom: 0 }}>
            {isRequest
              ? tr("The customer sees their request here now, and the priced proforma once you send it.")
              : tr("The link opens a mobile-friendly page the customer can print or save as PDF, and accept or decline. Acceptance records intent only.")}
          </p>
        </div>
      )}
      {quotation.converted_sale_id && (
        <p>
          <Link href={`/sales/${quotation.converted_sale_id}`}>{tr("See the sale →")}</Link>
        </p>
      )}
    </Drawer>
  );
}

function NewProforma({ onDone }: { onDone: (created: Quotation | null) => void }) {
  const { session } = useSession();
  const currency = session?.currency ?? "ETB";
  const [customerName, setCustomerName] = useState("");
  const [customerPhone, setCustomerPhone] = useState("");
  const [customerEmail, setCustomerEmail] = useState("");
  const [company, setCompany] = useState("");
  const [delivery, setDelivery] = useState("");
  const [deliveryCharge, setDeliveryCharge] = useState("");
  const [validityDays, setValidityDays] = useState("14");
  const [terms, setTerms] = useState("");
  const [lines, setLines] = useState<Array<{ variantId: string; name: string; quantity: string; unitPrice: string }>>([]);
  const [search, setSearch] = useState("");
  const [results, setResults] = useState<Product[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    setResults([]);
    if (!search.trim()) return;
    let stale = false;
    const timer = setTimeout(() => {
      api
        .products({ q: search, limit: 8 })
        .then((page) => {
          if (!stale) setResults(page.items);
        })
        .catch(() => setResults([]));
    }, 200);
    return () => {
      stale = true;
      clearTimeout(timer);
    };
  }, [search]);

  const total = lines.reduce((sum, l) => sum + Number(l.quantity || 0) * Number(l.unitPrice || 0), 0) + Number(deliveryCharge || 0);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const created = await api.createQuotation({
        customer_name: customerName,
        customer_phone: customerPhone || undefined,
        customer_email: customerEmail || undefined,
        customer_company: company || undefined,
        delivery_location: delivery || undefined,
        delivery_charge: deliveryCharge || "0",
        validity_days: Number(validityDays) || 14,
        terms: terms || undefined,
        lines: lines.map((l) => ({ variant_id: l.variantId, quantity: l.quantity, unit_price: l.unitPrice || undefined })),
      });
      onDone(created);
    } catch (cause) {
      setError(describeError(cause, tr("Could not create the proforma")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <form className="card" onSubmit={submit}>
      <div className="card-title">{tr("New proforma")}</div>
      <Alert>{error}</Alert>
      <div className="grid">
        <Field label={tr("Customer name")}>
          <input value={customerName} onChange={(e) => setCustomerName(e.target.value)} required />
        </Field>
        <Field label={tr("Phone")} hint={tr("optional")}>
          <input value={customerPhone} onChange={(e) => setCustomerPhone(e.target.value)} inputMode="tel" />
        </Field>
        <Field label={tr("Email")} hint={tr("optional, for the email share")}>
          <input type="email" value={customerEmail} onChange={(e) => setCustomerEmail(e.target.value)} />
        </Field>
        <Field label={tr("Company")} hint={tr("optional")}>
          <input value={company} onChange={(e) => setCompany(e.target.value)} />
        </Field>
        <Field label={tr("Delivery location")} hint={tr("optional")}>
          <input value={delivery} onChange={(e) => setDelivery(e.target.value)} />
        </Field>
        <Field label={tr("Delivery charge")} hint={tr("optional")}>
          <input value={deliveryCharge} onChange={(e) => setDeliveryCharge(e.target.value)} inputMode="decimal" />
        </Field>
        <Field label={tr("Valid for (days)")}>
          <input value={validityDays} onChange={(e) => setValidityDays(e.target.value)} inputMode="numeric" />
        </Field>
      </div>
      <Field label={tr("Add a product")}>
        <input value={search} onChange={(e) => setSearch(e.target.value)} placeholder={tr("Start typing…")} />
      </Field>
      {results.length > 0 && (
        <div className="table-wrap" style={{ marginBottom: 10 }}>
          <table>
            <tbody>
              {results.map((p) => (
                <tr key={p.id}>
                  <td>{p.name}</td>
                  <td className="num">{money(p.variants[0]?.selling_price, currency)}</td>
                  <td className="num">
                    <button
                      type="button"
                      className="secondary"
                      onClick={() => {
                        const v = p.variants[0];
                        if (v && !lines.some((l) => l.variantId === v.id)) {
                          setLines((all) => [...all, { variantId: v.id, name: p.name, quantity: "1", unitPrice: v.selling_price ?? "" }]);
                        }
                        setSearch("");
                        setResults([]);
                      }}
                    >
                      {tr("Add")}
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      {lines.map((line) => (
        <div key={line.variantId} className="row" style={{ marginBottom: 8 }}>
          <span style={{ flex: 1 }}>{line.name}</span>
          <input style={{ width: 80, textAlign: "right" }} inputMode="decimal" value={line.quantity} onChange={(e) => setLines((all) => all.map((l) => (l.variantId === line.variantId ? { ...l, quantity: e.target.value } : l)))} />
          <input style={{ width: 120, textAlign: "right" }} inputMode="decimal" value={line.unitPrice} onChange={(e) => setLines((all) => all.map((l) => (l.variantId === line.variantId ? { ...l, unitPrice: e.target.value } : l)))} />
          <button type="button" className="link" onClick={() => setLines((all) => all.filter((l) => l.variantId !== line.variantId))}>
            {tr("Remove")}
          </button>
        </div>
      ))}
      <Field label={tr("Terms")} hint={tr("optional")}>
        <textarea rows={2} value={terms} onChange={(e) => setTerms(e.target.value)} placeholder={tr("e.g. 50% advance before delivery")} />
      </Field>
      <div className="row">
        <button type="submit" disabled={busy || lines.length === 0}>
          {busy ? tr("Saving…") : tr("Create proforma · {amount}", { amount: money(total, currency) })}
        </button>
        <button type="button" className="secondary" onClick={() => onDone(null)}>
          {tr("Cancel")}
        </button>
      </div>
    </form>
  );
}

/**
 * Proof of payment a buyer has sent against this proforma.
 *
 * It is a claim, not money. Accepting records that you found it in your own
 * account; the payment still goes on the sale in the usual way, which keeps
 * one path by which value enters the books.
 */
function PaymentSlips({
  quotationId,
  currency,
  manage,
}: {
  quotationId: string;
  currency: string;
  manage: boolean;
}) {
  const [slips, setSlips] = useState<PaymentSlipRow[] | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    try {
      setSlips((await api.paymentSlips(quotationId)).items);
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not load the payment slips")));
    }
  }, [quotationId]);

  useEffect(() => {
    void load();
  }, [load]);

  async function review(slip: PaymentSlipRow, accept: boolean) {
    const note = window.prompt(
      accept
        ? tr("Anything to note? (You found the money in your account.)")
        : tr("Why are you rejecting this? The buyer is not told automatically."),
    );
    if (note === null) return;
    setBusy(true);
    try {
      await api.reviewPaymentSlip(slip.id, accept, note || undefined);
      await load();
    } catch (cause) {
      setError(describeError(cause, tr("Could not record that")));
    } finally {
      setBusy(false);
    }
  }

  if (slips === null || slips.length === 0) return null;

  return (
    <div className="card">
      <div className="card-title">{tr("Proof of payment")}</div>
      <Alert>{error}</Alert>
      <p className="muted" style={{ marginTop: 0, fontSize: "0.85rem" }}>
        {tr("What the buyer says they have sent. Check it against your own account before accepting — this does not post anything to your books.")}
      </p>
      {slips.map((slip) => (
        <div key={slip.id} className="slip-row">
          <div>
            <strong>
              {slip.amount_claimed ? money(slip.amount_claimed, currency) : tr("Amount not given")}
            </strong>{" "}
            <Badge status={slip.status} />
            <div className="muted" style={{ fontSize: "0.85rem" }}>
              {[
                slip.method,
                slip.reference,
                slip.paid_on ? shortDate(slip.paid_on) : null,
                slip.sender_name,
                slip.sender_phone,
              ]
                .filter(Boolean)
                .join(" · ")}
            </div>
            {slip.note && <div style={{ fontSize: "0.88rem" }}>“{slip.note}”</div>}
            {slip.review_note && (
              <div className="muted" style={{ fontSize: "0.82rem" }}>
                {tr("Your note: {note}", { note: slip.review_note })}
              </div>
            )}
          </div>
          <div className="row">
            <button
              type="button"
              className="link"
              onClick={() => void download(api.paymentSlipFileUrl(slip.id), `slip-${slip.id}`)}
            >
              {tr("Open the slip")}
            </button>
            {manage && slip.status === "submitted" && (
              <>
                <button type="button" className="link" disabled={busy} onClick={() => void review(slip, true)}>
                  {tr("Found it")}
                </button>
                <button type="button" className="link" disabled={busy} onClick={() => void review(slip, false)}>
                  {tr("Not found")}
                </button>
              </>
            )}
          </div>
        </div>
      ))}
    </div>
  );
}
