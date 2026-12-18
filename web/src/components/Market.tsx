"use client";

/**
 * Pieces of the central marketplace, shared by its catalogue, product,
 * basket and tracking pages. No sign-in anywhere here.
 *
 * The difference from a single shop's storefront: every product carries the
 * shop that listed it, and the basket bar counts shops as well as items —
 * because checking out means asking each of those shops separately.
 */

import Link from "next/link";
import { useEffect, useState, type ReactNode } from "react";

import { LegalLinks } from "@/components/LegalPage";
import { ProductImage, PublicShell, Stepper } from "@/components/Storefront";
import { money, unitLabel } from "@/lib/format";
import {
  defaultMarketVariant,
  type MarketProduct,
  type MarketShop,
  type MarketSort,
} from "@/lib/market";
import { countOf, tr } from "@/lib/i18n";

export function MarketShell({
  basketCount,
  shopCount,
  basketTotal,
  showBar = true,
  titled = false,
  children,
}: {
  basketCount: number;
  shopCount: number;
  basketTotal: number | null;
  showBar?: boolean;
  /** The marketplace's front page: its name is the page's heading. */
  titled?: boolean;
  children: ReactNode;
}) {
  return (
    <PublicShell
      titled={titled}
      brandHref="/market"
      brandName={tr("Marketplace")}
      tagline={tr("Products from every shop on the platform, in one place.")}
      basketHref="/market/basket"
      basketCount={basketCount}
      bar={
        showBar && basketCount > 0 ? (
          <div className="basket-bar no-print" role="status">
            <div>
              <strong>{countOf(basketCount, "1 item", "{count} items")}</strong>
              <div className="muted" style={{ fontSize: "0.85rem" }}>
                {countOf(shopCount, "From 1 shop", "From {count} shops")}
                {basketTotal !== null ? ` · ${tr("about {amount}", { amount: money(basketTotal) })}` : ""}
              </div>
            </div>
            <Link href="/market/basket" className="btn">
              {tr("Ask for prices")}
            </Link>
          </div>
        ) : null
      }
      footer={
        <div>
          {tr("Marketplace by Suqe")} · <LegalLinks />
        </div>
      }
    >
      {children}
    </PublicShell>
  );
}

/**
 * The filter rail beside the marketplace catalogue.
 *
 * The same shape as a single shop's rail, with one group a shop cannot have:
 * which shop. A buyer here is choosing between sellers as much as between
 * products, so that belongs at the top with the rest of the narrowing rather
 * than in a list further down the page.
 *
 * The price group only appears when something on the marketplace carries a
 * price. Offering a range over a catalogue that quotes on request would be a
 * control that cannot do anything.
 */
export function MarketFilters({
  shops,
  shop,
  onShop,
  categories,
  category,
  onCategory,
  range,
  minPrice,
  maxPrice,
  onPrice,
  sort,
  onSort,
  resultCount,
  open,
  onToggle,
}: {
  shops: MarketShop[];
  shop: string;
  onShop: (slug: string) => void;
  categories: string[];
  category: string;
  onCategory: (name: string) => void;
  range: [string | null, string | null];
  minPrice: string;
  maxPrice: string;
  onPrice: (min: string, max: string) => void;
  sort: MarketSort;
  onSort: (value: MarketSort) => void;
  resultCount: number | null;
  open: boolean;
  onToggle: () => void;
}) {
  const [low, high] = range;
  const canFilterByPrice = low !== null && high !== null;
  const [draftMin, setDraftMin] = useState(minPrice);
  const [draftMax, setDraftMax] = useState(maxPrice);

  // Keep the inputs in step when the filters are cleared from outside.
  useEffect(() => {
    setDraftMin(minPrice);
    setDraftMax(maxPrice);
  }, [minPrice, maxPrice]);

  const active =
    (shop ? 1 : 0) +
    (category ? 1 : 0) +
    (minPrice ? 1 : 0) +
    (maxPrice ? 1 : 0) +
    (sort !== "name" ? 1 : 0);

  return (
    <>
      <button
        type="button"
        className="filters-toggle secondary"
        onClick={onToggle}
        aria-expanded={open}
      >
        {open ? tr("Hide filters") : tr("Filters")}
        {active > 0 && <span className="basket-count">{active}</span>}
      </button>

      <aside className={open ? "shop-filters is-open" : "shop-filters"} aria-label={tr("Filters")}>
        <div className="filter-group">
          <h2>{tr("Sort by")}</h2>
          <select value={sort} onChange={(e) => onSort(e.target.value as MarketSort)}>
            <option value="name">{tr("Name")}</option>
            <option value="price_low">{tr("Price, low to high")}</option>
            <option value="price_high">{tr("Price, high to low")}</option>
          </select>
        </div>

        {shops.length > 1 && (
          <div className="filter-group">
            <h2>{tr("Shop")}</h2>
            <ul className="filter-list">
              <li>
                <button type="button" className={shop ? "" : "is-active"} onClick={() => onShop("")}>
                  {tr("Every shop")}
                </button>
              </li>
              {shops.map((entry) => (
                <li key={entry.slug}>
                  <button
                    type="button"
                    className={shop === entry.slug ? "is-active" : ""}
                    onClick={() => onShop(entry.slug)}
                  >
                    {entry.name}
                  </button>
                </li>
              ))}
            </ul>
          </div>
        )}

        {categories.length > 0 && (
          <div className="filter-group">
            <h2>{tr("Category")}</h2>
            <ul className="filter-list">
              <li>
                <button
                  type="button"
                  className={category ? "" : "is-active"}
                  onClick={() => onCategory("")}
                >
                  {tr("All products")}
                </button>
              </li>
              {categories.map((name) => (
                <li key={name}>
                  <button
                    type="button"
                    className={category.toLowerCase() === name.toLowerCase() ? "is-active" : ""}
                    onClick={() => onCategory(name)}
                  >
                    {name}
                  </button>
                </li>
              ))}
            </ul>
          </div>
        )}

        {canFilterByPrice && (
          <form
            className="filter-group"
            onSubmit={(event) => {
              event.preventDefault();
              onPrice(draftMin.trim(), draftMax.trim());
            }}
          >
            <h2>{tr("Price")}</h2>
            <p className="muted" style={{ margin: "0 0 8px", fontSize: "0.82rem" }}>
              {tr("The marketplace runs from {low} to {high}.", { low: money(low), high: money(high) })}
            </p>
            <div className="price-inputs">
              <label>
                <span>{tr("From|price")}</span>
                <input
                  value={draftMin}
                  onChange={(e) => setDraftMin(e.target.value)}
                  inputMode="decimal"
                  placeholder={low ?? ""}
                  aria-label={tr("Lowest price")}
                />
              </label>
              <label>
                <span>{tr("To|price")}</span>
                <input
                  value={draftMax}
                  onChange={(e) => setDraftMax(e.target.value)}
                  inputMode="decimal"
                  placeholder={high ?? ""}
                  aria-label={tr("Highest price")}
                />
              </label>
            </div>
            <button type="submit" className="secondary">
              {tr("Apply")}
            </button>
          </form>
        )}

        {active > 0 && (
          <button
            type="button"
            className="link"
            onClick={() => {
              onShop("");
              onCategory("");
              onPrice("", "");
              onSort("name");
            }}
          >
            {tr("Clear filters")}
          </button>
        )}

        {resultCount !== null && (
          <p className="muted result-count">
            {countOf(resultCount, "1 product", "{count} products")}
          </p>
        )}
      </aside>
    </>
  );
}

export function ShopBadge({ shop }: { shop: MarketShop }) {
  return (
    <Link href={`/market?shop=${encodeURIComponent(shop.slug)}`} className="shop-badge">
      {shop.logo_url && (
        // eslint-disable-next-line @next/next/no-img-element -- served by the API
        <img src={shop.logo_url} alt="" />
      )}
      {shop.name}
    </Link>
  );
}

export function MarketProductCard({
  product,
  quantity,
  onAdd,
  onSetQuantity,
}: {
  product: MarketProduct;
  quantity: number;
  onAdd: () => void;
  onSetQuantity: (next: number) => void;
}) {
  const variant = defaultMarketVariant(product);
  const askForPrice = variant?.price === null || variant?.price === undefined;

  return (
    <article className="product-card">
      <Link href={`/market/p/${product.id}`} className="thumb-link">
        <ProductImage src={product.image_url} name={product.name} />
      </Link>
      <div className="body">
        {product.brand ? <div className="label muted">{product.brand}</div> : null}
        <Link href={`/market/p/${product.id}`} className="name">
          {product.name}
        </Link>
        <div className="price">
          {askForPrice ? (
            <span className="muted">{tr("Ask for a price")}</span>
          ) : (
            <>
              {money(variant!.price!)}
              <span className="muted unit"> / {unitLabel(product.unit_of_measure)}</span>
            </>
          )}
        </div>
        <div className="product-foot">
          <ShopBadge shop={product.shop} />
          {!product.in_stock ? <span className="badge warn">{tr("Out of stock")}</span> : null}
        </div>
        <div className="actions">
          {quantity > 0 ? (
            <Stepper value={quantity} onChange={onSetQuantity} />
          ) : (
            <button type="button" onClick={onAdd} disabled={!variant}>
              {tr("Add")}
            </button>
          )}
        </div>
      </div>
    </article>
  );
}

export function MarketNotice() {
  return (
    <p className="disclaimer">
      {tr("Adding to your basket reserves nothing. When you ask for prices, each shop gets only its own part of your basket and replies with its own quotation. You can accept one shop's price and leave another's.")}
    </p>
  );
}
