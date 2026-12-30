"use client";

/**
 * The catalogue: quick add, edit, publish online, and the spreadsheet import
 * (upload → map → preview → confirm) from PRD 8.
 */

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { Fragment, Suspense, useCallback, useEffect, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { draftsOf, packProblem, PacksEditor, packsToSend, UnitOptions, type PackDraft } from "@/components/PacksEditor";
import {
  Alert,
  Badge,
  Drawer,
  Empty,
  Field,
  FilePick,
  FilterBar,
  GroupRow,
  PageHead,
  Pager,
  Pick,
  Picker,
  PickList,
  SortableHead,
  Toggle,
  nextOrder,
  ordering,
} from "@/components/ui";
import {
  api,
  type Category,
  type ImportPreview,
  type ImportUpload,
  type Product,
  type ProductSort,
  type RelatedPick,
} from "@/lib/api";
import { money, quantity } from "@/lib/format";
import { seesPrices } from "@/lib/prices";
import { describeError, useSession } from "@/lib/session";
import { countOf, english, translated, tr } from "@/lib/i18n";

const PAGE = 50;

/**
 * An order as one choice rather than a column and a direction to assemble.
 * By category is an order too: ask for it that way and a category's
 * products arrive together, which is all grouping is.
 */
const ORDERS = [
  { value: "name", label: english("Name A–Z"), sort: "name", direction: "asc" },
  { value: "name-down", label: english("Name Z–A"), sort: "name", direction: "desc" },
  { value: "dearest", label: english("Dearest first"), sort: "price", direction: "desc" },
  { value: "cheapest", label: english("Cheapest first"), sort: "price", direction: "asc" },
  { value: "most", label: english("Most on hand"), sort: "stock", direction: "desc" },
  { value: "fewest", label: english("Fewest on hand"), sort: "stock", direction: "asc" },
  { value: "category", label: english("By category"), sort: "category", direction: "asc" },
] as const satisfies ReadonlyArray<{
  value: string;
  label: string;
  sort: ProductSort;
  direction: "asc" | "desc";
}>;

/** Whether a product is on the shop's own storefront. */
const ONLINE = [
  { value: "", label: english("All products") },
  { value: "yes", label: english("On the shop") },
  { value: "no", label: english("Not on the shop") },
] as const;

export default function ProductsPage() {
  return (
    <AppShell>
      <Suspense fallback={<p className="muted">{tr("Loading…")}</p>}>
        <Products />
      </Suspense>
    </AppShell>
  );
}

function Products() {
  const { session, can, canWrite } = useSession();
  const params = useSearchParams();
  const [items, setItems] = useState<Product[]>([]);
  const [total, setTotal] = useState(0);
  const [search, setSearch] = useState(() => params.get("q") ?? "");
  const [categoryId, setCategoryId] = useState("");
  const [online, setOnline] = useState("");
  const [archived, setArchived] = useState(false);
  const [order, setOrder] = useState("name");
  const [offset, setOffset] = useState(0);
  const [categories, setCategories] = useState<Category[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [adding, setAdding] = useState(params.get("add") === "1");
  const [importing, setImporting] = useState(false);
  const [editing, setEditing] = useState<Product | null>(null);
  const [managingCategories, setManagingCategories] = useState(false);

  const chosen = ordering(ORDERS, order);

  const loadCategories = useCallback(() => {
    api
      .categories()
      .then((all) => setCategories(all.filter((c) => c.is_active)))
      .catch(() => setCategories([]));
  }, []);

  useEffect(() => {
    loadCategories();
  }, [loadCategories]);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const page = await api.products({
        q: search || undefined,
        category_id: categoryId || undefined,
        published: online === "" ? undefined : online === "yes",
        include_inactive: archived || undefined,
        sort: chosen.sort,
        direction: chosen.direction,
        limit: PAGE,
        offset,
      });
      setItems(page.items);
      setTotal(page.total);
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not load products")));
    } finally {
      setLoading(false);
    }
  }, [search, categoryId, online, archived, chosen.sort, chosen.direction, offset]);

  useEffect(() => {
    // Debounce so typing does not fire a request per keystroke.
    const timer = setTimeout(() => void load(), 250);
    return () => clearTimeout(timer);
  }, [load]);

  // Narrowing the list invalidates where you were in it.
  useEffect(() => {
    setOffset(0);
  }, [search, categoryId, online, archived, order]);

  const headSort = (by: ProductSort) => setOrder(nextOrder(ORDERS, chosen, by).value);

  const currency = session?.currency ?? "ETB";
  const showCost = can("cost:view");
  const manage = canWrite && can("product:manage");
  const narrowed = Boolean(search || categoryId || online || archived);

  async function togglePublish(product: Product) {
    try {
      const updated = await api.publishProduct(product.id, !product.is_published);
      setItems((all) => all.map((p) => (p.id === product.id ? updated : p)));
    } catch (cause) {
      setError(describeError(cause, tr("Could not change online availability")));
    }
  }

  return (
    <>
      <PageHead
        title={tr("Products")}
        subtitle={loading ? tr("Loading…") : countOf(total, "1 product", "{count} products")}
        actions={
          manage ? (
            <>
              {seesPrices(can) && (
                <Link href="/products/prices">
                  <button type="button" className="secondary">
                    {tr("Prices to look at")}
                  </button>
                </Link>
              )}
              {can("product:import") && (
                <button type="button" className="secondary" onClick={() => setImporting((v) => !v)}>
                  {importing ? tr("Close import") : tr("Import spreadsheet")}
                </button>
              )}
              <button type="button" className="secondary" onClick={() => setManagingCategories(true)}>
                {tr("Categories")}
              </button>
              <button type="button" onClick={() => setAdding((value) => !value)}>
                {adding ? tr("Cancel") : tr("Add product")}
              </button>
            </>
          ) : null
        }
      />

      <Alert>{error}</Alert>

      {/* The shop's categories, offered in both product forms as they type. */}
      <datalist id="category-names">
        {categories.map((category) => (
          <option key={category.id} value={category.name} />
        ))}
      </datalist>

      {managingCategories && (
        <CategoriesDrawer
          onClose={() => setManagingCategories(false)}
          onChanged={() => {
            loadCategories();
            void load();
          }}
        />
      )}

      {adding && (
        <AddProduct
          onDone={() => {
            setAdding(false);
            void load();
          }}
        />
      )}

      {importing && (
        <ImportWizard
          onDone={() => {
            setImporting(false);
            void load();
          }}
        />
      )}

      <div className="card">
        <FilterBar
          active={
            [categoryId, online, archived ? "archived" : "", order === "name" ? "" : order]
              .filter(Boolean).length
          }
          primary={
            <label className="field filter wide">
              <span>
                {tr("Search")} <em className="hint">{tr("name, SKU or barcode")}</em>
              </span>
              <input
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                placeholder={tr("Start typing…")}
              />
            </label>
          }
        >
          {categories.length > 0 && (
            <Picker
              label={tr("Category")}
              value={categoryId}
              onChange={setCategoryId}
              options={[
                { value: "", label: tr("Every category") },
                ...categories.map((c) => ({ value: c.id, label: c.name })),
              ]}
            />
          )}
          {can("shop:view") && (
            <Picker label={tr("Online")} value={online} onChange={setOnline} options={translated(ONLINE)} />
          )}
          <Picker
            label={tr("Shown")}
            value={archived ? "all" : "selling"}
            onChange={(value) => setArchived(value === "all")}
            options={[
              { value: "selling", label: tr("Still selling") },
              { value: "all", label: tr("Including archived") },
            ]}
          />
          <Picker label={tr("Order|sort")} value={order} onChange={setOrder} options={translated(ORDERS)} />
        </FilterBar>

        {items.length === 0 && !loading ? (
          <Empty title={narrowed ? tr("Nothing matches that") : tr("No products yet")}>
            <p>
              {narrowed
                ? tr("Widen the filters, or clear the search.")
                : tr("Add your first product, or import a spreadsheet.")}
            </p>
          </Empty>
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <SortableHead
                    label={tr("Name")}
                    by="name"
                    sort={chosen.sort}
                    direction={chosen.direction}
                    onSort={headSort}
                    fold="title"
                  />
                  <SortableHead
                    label={tr("Category")}
                    by="category"
                    sort={chosen.sort}
                    direction={chosen.direction}
                    onSort={headSort}
                    fold="meta"
                  />
                  <SortableHead
                    label={tr("Price")}
                    by="price"
                    className="num"
                    sort={chosen.sort}
                    direction={chosen.direction}
                    onSort={headSort}
                    fold="amount"
                  />
                  {showCost && <th className="num" data-fold="fact">{tr("Cost")}</th>}
                  <SortableHead
                    label={tr("On hand")}
                    by="stock"
                    className="num"
                    sort={chosen.sort}
                    direction={chosen.direction}
                    onSort={headSort}
                    fold="fact"
                  />
                  <th data-fold="status">{tr("Status")}</th>
                  {(manage || can("shop:manage")) && <th data-fold="side" />}
                </tr>
              </thead>
              <tbody>
                {items.map((product, index) => {
                  const variant = product.variants[0];
                  const heading =
                    chosen.sort === "category" &&
                    (index === 0 ||
                      items[index - 1].category_name !== product.category_name)
                      ? (product.category_name ?? tr("No category"))
                      : null;
                  return (
                    <Fragment key={product.id}>
                      {heading && (
                        <GroupRow
                          label={heading}
                          span={5 + (showCost ? 1 : 0) + (manage || can("shop:manage") ? 1 : 0)}
                        />
                      )}
                      <tr>
                      <td>
                        {manage ? (
                          <button type="button" className="link row-link" onClick={() => setEditing(product)}>
                            {product.name}
                          </button>
                        ) : (
                          product.name
                        )}
                        {/* Beside the name, not under the second name: a
                            badge on a line of its own made every product
                            that is online a line taller. */}
                        {product.is_published && (
                          <>
                            {" "}
                            <span className="badge ok">{tr("online")}</span>
                          </>
                        )}
                        {/* Only worth saying once the archived ones are
                            being shown; until then every row is selling. */}
                        {archived && product.is_active === false && (
                          <>
                            {" "}
                            <span className="badge">{tr("archived")}</span>
                          </>
                        )}
                        {product.local_name && (
                          <div className="muted" lang="am" style={{ fontSize: "0.85rem" }}>{product.local_name}</div>
                        )}
                        {product.sku && (
                          <div className="muted" style={{ fontSize: "0.8rem" }}>
                            {product.sku}
                          </div>
                        )}
                      </td>
                      {/* Under its own heading the category would be the
                          same word on every row of the group. */}
                      <td className="muted" data-fold-as={product.category_name ? undefined : "hide"}>
                        {chosen.sort === "category" ? "" : (product.category_name ?? "—")}
                      </td>
                      <td className="num">{money(variant?.selling_price, currency)}</td>
                      {showCost && (
                        <td className="num">{money(variant?.average_cost ?? variant?.landed_cost, currency)}</td>
                      )}
                      <td className="num" data-fold-as={product.track_stock ? undefined : "hide"}>
                        {product.track_stock ? quantity(product.quantity_on_hand) : "—"}
                      </td>
                      {/* "Enough" on every row says nothing; on a phone the
                          badge is kept for the rows that need a look. */}
                      <td data-fold-as={product.stock_status === "ok" ? "hide" : undefined}>
                        {product.stock_status ? (
                          <Badge status={product.stock_status} />
                        ) : (
                          <span className="muted">{tr("not stocked")}</span>
                        )}
                      </td>
                      {(manage || can("shop:manage")) && (
                        <td className="num nowrap">
                          {canWrite && can("shop:manage") && (
                            <button type="button" className="link" onClick={() => void togglePublish(product)}>
                              {product.is_published ? tr("Take offline") : tr("Publish online")}
                            </button>
                          )}
                        </td>
                      )}
                      </tr>
                    </Fragment>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}

        <Pager
          total={total}
          limit={PAGE}
          offset={offset}
          onOffset={setOffset}
          noun={tr("products|count")}
        />
      </div>

      {editing && (
        <EditProduct
          product={editing}
          onClose={() => setEditing(null)}
          onSaved={() => {
            setEditing(null);
            void load();
          }}
        />
      )}
    </>
  );
}

/**
 * Quick add: a name is all that is required. Cost, price and opening stock are
 * offered because they are the usual next questions, but stay optional (PRD A1).
 */
/**
 * Rename, remove or add categories.  Every new shop starts with a few, in
 * the language it signed up in; they are a start, not a rule.
 */
function CategoriesDrawer({ onClose, onChanged }: { onClose: () => void; onChanged: () => void }) {
  const [items, setItems] = useState<Category[]>([]);
  const [names, setNames] = useState<Record<string, string>>({});
  const [adding, setAdding] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const refresh = useCallback(async () => {
    try {
      const all = await api.categories();
      setItems(all);
      setNames(Object.fromEntries(all.map((category) => [category.id, category.name])));
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not load the categories")));
    }
  }, []);

  useEffect(() => {
    void refresh();
  }, [refresh]);

  async function run(work: () => Promise<unknown>, failure: string) {
    setBusy(true);
    try {
      await work();
      await refresh();
      onChanged();
    } catch (cause) {
      setError(describeError(cause, failure));
    } finally {
      setBusy(false);
    }
  }

  function remove(category: Category) {
    const count = category.product_count ?? 0;
    const sure = window.confirm(
      count === 0
        ? tr("Remove “{name}”? No product is in it.", { name: category.name })
        : count === 1
          ? tr("Remove “{name}”? Its 1 product stays, with no category.", { name: category.name })
          : tr("Remove “{name}”? Its {count} products stay, with no category.", { name: category.name, count }),
    );
    if (sure) void run(() => api.removeCategory(category.id), tr("Could not remove the category"));
  }

  return (
    <Drawer title={tr("Categories")} onClose={onClose}>
      <p className="muted">
        {tr("Categories group your goods, like drinks or clothes, so lists can show one kind at a time. Rename them, remove them, or add your own.")}
      </p>
      <Alert>{error}</Alert>
      {items.length === 0 ? (
        <Empty title={tr("No categories yet")} />
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>{tr("Name")}</th>
                <th className="num">{tr("Products")}</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {items.map((category) => {
                const typed = (names[category.id] ?? "").trim();
                const changed = typed !== "" && typed !== category.name;
                return (
                  <tr key={category.id}>
                    <td>
                      <input
                        aria-label={tr("Name of {category}", { category: category.name })}
                        value={names[category.id] ?? ""}
                        onChange={(e) => setNames((all) => ({ ...all, [category.id]: e.target.value }))}
                      />
                    </td>
                    <td className="num">{category.product_count ?? 0}</td>
                    <td className="num nowrap">
                      {changed && (
                        <button
                          type="button"
                          className="link"
                          disabled={busy}
                          onClick={() =>
                            void run(() => api.renameCategory(category.id, typed), tr("Could not rename the category"))
                          }
                        >
                          {tr("Save")}
                        </button>
                      )}{" "}
                      <button type="button" className="link" disabled={busy} onClick={() => remove(category)}>
                        {tr("Remove")}
                      </button>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
      <form
        className="row"
        style={{ marginTop: 16, alignItems: "flex-end" }}
        onSubmit={(event) => {
          event.preventDefault();
          const name = adding.trim();
          if (!name) return;
          void run(async () => {
            await api.createCategory(name);
            setAdding("");
          }, tr("Could not add the category"));
        }}
      >
        <div style={{ flex: 1 }}>
          <Field label={tr("New category")}>
            <input value={adding} onChange={(e) => setAdding(e.target.value)} placeholder={tr("Spices")} />
          </Field>
        </div>
        <button type="submit" disabled={busy || !adding.trim()}>
          {tr("Add")}
        </button>
      </form>
    </Drawer>
  );
}

function AddProduct({ onDone }: { onDone: () => void }) {
  const { session, can } = useSession();
  const currency = session?.currency ?? "ETB";
  const [packs, setPacks] = useState<PackDraft[]>([]);
  const [form, setForm] = useState({
    name: "",
    local_name: "",
    selling_price: "",
    purchase_price: "",
    opening_stock: "",
    category_name: "",
    barcode: "",
    sku: "",
    unit_of_measure: "pcs",
  });
  const [more, setMore] = useState(false);
  // Online unless the shop keeps it back: what a shop sells is what it wants
  // seen. Only someone who runs the online shop is asked; for anyone else the
  // product goes online as the shop's default says.
  const [online, setOnline] = useState(true);
  const mayPublish = can("shop:manage");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  function update(key: keyof typeof form) {
    return (event: React.ChangeEvent<HTMLInputElement>) =>
      setForm((prev) => ({ ...prev, [key]: event.target.value }));
  }

  async function onSubmit(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await api.createProduct({
        name: form.name,
        local_name: form.local_name.trim() || undefined,
        selling_price: form.selling_price || undefined,
        purchase_price: form.purchase_price || undefined,
        opening_stock: form.opening_stock || undefined,
        category_name: form.category_name || undefined,
        barcode: form.barcode || undefined,
        sku: form.sku || undefined,
        unit_of_measure: form.unit_of_measure || "pcs",
        ...(packsToSend(packs).length > 0 ? { packs: packsToSend(packs) } : {}),
        ...(mayPublish ? { is_published: online } : {}),
      });
      onDone();
    } catch (cause) {
      setError(describeError(cause, tr("Could not save the product")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="card">
      <div className="card-title">{tr("Add a product")}</div>
      <Alert>{error}</Alert>
      <form onSubmit={onSubmit}>
        <Field label={tr("Product name")}>
          <input value={form.name} onChange={update("name")} required autoFocus />
        </Field>
        <Field label={tr("Name in Amharic")} hint={tr("optional — a search in either language finds it")}>
          <input value={form.local_name} onChange={update("local_name")} placeholder="ጤፍ ዱቄት" lang="am" />
        </Field>
        <div className="grid">
          <Field label={tr("Selling price")} hint={tr("optional")}>
            <input value={form.selling_price} onChange={update("selling_price")} inputMode="decimal" />
          </Field>
          {can("cost:view") && (
            <Field label={tr("Purchase price")} hint={tr("optional")}>
              <input value={form.purchase_price} onChange={update("purchase_price")} inputMode="decimal" />
            </Field>
          )}
          {/* Sold by the piece, the kilo, the litre or the metre: the till
              asks how much of what is weighed, so it is said up front. */}
          <Field label={tr("Unit")} hint={tr("pcs, kg, litre, m, …")}>
            <input value={form.unit_of_measure} onChange={update("unit_of_measure")} list="unit-names" />
          </Field>
          <Field label={tr("Quantity in stock")} hint={tr("optional")}>
            <input value={form.opening_stock} onChange={update("opening_stock")} inputMode="decimal" />
          </Field>
          <Field label={tr("Category")} hint={tr("optional")}>
            <input value={form.category_name} onChange={update("category_name")} list="category-names" />
          </Field>
        </div>
        <UnitOptions />
        {more ? (
          <>
            <div className="grid">
              <Field label={tr("Barcode")} hint={tr("optional")}>
                <input value={form.barcode} onChange={update("barcode")} />
              </Field>
              <Field label={tr("SKU / code")} hint={tr("optional")}>
                <input value={form.sku} onChange={update("sku")} />
              </Field>
            </div>
            <PacksEditor
              drafts={packs}
              onChange={setPacks}
              unit={form.unit_of_measure || "pcs"}
              piecePrice={form.selling_price ? Number(form.selling_price) : null}
              currency={currency}
            />
          </>
        ) : (
          <p>
            <button type="button" className="link" onClick={() => setMore(true)}>
              {tr("More details (barcode, code, packs)")}
            </button>
          </p>
        )}
        {mayPublish && (
          <label className="toggle">
            <input type="checkbox" checked={online} onChange={(e) => setOnline(e.target.checked)} />
            <span>
              {tr("Show it in your online shop")}
              <em className="hint"> — {tr("untick to keep it off the internet")}</em>
            </span>
          </label>
        )}
        <button type="submit" disabled={busy || !form.name.trim() || packProblem(packs) !== null}>
          {busy ? tr("Saving…") : tr("Save product")}
        </button>
      </form>
    </div>
  );
}

/** Everything that was optional at creation can be completed here (PRD 8.1). */
function EditProduct({
  product,
  onClose,
  onSaved,
}: {
  product: Product;
  onClose: () => void;
  onSaved: () => void;
}) {
  const { session, can, canWrite } = useSession();
  const currency = session?.currency ?? "ETB";
  const variant = product.variants[0];
  // One price for the product, so one set of packs: a product with kinds
  // keeps each kind's own.
  const simple = product.variants.length <= 1;
  const [packs, setPacks] = useState<PackDraft[]>(() => draftsOf(variant?.packs));
  const packsBefore = JSON.stringify(packsToSend(draftsOf(variant?.packs)));
  const [form, setForm] = useState({
    name: product.name,
    local_name: product.local_name ?? "",
    category_name: product.category_name ?? "",
    sku: product.sku ?? "",
    barcode: variant?.barcode ?? "",
    unit_of_measure: product.unit_of_measure,
    description: product.description ?? "",
    selling_price: variant?.selling_price ?? "",
    purchase_price: variant?.purchase_price ?? "",
    transport_cost: variant?.transport_cost ?? "",
    other_costs: variant?.other_costs ?? "",
    min_stock: variant?.min_stock ?? "",
    reorder_level: variant?.reorder_level ?? "",
    tax_rate: variant?.tax_rate ?? "",
    track_stock: product.track_stock,
    is_active: product.is_active ?? true,
  });
  const [suggestion, setSuggestion] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [image, setImage] = useState<string | null>(product.image_url ?? null);
  const [imageBusy, setImageBusy] = useState(false);
  // What the owner chose to show with it. Null until it loads, and then not
  // offered: saving an empty list over picks never seen would drop them.
  const managePicks = canWrite && can("product:manage");
  const [picks, setPicks] = useState<RelatedPick[] | null>(null);
  const [picksBefore, setPicksBefore] = useState("[]");

  useEffect(() => {
    if (!managePicks) return;
    let current = true;
    api
      .relatedPicks(product.id)
      .then((answer) => {
        if (!current) return;
        setPicks(answer.items);
        setPicksBefore(JSON.stringify(answer.items.map((pick) => pick.id)));
      })
      .catch(() => undefined);
    return () => {
      current = false;
    };
  }, [product.id, managePicks]);

  async function changeImage(file: File | null) {
    if (!file) return;
    setImageBusy(true);
    setError(null);
    try {
      const updated = await api.uploadProductImage(product.id, file);
      setImage(updated.image_url ?? null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not upload the photo")));
    } finally {
      setImageBusy(false);
    }
  }

  async function removeImage() {
    setImageBusy(true);
    setError(null);
    try {
      await api.deleteProductImage(product.id);
      setImage(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not remove the photo")));
    } finally {
      setImageBusy(false);
    }
  }

  function update(key: keyof typeof form) {
    return (event: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) =>
      setForm((prev) => ({ ...prev, [key]: event.target.value }));
  }

  const cost = Number(form.purchase_price || 0) + Number(form.transport_cost || 0) + Number(form.other_costs || 0);

  async function suggest() {
    try {
      const result = await api.suggestPrice(String(cost), variant?.id);
      setSuggestion(`${money(result.suggested_price, currency)} — ${result.explanation}`);
      setForm((prev) => ({ ...prev, selling_price: result.suggested_price }));
    } catch (cause) {
      setError(describeError(cause, tr("No pricing rule is set yet")));
    }
  }

  async function save(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await api.updateProduct(product.id, {
        name: form.name,
        local_name: form.local_name.trim() || null,
        category_name: form.category_name || null,
        sku: form.sku || null,
        barcode: form.barcode,
        unit_of_measure: form.unit_of_measure || "pcs",
        description: form.description || null,
        track_stock: form.track_stock,
        is_active: form.is_active,
        // Only when they changed, so two people editing do not undo each other.
        ...(simple && JSON.stringify(packsToSend(packs)) !== packsBefore ? { packs: packsToSend(packs) } : {}),
      });
      if (variant) {
        const body: Record<string, unknown> = {
          selling_price: form.selling_price || null,
          min_stock: form.min_stock || null,
          reorder_level: form.reorder_level || null,
          tax_rate: form.tax_rate || null,
        };
        if (can("cost:view")) {
          body.purchase_price = form.purchase_price || null;
          body.transport_cost = form.transport_cost || null;
          body.other_costs = form.other_costs || null;
        }
        await api.updateVariant(variant.id, body);
      }
      const pickIds = picks?.map((pick) => pick.id) ?? null;
      if (pickIds && JSON.stringify(pickIds) !== picksBefore) {
        await api.setRelatedPicks(product.id, pickIds);
      }
      onSaved();
    } catch (cause) {
      setError(describeError(cause, tr("Could not save the product")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <Drawer title={product.name} onClose={onClose}>
      <Alert>{error}</Alert>
      <form onSubmit={save}>
        <Field label={tr("Product name")}>
          <input value={form.name} onChange={update("name")} required />
        </Field>
        <Field label={tr("Name in Amharic")} hint={tr("optional — a search in either language finds it")}>
          <input value={form.local_name} onChange={update("local_name")} placeholder="ጤፍ ዱቄት" lang="am" />
        </Field>
        <div className="grid">
          <Field label={tr("Category")}>
            <input value={form.category_name} onChange={update("category_name")} list="category-names" />
          </Field>
          <Field label={tr("Unit")} hint={tr("pcs, kg, litre, m, …")}>
            <input value={form.unit_of_measure} onChange={update("unit_of_measure")} list="unit-names" />
          </Field>
          <Field label={tr("SKU / code")}>
            <input value={form.sku} onChange={update("sku")} />
          </Field>
          <Field label={tr("Barcode")}>
            <input value={form.barcode} onChange={update("barcode")} />
          </Field>
        </div>
        <Field label={tr("Description")} hint={tr("shown in the online shop")}>
          <textarea rows={2} value={form.description} onChange={update("description")} />
        </Field>

        <div className="card">
          <div className="card-title">{tr("Photo")}</div>
          <div className="row" style={{ alignItems: "flex-start" }}>
            <div className="thumb small" style={{ width: 88, height: 88 }}>
              {image ? (
                // eslint-disable-next-line @next/next/no-img-element -- served by the API
                <img src={image} alt={product.name} />
              ) : (
                <span className="initial">{product.name.charAt(0).toUpperCase()}</span>
              )}
            </div>
            <div style={{ flex: 1, minWidth: 200 }}>
              <p className="muted" style={{ margin: "0 0 8px", fontSize: "0.85rem" }}>
                {tr("Shown on the product card and page in your online shop. JPEG, PNG or WebP.")}
              </p>
              <FilePick
                label={image ? tr("Change photo") : tr("Choose a photo")}
                ariaLabel={image ? tr("Change photo") : tr("Choose a photo")}
                accept="image/jpeg,image/png,image/webp"
                disabled={imageBusy || !canWrite}
                onPick={(file) => void changeImage(file)}
              />
              {image && (
                <p style={{ margin: "8px 0 0" }}>
                  <button type="button" className="link" disabled={imageBusy} onClick={() => void removeImage()}>
                    {tr("Remove photo")}
                  </button>
                </p>
              )}
            </div>
          </div>
        </div>

        <div className="card">
          <div className="card-title">{tr("Pricing")}</div>
          <div className="grid">
            {can("cost:view") && (
              <>
                <Field label={tr("Purchase price")}>
                  <input value={form.purchase_price} onChange={update("purchase_price")} inputMode="decimal" />
                </Field>
                <Field label={tr("Transport per unit")}>
                  <input value={form.transport_cost} onChange={update("transport_cost")} inputMode="decimal" />
                </Field>
                <Field label={tr("Other costs per unit")}>
                  <input value={form.other_costs} onChange={update("other_costs")} inputMode="decimal" />
                </Field>
              </>
            )}
            <Field label={tr("Selling price")}>
              <input value={form.selling_price} onChange={update("selling_price")} inputMode="decimal" />
            </Field>
            <Field label={tr("Tax rate")} hint={tr("0.15 for 15%; blank uses the business default")}>
              <input value={form.tax_rate} onChange={update("tax_rate")} inputMode="decimal" />
            </Field>
          </div>
          {can("cost:view") && cost > 0 && (
            <p style={{ marginTop: 0 }}>
              <button type="button" className="link" onClick={() => void suggest()}>
                {tr("Suggest a price from the landed cost of {amount}", { amount: money(cost, currency) })}
              </button>
              {suggestion && <span className="muted"> · {suggestion}</span>}
            </p>
          )}
          {variant?.average_cost && can("cost:view") && (
            <p className="muted" style={{ fontSize: "0.85rem", margin: 0 }}>
              {tr("Average cost from deliveries: {amount}. Profit reports use this.", {
                amount: money(variant.average_cost, currency),
              })}
            </p>
          )}
        </div>

        <UnitOptions />
        {simple && (
          <PacksEditor
            drafts={packs}
            onChange={setPacks}
            unit={form.unit_of_measure || "pcs"}
            piecePrice={form.selling_price ? Number(form.selling_price) : null}
            currency={currency}
          />
        )}

        <div className="card">
          <div className="card-title">{tr("Stock control")}</div>
          <Toggle
            label={tr("Track stock for this product")}
            hint={tr("turn off for services")}
            checked={form.track_stock}
            onChange={(checked) => setForm((prev) => ({ ...prev, track_stock: checked }))}
          />
          <div className="grid">
            <Field label={tr("Minimum stock")} hint={tr("critical below this")}>
              <input value={form.min_stock} onChange={update("min_stock")} inputMode="decimal" />
            </Field>
            <Field label={tr("Reorder level")} hint={tr("warning below this")}>
              <input value={form.reorder_level} onChange={update("reorder_level")} inputMode="decimal" />
            </Field>
          </div>
          <Toggle
            label={tr("Active|product")}
            hint={tr("an inactive product cannot be sold but keeps its history")}
            checked={form.is_active}
            onChange={(checked) => setForm((prev) => ({ ...prev, is_active: checked }))}
          />
        </div>

        {picks && <RelatedPicks productId={product.id} picks={picks} onChange={setPicks} />}

        <div className="row">
          <button type="submit" disabled={busy || !canWrite || packProblem(packs) !== null}>
            {busy ? tr("Saving…") : tr("Save changes")}
          </button>
          <button type="button" className="secondary" onClick={onClose}>
            {tr("Cancel")}
          </button>
        </div>
      </form>
    </Drawer>
  );
}

/** The most products the owner may choose to show with one, as the server allows. */
const MAX_PICKS = 8;

/**
 * The products the owner chose to show with this one. They come first, in
 * this order: under it in the online shop, and at the till when the shop
 * turned that on. Without any, what sells with it and its category are shown.
 */
function RelatedPicks({
  productId,
  picks,
  onChange,
}: {
  productId: string;
  picks: RelatedPick[];
  onChange: (next: RelatedPick[]) => void;
}) {
  const [search, setSearch] = useState("");
  const [results, setResults] = useState<Product[]>([]);

  useEffect(() => {
    setResults([]);
    if (!search.trim()) return;
    let stale = false;
    const timer = setTimeout(() => {
      api
        .products({ q: search, limit: 10 })
        .then((page) => {
          if (!stale) setResults(page.items);
        })
        .catch(() => {
          if (!stale) setResults([]);
        });
    }, 200);
    return () => {
      stale = true;
      clearTimeout(timer);
    };
  }, [search]);

  const chosen = new Set(picks.map((pick) => pick.id));
  const options = results.filter((item) => item.id !== productId && !chosen.has(item.id)).slice(0, 6);
  const full = picks.length >= MAX_PICKS;

  function choose(item: Product) {
    onChange([...picks, { id: item.id, name: item.name }]);
    setSearch("");
  }

  return (
    <div className="card">
      <div className="card-title">{tr("Show with this product")}</div>
      <p className="muted" style={{ margin: "0 0 8px", fontSize: "0.85rem" }}>
        {tr("Optional. These come first, in this order: under it in the online shop, and at the till when that is turned on. Without any, what sells with it and the rest of its category are shown.")}
      </p>
      {picks.length > 0 && (
        <ol className="related-picks">
          {picks.map((pick) => (
            <li key={pick.id}>
              <span>{pick.name}</span>
              <button
                type="button"
                className="link"
                onClick={() => onChange(picks.filter((other) => other.id !== pick.id))}
              >
                {tr("Remove")}
              </button>
            </li>
          ))}
        </ol>
      )}
      {full ? (
        <p className="muted" style={{ margin: 0, fontSize: "0.85rem" }}>
          {tr("That is the most: {count}. Remove one to add another.", { count: String(MAX_PICKS) })}
        </p>
      ) : (
        <>
          <Field label={tr("Find a product")}>
            <input
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              onKeyDown={(e) => {
                // Enter picks the first match rather than saving the form.
                if (e.key !== "Enter") return;
                e.preventDefault();
                if (options[0]) choose(options[0]);
              }}
              placeholder={tr("Start typing…")}
            />
          </Field>
          {search && options.length > 0 && (
            <PickList>
              {options.map((item) => (
                <Pick
                  key={item.id}
                  name={item.name}
                  meta={item.category_name ?? undefined}
                  onPick={() => choose(item)}
                />
              ))}
            </PickList>
          )}
        </>
      )}
    </div>
  );
}

/** Upload → map columns → preview → confirm, with a result summary (PRD 8.3). */
function ImportWizard({ onDone }: { onDone: () => void }) {
  const [file, setFile] = useState<File | null>(null);
  const [uploadResult, setUploadResult] = useState<ImportUpload | null>(null);
  const [mapping, setMapping] = useState<Record<string, string>>({});
  const [preview, setPreview] = useState<ImportPreview | null>(null);
  const [skipErrors, setSkipErrors] = useState(true);
  const [result, setResult] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function uploadFile() {
    if (!file) return;
    setBusy(true);
    setError(null);
    try {
      const uploaded = await api.importUpload(file);
      setUploadResult(uploaded);
      setMapping(uploaded.suggested_mapping);
      setPreview(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not read the file")));
    } finally {
      setBusy(false);
    }
  }

  async function validate() {
    if (!uploadResult) return;
    setBusy(true);
    setError(null);
    try {
      const cleaned = Object.fromEntries(Object.entries(mapping).filter(([, v]) => v));
      setPreview(await api.importValidate(uploadResult.job_id, cleaned));
    } catch (cause) {
      setError(describeError(cause, tr("Could not check the file")));
    } finally {
      setBusy(false);
    }
  }

  async function commit() {
    if (!uploadResult) return;
    setBusy(true);
    setError(null);
    try {
      const done = await api.importCommit(uploadResult.job_id, skipErrors);
      setResult(
        done.skipped_rows
          ? tr("Imported {count} products. Skipped {skipped} rows with problems.", {
              count: done.created_products,
              skipped: done.skipped_rows,
            })
          : tr("Imported {count} products.", { count: done.created_products }),
      );
    } catch (cause) {
      setError(describeError(cause, tr("Could not import")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="card">
      <div className="card-title">{tr("Import products from a spreadsheet")}</div>
      <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
        {tr("Excel (.xlsx) or CSV, up to 5,000 rows. Nothing is saved until every row is checked.")}{" "}
        <button type="button" className="link" onClick={() => api.importTemplate().catch((c) => setError(describeError(c)))}>
          {tr("Download the template")}
        </button>
      </p>
      <Alert>{error}</Alert>

      {result ? (
        <>
          <Alert kind="ok">{result}</Alert>
          <button type="button" onClick={onDone}>
            {tr("Done")}
          </button>
        </>
      ) : !uploadResult ? (
        <div className="row">
          <FilePick
            label={file ? tr("Choose another file") : tr("Choose a file")}
            ariaLabel={file ? tr("Choose another file") : tr("Choose a file")}
            chosen={file ? file.name : null}
            accept=".xlsx,.csv,text/csv,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            onPick={setFile}
          />
          <button type="button" disabled={!file || busy} onClick={() => void uploadFile()}>
            {busy ? tr("Reading…") : tr("Upload")}
          </button>
        </div>
      ) : (
        <>
          <p className="muted" style={{ fontSize: "0.9rem" }}>
            {tr("{file}: {rows} rows. Match each column to a field; a product name is required.", {
              file: uploadResult.filename,
              rows: uploadResult.total_rows,
            })}
          </p>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>{tr("Column in your file")}</th>
                  <th>{tr("Becomes")}</th>
                </tr>
              </thead>
              <tbody>
                {uploadResult.detected_headers.filter(Boolean).map((header) => (
                  <tr key={header}>
                    <td>{header}</td>
                    <td>
                      <select
                        value={mapping[header] ?? ""}
                        onChange={(e) => setMapping((m) => ({ ...m, [header]: e.target.value }))}
                      >
                        <option value="">{tr("— ignore —")}</option>
                        {uploadResult.available_fields.map((field) => (
                          <option key={field.field} value={field.field}>
                            {field.label}
                            {field.required ? tr(" (required)") : ""}
                          </option>
                        ))}
                      </select>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <div className="row" style={{ marginTop: 10 }}>
            <button type="button" disabled={busy} onClick={() => void validate()}>
              {busy ? tr("Checking…") : tr("Check the rows")}
            </button>
            <button type="button" className="secondary" onClick={() => setUploadResult(null)}>
              {tr("Choose another file")}
            </button>
          </div>

          {preview && (
            <div style={{ marginTop: 14 }}>
              <div className="grid">
                <div className="stat">
                  <div className="label">{tr("Rows")}</div>
                  <div className="value">{preview.total_rows}</div>
                </div>
                <div className="stat">
                  <div className="label">{tr("Ready")}</div>
                  <div className="value">{preview.valid_rows}</div>
                </div>
                <div className={preview.error_rows ? "stat is-warn" : "stat"}>
                  <div className="label">{tr("Need attention")}</div>
                  <div className="value">{preview.error_rows}</div>
                </div>
              </div>
              {preview.issues.length > 0 && (
                <div className="table-wrap" style={{ marginTop: 10 }}>
                  <table>
                    <thead>
                      <tr>
                        <th>{tr("Row")}</th>
                        <th>{tr("Column")}</th>
                        <th>{tr("Problem")}</th>
                      </tr>
                    </thead>
                    <tbody>
                      {preview.issues.slice(0, 50).map((issue, index) => (
                        <tr key={`${issue.row_number}-${issue.code}-${index}`}>
                          <td className="num">{issue.row_number}</td>
                          <td className="muted">{issue.column ?? "—"}</td>
                          <td>{issue.message}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
              {preview.sample.length > 0 && (
                <p className="muted" style={{ fontSize: "0.85rem" }}>
                  {tr("First rows: {names}", { names: preview.sample.slice(0, 3).map((row) => row.name).join(", ") })}
                  {preview.sample.length > 3 ? ", …" : ""}
                </p>
              )}
              {preview.error_rows > 0 && (
                <Toggle
                  label={tr("Skip the rows with problems and import the rest")}
                  hint={tr("or fix the file and upload it again")}
                  checked={skipErrors}
                  onChange={setSkipErrors}
                />
              )}
              <button
                type="button"
                disabled={busy || preview.valid_rows === 0 || (preview.error_rows > 0 && !skipErrors)}
                onClick={() => void commit()}
              >
                {busy ? tr("Importing…") : countOf(preview.valid_rows, "Import 1 product", "Import {count} products")}
              </button>
            </div>
          )}
        </>
      )}
    </div>
  );
}
