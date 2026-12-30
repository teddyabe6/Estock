"use client";

/**
 * Stock: what is on hand, receiving from suppliers (with supplier credit),
 * adjustments, transfers between branches and the movement ledger (PRD 9,
 * 11.2, A3). Every change here is a traceable movement with a reason.
 */

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { Fragment, Suspense, useCallback, useEffect, useMemo, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { PurchaseForm } from "@/components/PurchaseForm";
import { ProductPicker, useLocations } from "@/components/StockPickers";
import {
  Alert,
  Badge,
  Empty,
  EthiopianDay,
  Field,
  FilterBar,
  GroupRow,
  nextOrder,
  ordering,
  PageHead,
  Pager,
  Picker,
  SortableHead,
  Tabs,
  type Ordering,
} from "@/components/ui";
import {
  api,
  type BranchStockSetup,
  type Category,
  type OpeningSheet,
  type Movement,
  type OverviewSort,
  type Page,
  type Product,
  type StockLevel,
  type StockLocation,
  type StockOverview,
  type StockSort,
  type Transfer,
  type TransferBranch,
} from "@/lib/api";
import { seesFiveItems } from "@/lib/five-items";
import { dateTime, quantity, serverNote, unitLabel, worstBranchStatus } from "@/lib/format";
import { nameOf } from "@/lib/goods";
import { describeError, useSession } from "@/lib/session";
import { countOf, english, translated, tr, trRich } from "@/lib/i18n";

const TABS = [
  "overview",
  "levels",
  "opening",
  "receive",
  "adjust",
  "transfers",
  "movements",
] as const;

type Tab = (typeof TABS)[number];

export default function StockPage() {
  return (
    <AppShell>
      <Suspense fallback={<p className="muted">{tr("Loading…")}</p>}>
        <Stock />
      </Suspense>
    </AppShell>
  );
}

function Stock() {
  const { can, canWrite, session } = useSession();
  const params = useSearchParams();
  const mayExport = can("report:inventory");
  const seesFive = seesFiveItems(can, canWrite);
  const [tab, setTab] = useState<Tab>(() => {
    // Any tab may be linked to, so a notification or a bookmark can point at
    // the ledger as readily as at the list.
    const asked = params.get("tab") as Tab | null;
    return asked && TABS.includes(asked) ? asked : "levels";
  });
  const [error, setError] = useState<string | null>(null);
  // null until the first answer comes back: "no branch needs counting" and
  // "we have not asked yet" are different things, and the guide must not open
  // on the wrong branch while it waits.
  const [awaiting, setAwaiting] = useState<BranchStockSetup[] | null>(null);
  // The cross-branch matrix only says anything when there is more than one
  // branch to compare, so a single-shop business never sees the tab.
  const manyBranches = (session?.branches.length ?? 0) > 1;
  const mayCount = canWrite && can("stock:adjust");

  const loadAwaiting = useCallback(() => {
    if (!can("stock:view")) {
      setAwaiting([]);
      return;
    }
    api.stockSetup().then(setAwaiting).catch(() => setAwaiting([]));
  }, [can]);

  useEffect(() => loadAwaiting(), [loadAwaiting]);

  const tabs = useMemo(
    () =>
      [
        { value: "overview" as const, label: tr("All branches"), show: manyBranches },
        { value: "levels" as const, label: tr("On hand"), show: true },
        // Offered while there is a branch to count, and whenever somebody has
        // followed a link here, so the guide is never a dead end.
        {
          value: "opening" as const,
          label: tr("Opening stock"),
          show: mayCount && ((awaiting?.length ?? 0) > 0 || tab === "opening"),
        },
        { value: "receive" as const, label: tr("New purchase"), show: canWrite && can("stock:receive") && can("purchase:create") },
        { value: "adjust" as const, label: tr("Adjust"), show: canWrite && can("stock:adjust") },
        { value: "transfers" as const, label: tr("Transfers"), show: can("stock:transfer") },
        { value: "movements" as const, label: tr("History"), show: true },
      ].filter((t) => t.show),
    [can, canWrite, manyBranches, mayCount, awaiting, tab],
  );

  return (
    <>
      <PageHead
        title={tr("Stock")}
        subtitle={tr("One ledger for the counter and the online shop")}
        actions={
          seesFive || mayExport ? (
            <>
              {seesFive && (
                <Link href="/stock/five" className="btn secondary sidebar-has-it">
                  {tr("Count five items")}
                </Link>
              )}
              {mayExport && (
                <button
                  type="button"
                  className="secondary"
                  onClick={() => api.exportStock().catch((c) => setError(describeError(c)))}
                >
                  {tr("Export CSV")}
                </button>
              )}
            </>
          ) : null
        }
      />
      <Alert>{error}</Alert>
      {mayCount && tab !== "opening" && awaiting && awaiting.length > 0 && (
        <div className="alert warn" role="status" style={{ marginBottom: 12 }}>
          <strong>
            {awaiting.length === 1
              ? tr("{branch} has no stock recorded yet.", { branch: awaiting[0].branch_name })
              : tr("{count} branches have no stock recorded yet.", { count: awaiting.length })}
          </strong>{" "}
          {tr("The products are already there — the quantities are not.")}{" "}
          <button type="button" className="link" onClick={() => setTab("opening")}>
            {tr("Record what is on the shelves")}
          </button>
        </div>
      )}
      <Tabs value={tab} options={tabs} onChange={setTab} />
      {tab === "overview" && <Overview />}
      {tab === "levels" && <Levels initialLow={params.get("view") === "low"} />}
      {tab === "opening" &&
        (awaiting === null ? (
          <p className="muted">{tr("Loading…")}</p>
        ) : (
          <Opening
            awaiting={awaiting}
            initialBranch={params.get("branch")}
            onRecorded={loadAwaiting}
          />
        ))}
      {tab === "receive" && <PurchaseForm onDone={() => setTab("movements")} />}
      {tab === "adjust" && <Adjust onDone={() => setTab("movements")} />}
      {tab === "transfers" && <Transfers />}
      {tab === "movements" && (
        <Movements
          initial={{
            productId: params.get("product") ?? "",
            branchId: params.get("branch") ?? "",
            reason: params.get("by_hand") ? BY_HAND : "",
            since: params.get("since") ?? "",
            until: params.get("until") ?? "",
          }}
        />
      )}
    </>
  );
}

// --------------------------------------------------------------------------- //
// Shared pickers
// --------------------------------------------------------------------------- //

/**
 * The shop's categories, for the filter and the headings.
 *
 * Fetched once per view that needs it and left empty on failure, because a
 * filter nobody can fill is worth hiding, not worth an error.
 */
function useCategories() {
  const [categories, setCategories] = useState<Category[]>([]);
  useEffect(() => {
    api
      .categories()
      .then((all) => setCategories(all.filter((c) => c.is_active)))
      .catch(() => setCategories([]));
  }, []);
  return categories;
}

/**
 * An order a list can be put in, as one choice.
 *
 * Column and direction together rather than two controls: "most held first"
 * is a thing somebody wants, where "total, descending" is two things they
 * have to assemble.
 */
const LEVEL_ORDERS: ReadonlyArray<Ordering<StockSort>> = [
  { value: "product", label: english("Product A–Z"), sort: "product", direction: "asc" },
  { value: "urgent", label: english("Most urgent"), sort: "status", direction: "asc" },
  { value: "fewest", label: english("Fewest on hand"), sort: "quantity", direction: "asc" },
  { value: "most", label: english("Most on hand"), sort: "quantity", direction: "desc" },
  { value: "branch", label: english("By branch"), sort: "branch", direction: "asc" },
  { value: "category", label: english("By category"), sort: "category", direction: "asc" },
];

const OVERVIEW_ORDERS: ReadonlyArray<Ordering<OverviewSort>> = [
  { value: "product", label: english("Product A–Z"), sort: "product", direction: "asc" },
  { value: "most", label: english("Most held"), sort: "total", direction: "desc" },
  { value: "fewest", label: english("Least held"), sort: "total", direction: "asc" },
  { value: "category", label: english("By category"), sort: "category", direction: "asc" },
];

/** The statuses worth filtering a stock list down to. */
const STATUS_FILTERS = [
  { value: "", label: english("Any status") },
  { value: "low", label: english("Needs attention") },
  { value: "out_of_stock", label: english("Out of stock") },
  { value: "critical", label: english("Critical") },
  { value: "warning", label: english("Warning") },
  { value: "ok", label: english("Ok") },
] as const;

// --------------------------------------------------------------------------- //
// Across every branch
// --------------------------------------------------------------------------- //

const OVERVIEW_PAGE = 100;

/**
 * One row per product, one column per branch: where the stock actually is,
 * rather than how much of it there is. The totals under the table cover the
 * whole catalogue, not just the page, so paging never changes the figure the
 * owner came for.
 */
function Overview() {
  const { session } = useSession();
  const categories = useCategories();
  const [data, setData] = useState<StockOverview | null>(null);
  const [branchId, setBranchId] = useState("");
  const [categoryId, setCategoryId] = useState("");
  const [search, setSearch] = useState("");
  const [order, setOrder] = useState("product");
  const [offset, setOffset] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);

  const chosen = ordering(OVERVIEW_ORDERS, order);

  // Narrowing the list invalidates where you were in it: page four of the
  // old answer is not page four of the new one.
  useEffect(() => {
    setOffset(0);
  }, [search, branchId, categoryId, order]);

  useEffect(() => {
    setLoading(true);
    const timer = setTimeout(() => {
      api
        .stockOverview({
          branch_id: branchId || undefined,
          category_id: categoryId || undefined,
          q: search || undefined,
          sort: chosen.sort,
          direction: chosen.direction,
          limit: OVERVIEW_PAGE,
          offset,
        })
        .then((result) => {
          setData(result);
          setError(null);
        })
        .catch((cause) => setError(describeError(cause, tr("Could not load the overview"))))
        .finally(() => setLoading(false));
    }, 200);
    return () => clearTimeout(timer);
  }, [branchId, categoryId, search, chosen.sort, chosen.direction, offset]);

  const branches = session?.branches ?? [];
  const shown = data?.branches ?? [];
  const columns = shown.length + 3;
  const narrowed = Boolean(search || categoryId || branchId);

  const headSort = (by: OverviewSort) => setOrder(nextOrder(OVERVIEW_ORDERS, chosen, by).value);

  return (
    <div className="card">
      <div className="card-title">{tr("Stock across the business")}</div>
      <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
        {tr("Every stocked product against every branch you can see. A branch that has nothing recorded yet still gets a column, holding zero.")}
      </p>
      <Alert>{error}</Alert>
      <FilterBar
        active={[branchId, categoryId, order === "product" ? "" : order].filter(Boolean).length}
        primary={
          <label className="field filter wide">
            <span>{tr("Search")}</span>
            <input
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder={tr("Product name…")}
            />
          </label>
        }
      >
        {branches.length > 1 && (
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
        <Picker label={tr("Order|sort")} value={order} onChange={setOrder} options={translated(OVERVIEW_ORDERS)} />
      </FilterBar>

      {data && data.rows.length === 0 && !loading ? (
        <Empty title={narrowed ? tr("Nothing matches that") : tr("No stocked products yet")}>
          <p>
            {narrowed
              ? tr("Try part of the product name, or widen the filters.")
              : tr("Add products, then record what each branch actually has.")}
          </p>
        </Empty>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <SortableHead
                  label={tr("Product")}
                  by="product"
                  sort={chosen.sort}
                  direction={chosen.direction}
                  onSort={headSort}
                  fold="title"
                />
                {shown.map((branch) => (
                  <th key={branch.branch_id} className="num" data-fold="fact">
                    {branch.name}
                  </th>
                ))}
                <SortableHead
                  label={tr("All branches")}
                  by="total"
                  className="num"
                  sort={chosen.sort}
                  direction={chosen.direction}
                  onSort={headSort}
                  fold="amount"
                />
                <th data-fold="status">{tr("Status")}</th>
              </tr>
            </thead>
            <tbody>
              {(data?.rows ?? []).map((row, index) => {
                const previous = index > 0 ? (data?.rows ?? [])[index - 1] : undefined;
                const heading =
                  chosen.sort === "category" &&
                  (index === 0 || previous?.category_name !== row.category_name)
                    ? (row.category_name ?? tr("No category"))
                    : null;
                return (
                  <Fragment key={row.variant_id}>
                    {heading && <GroupRow label={heading} span={columns} />}
                    <tr>
                      <td>
                        {row.name}
                        {row.sku && (
                          <div className="muted" style={{ fontSize: "0.8rem" }}>
                            {row.sku}
                          </div>
                        )}
                      </td>
                      {shown.map((branch) => {
                        const held = row.quantities[branch.branch_id] ?? "0";
                        // A branch that has never carried the line reads as
                        // a dash, not a nought: "we do not sell it" and "we
                        // have run out" are opposite things to act on, and
                        // only one of them is somebody's job today.
                        const carries =
                          !row.stocked_at?.length ||
                          row.stocked_at.includes(branch.branch_id);
                        return (
                          <td
                            key={branch.branch_id}
                            className={Number(held) === 0 ? "num muted" : "num"}
                            title={carries ? undefined : tr("Not stocked here")}
                            data-fold-as={carries ? undefined : "hide"}
                          >
                            {carries ? quantity(held) : "—"}
                          </td>
                        );
                      })}
                      <td className="num">
                        <strong>{quantity(row.total)}</strong>
                      </td>
                      <td
                        className="nowrap"
                        data-fold-as={worstBranchStatus(row) === "ok" ? "hide" : undefined}
                      >
                        {/* The worst shelf, not the business's total: the
                            row above already says how much there is in all,
                            and "ok" beside a column reading 6 is the sort
                            of thing that teaches people to ignore it. */}
                        <Badge status={worstBranchStatus(row)} />
                      </td>
                    </tr>
                  </Fragment>
                );
              })}
            </tbody>
            {data && (
              <tfoot>
                <tr>
                  <td>
                    {tr("Total held")}
                    <div className="muted" style={{ fontSize: "0.8rem" }}>
                      {countOf(data.total, "1 product", "{count} products")}
                    </div>
                  </td>
                  {shown.map((branch) => (
                    <td key={branch.branch_id} className="num">
                      {quantity(branch.total)}
                    </td>
                  ))}
                  <td className="num">
                    <strong>{quantity(data.grand_total)}</strong>
                  </td>
                  <td />
                </tr>
              </tfoot>
            )}
          </table>
        </div>
      )}

      {data && (
        <Pager
          total={data.total}
          limit={OVERVIEW_PAGE}
          offset={offset}
          onOffset={setOffset}
          noun={tr("products|count")}
        />
      )}
    </div>
  );
}

// --------------------------------------------------------------------------- //
// On hand
// --------------------------------------------------------------------------- //

const LEVELS_PAGE = 50;

/**
 * One row per product per branch: how much is on hand, and whether that is
 * enough (PRD 9).
 *
 * A shop with a few hundred products across a few branches has a few
 * thousand rows here, so the list is narrowed before it is read and read a
 * page at a time.  Grouping is done by asking the server for the rows in
 * that order and drawing a heading when the value changes, which is the
 * only kind of grouping that survives a page boundary.
 */
function Levels({ initialLow }: { initialLow: boolean }) {
  const { session } = useSession();
  const categories = useCategories();
  const [page, setPage] = useState<Page<StockLevel> | null>(null);
  const [search, setSearch] = useState("");
  const [branchId, setBranchId] = useState("");
  const [categoryId, setCategoryId] = useState("");
  const [status, setStatus] = useState(initialLow ? "low" : "");
  const [order, setOrder] = useState(initialLow ? "urgent" : "product");
  const [offset, setOffset] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);

  const chosen = ordering(LEVEL_ORDERS, order);
  const branches = session?.branches ?? [];

  useEffect(() => {
    setOffset(0);
  }, [search, branchId, categoryId, status, order]);

  useEffect(() => {
    setLoading(true);
    const timer = setTimeout(() => {
      api
        .stockLevels({
          q: search || undefined,
          branch_id: branchId || undefined,
          category_id: categoryId || undefined,
          status: status || undefined,
          sort: chosen.sort,
          direction: chosen.direction,
          limit: LEVELS_PAGE,
          offset,
        })
        .then((result) => {
          setPage(result);
          setError(null);
        })
        .catch((cause) => setError(describeError(cause, tr("Could not load stock"))))
        .finally(() => setLoading(false));
    }, 200);
    return () => clearTimeout(timer);
  }, [search, branchId, categoryId, status, chosen.sort, chosen.direction, offset]);

  const headSort = (by: StockSort) => setOrder(nextOrder(LEVEL_ORDERS, chosen, by).value);

  /** What a row sits under, when the list is grouped at all. */
  function grouped(row: StockLevel): string | null {
    if (chosen.sort === "branch") return row.branch_name ?? tr("No branch");
    if (chosen.sort === "category") return row.category_name ?? tr("No category");
    return null;
  }

  const rows = page?.items ?? [];
  const narrowed = Boolean(search || branchId || categoryId || status);

  return (
    <div className="card">
      <Alert>{error}</Alert>
      <FilterBar
        active={
          [branchId, categoryId, status, order === "product" ? "" : order].filter(Boolean)
            .length
        }
        primary={
          <label className="field filter wide">
            <span>{tr("Search")}</span>
            <input
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder={tr("Product name…")}
            />
          </label>
        }
      >
        {branches.length > 1 && (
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
        <Picker label={tr("Status")} value={status} onChange={setStatus} options={translated(STATUS_FILTERS)} />
        <Picker label={tr("Order|sort")} value={order} onChange={setOrder} options={translated(LEVEL_ORDERS)} />
      </FilterBar>

      {rows.length === 0 && !loading ? (
        <Empty title={narrowed ? tr("Nothing matches that") : tr("No stock recorded")}>
          <p>
            {narrowed
              ? tr("Widen the filters, or clear the search.")
              : tr("Add products with an opening quantity, or receive stock from a supplier.")}
          </p>
        </Empty>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <SortableHead
                  label={tr("Product")}
                  by="product"
                  sort={chosen.sort}
                  direction={chosen.direction}
                  onSort={headSort}
                  fold="title"
                />
                <SortableHead
                  label={tr("Branch")}
                  by="branch"
                  sort={chosen.sort}
                  direction={chosen.direction}
                  onSort={headSort}
                  fold="meta"
                />
                <SortableHead
                  label={tr("On hand")}
                  by="quantity"
                  className="num"
                  sort={chosen.sort}
                  direction={chosen.direction}
                  onSort={headSort}
                  fold="amount"
                />
                <th className="num" data-fold="fact">{tr("Min")}</th>
                <th className="num" data-fold="fact">{tr("Reorder at")}</th>
                <SortableHead
                  label={tr("Status")}
                  by="status"
                  sort={chosen.sort}
                  direction={chosen.direction}
                  onSort={headSort}
                  fold="status"
                />
              </tr>
            </thead>
            <tbody>
              {rows.map((row, index) => {
                const heading = grouped(row);
                const previous = index > 0 ? grouped(rows[index - 1]) : null;
                return (
                  <Fragment key={`${row.variant_id}-${row.branch_id}`}>
                    {heading && (index === 0 || heading !== previous) && (
                      <GroupRow label={heading} span={6} />
                    )}
                    <tr>
                      <td>
                        {row.name}
                        {row.category_name && chosen.sort !== "category" && (
                          <div className="muted" style={{ fontSize: "0.8rem" }}>
                            {row.category_name}
                          </div>
                        )}
                      </td>
                      {/* Under a branch heading the column would say it
                          again on every row. */}
                      <td className="muted" data-fold-as={row.branch_name ? undefined : "hide"}>
                        {chosen.sort === "branch" ? "" : (row.branch_name ?? "—")}
                      </td>
                      <td className="num">{quantity(row.quantity)}</td>
                      <td className="num muted">{quantity(row.min_stock)}</td>
                      <td className="num muted">{quantity(row.reorder_level)}</td>
                      <td className="nowrap" data-fold-as={row.status === "ok" ? "hide" : undefined}>
                        <Badge status={row.status} />
                      </td>
                    </tr>
                  </Fragment>
                );
              })}
            </tbody>
          </table>
        </div>
      )}

      {page && (
        <Pager
          total={page.total}
          limit={LEVELS_PAGE}
          offset={offset}
          onOffset={setOffset}
          noun={tr("lines|count")}
        />
      )}
    </div>
  );
}

// --------------------------------------------------------------------------- //
// Opening stock: what a branch actually has on its shelves
// --------------------------------------------------------------------------- //

const SHEET_PAGE = 100;

/**
 * A new branch starts with every product and none of the quantities. This asks
 * for the quantities, one shelf at a time: type what is there, and the ledger
 * gets the difference. Edits survive searching and paging, so a long catalogue
 * can be walked in whatever order the shelves are in and saved once.
 */
function Opening({
  awaiting,
  initialBranch,
  onRecorded,
}: {
  awaiting: BranchStockSetup[];
  initialBranch: string | null;
  onRecorded: () => void;
}) {
  const { session } = useSession();
  const branches = useMemo(() => session?.branches ?? [], [session]);
  const [branchId, setBranchId] = useState(
    () => initialBranch || awaiting[0]?.branch_id || branches[0]?.id || "",
  );
  const [sheet, setSheet] = useState<OpeningSheet | null>(null);
  const [counted, setCounted] = useState<Record<string, string>>({});
  const [loaded, setLoaded] = useState<Record<string, string>>({});
  const [search, setSearch] = useState("");
  const [offset, setOffset] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [submitKey, setSubmitKey] = useState(() => crypto.randomUUID());
  const [reloads, setReloads] = useState(0);

  useEffect(() => {
    if (!branchId && branches.length > 0) setBranchId(branches[0].id);
  }, [branches, branchId]);

  // A different branch is a different count; typed quantities do not carry over.
  useEffect(() => {
    setCounted({});
    setLoaded({});
    setOffset(0);
    setDone(null);
  }, [branchId]);

  useEffect(() => {
    if (!branchId) return;
    const timer = setTimeout(() => {
      api
        .openingSheet({ branch_id: branchId, q: search || undefined, limit: SHEET_PAGE, offset })
        .then((result) => {
          setSheet(result);
          setError(null);
          setLoaded((all) => ({
            ...all,
            ...Object.fromEntries(result.rows.map((row) => [row.variant_id, row.quantity])),
          }));
        })
        .catch((cause) => setError(describeError(cause, tr("Could not load the products"))));
    }, 200);
    return () => clearTimeout(timer);
  }, [branchId, search, offset, reloads]);

  // Quantities belong to the branch they were counted at. While the sheet on
  // screen is still another branch's, there is nothing safe to save.
  const ready = sheet !== null && sheet.branch_id === branchId;

  // Only what somebody actually typed, and only where it differs from what the
  // branch is already recorded as holding.
  const changes = Object.entries(counted).filter(([variantId, value]) => {
    if (value.trim() === "" || Number.isNaN(Number(value))) return false;
    return Number(value) !== Number(loaded[variantId] ?? "0");
  });

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (changes.length === 0 || !ready) return;
    setBusy(true);
    setError(null);
    try {
      const result = await api.recordOpeningStock({
        branch_id: branchId,
        lines: changes.map(([variant_id, quantity]) => ({ variant_id, quantity })),
        idempotency_key: submitKey,
      });
      const recorded = tr("Recorded {count} products at {branch}.", {
        count: result.recorded,
        branch: sheet?.branch_name ?? tr("this branch"),
      });
      setDone(
        result.unchanged > 0
          ? `${recorded} ${tr("{count} were already right.", { count: result.unchanged })}`
          : recorded,
      );
      setCounted({});
      setSubmitKey(crypto.randomUUID());
      setReloads((n) => n + 1);
      onRecorded();
    } catch (cause) {
      setError(describeError(cause, tr("Could not record the quantities")));
    } finally {
      setBusy(false);
    }
  }

  if (branches.length === 0) {
    return (
      <div className="card">
        <Alert kind="warn">{tr("No branch to count. Add one under Settings first.")}</Alert>
      </div>
    );
  }

  return (
    <form className="card" onSubmit={submit}>
      <div className="card-title">{tr("Record what is on the shelves")}</div>
      <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
        {tr("Type the quantity you can actually count for each product and leave the rest alone. Each figure becomes a stock movement with your name on it, so a mistake can be traced and corrected rather than overwritten.")}
      </p>
      <Alert>{error}</Alert>
      {done && (
        <div className="alert ok" role="status">
          {done}
        </div>
      )}

      <div className="row" style={{ marginBottom: 8 }}>
        <div style={{ minWidth: 180 }}>
          <Field label={tr("Branch")}>
            <select value={branchId} onChange={(e) => setBranchId(e.target.value)}>
              {branches.map((branch) => (
                <option key={branch.id} value={branch.id}>
                  {branch.name}
                  {awaiting.some((b) => b.branch_id === branch.id) ? tr(" — nothing recorded") : ""}
                </option>
              ))}
            </select>
          </Field>
        </div>
        <div style={{ flex: 1, minWidth: 180 }}>
          <Field label={tr("Find a product")} hint={tr("optional — typed quantities are kept")}>
            <input
              value={search}
              onChange={(e) => {
                setSearch(e.target.value);
                setOffset(0);
              }}
              placeholder={tr("Product name…")}
            />
          </Field>
        </div>
      </div>

      {ready && (
        <p className="muted" style={{ fontSize: "0.88rem", marginTop: 0 }}>
          {trRich("Recording at {branch} · {recorded} of {count} products have a quantity here", {
            branch: <strong>{sheet.location_name}</strong>,
            recorded: sheet.recorded,
            count: sheet.product_count,
          })}
        </p>
      )}

      {ready && sheet.rows.length === 0 ? (
        <Empty title={search ? tr("Nothing matches that") : tr("No products to count")}>
          <p>{search ? tr("Try part of the product name.") : tr("Add products to your catalogue first.")}</p>
        </Empty>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>{tr("Product")}</th>
                <th className="num">{tr("Recorded now")}</th>
                <th className="num">{tr("Counted|quantity")}</th>
              </tr>
            </thead>
            <tbody>
              {(ready ? sheet.rows : []).map((row) => (
                <tr key={row.variant_id}>
                  <td>
                    {row.name}
                    <div className="muted" style={{ fontSize: "0.8rem" }}>
                      {row.sku ? `${row.sku} · ` : ""}
                      {unitLabel(row.unit)}
                    </div>
                  </td>
                  <td className="num muted">{quantity(row.quantity)}</td>
                  <td className="num">
                    <input
                      style={{ width: 100, textAlign: "right" }}
                      inputMode="decimal"
                      aria-label={tr("How many {product} you counted", { product: row.name })}
                      placeholder={row.quantity}
                      value={counted[row.variant_id] ?? ""}
                      onChange={(e) =>
                        setCounted((all) => ({ ...all, [row.variant_id]: e.target.value }))
                      }
                    />
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {ready && sheet.total > SHEET_PAGE && (
        <div className="row" style={{ marginTop: 10, alignItems: "center" }}>
          <button
            type="button"
            className="secondary"
            disabled={offset === 0}
            onClick={() => setOffset((o) => Math.max(0, o - SHEET_PAGE))}
          >
            {tr("Previous")}
          </button>
          <span className="muted" style={{ fontSize: "0.88rem" }}>
            {tr("{first}–{last} of {total}", {
              first: offset + 1,
              last: Math.min(offset + SHEET_PAGE, sheet.total),
              total: sheet.total,
            })}
          </span>
          <button
            type="button"
            className="secondary"
            disabled={offset + SHEET_PAGE >= sheet.total}
            onClick={() => setOffset((o) => o + SHEET_PAGE)}
          >
            {tr("Next")}
          </button>
        </div>
      )}

      <div className="row" style={{ marginTop: 12 }}>
        <button type="submit" disabled={busy || !ready || changes.length === 0}>
          {busy
            ? tr("Saving…")
            : !ready
              ? tr("Loading…")
              : changes.length === 0
                ? tr("Nothing to save yet")
                : countOf(changes.length, "Save 1 quantity", "Save {count} quantities")}
        </button>
        {changes.length > 0 && (
          <button type="button" className="secondary" onClick={() => setCounted({})}>
            {tr("Clear what I typed")}
          </button>
        )}
      </div>
    </form>
  );
}

// --------------------------------------------------------------------------- //
// Adjustments (damage, loss, corrections)
// --------------------------------------------------------------------------- //

function Adjust({ onDone }: { onDone: () => void }) {
  const locations = useLocations();
  const [product, setProduct] = useState<Product | null>(null);
  const [locationId, setLocationId] = useState("");
  const [direction, setDirection] = useState<"remove" | "add">("remove");
  const [reason, setReason] = useState("damage");
  const [qty, setQty] = useState("1");
  const [note, setNote] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (!locationId && locations.length > 0) setLocationId(locations[0].id);
  }, [locations, locationId]);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (!product) return;
    setBusy(true);
    setError(null);
    try {
      const signed = direction === "remove" ? `-${qty}` : qty;
      const movement = await api.adjustStock({
        variant_id: product.variants[0].id,
        location_id: locationId,
        quantity: signed,
        reason: direction === "add" ? "adjustment" : reason,
        note,
      });
      setDone(
        tr("Recorded. {product} is now {quantity} here.", {
          product: product.name,
          quantity: quantity(movement.balance_after),
        }),
      );
      setProduct(null);
      setQty("1");
      setNote("");
    } catch (cause) {
      setError(describeError(cause, tr("Could not record the adjustment")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <form className="card" onSubmit={submit}>
      <div className="card-title">{tr("Adjust stock")}</div>
      <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
        {tr("For damage, loss and corrections. Sales, receipts and transfers have their own screens so the ledger says why each unit moved. Every adjustment is audited.")}
      </p>
      <Alert>{error}</Alert>
      {done && (
        <Alert kind="ok">
          {done}{" "}
          <button type="button" className="link" onClick={onDone}>
            {tr("See the movements →")}
          </button>
        </Alert>
      )}
      {product ? (
        <p>
          <strong>{nameOf(product)}</strong>{" "}
          <button type="button" className="link" onClick={() => setProduct(null)}>
            {tr("change")}
          </button>
        </p>
      ) : (
        <ProductPicker
          onPick={(p) => {
            setProduct(p);
            setDone(null);
          }}
          label={tr("Product")}
        />
      )}
      <div className="grid">
        {locations.length > 1 && (
          <Field label={tr("Location")}>
            <select value={locationId} onChange={(e) => setLocationId(e.target.value)}>
              {locations.map((l) => (
                <option key={l.id} value={l.id}>
                  {l.name}
                </option>
              ))}
            </select>
          </Field>
        )}
        <Field label={tr("Direction")}>
          <select value={direction} onChange={(e) => setDirection(e.target.value as "remove" | "add")}>
            <option value="remove">{tr("Remove from stock")}</option>
            <option value="add">{tr("Add to stock (correction)")}</option>
          </select>
        </Field>
        {direction === "remove" && (
          <Field label={tr("Reason")}>
            <select value={reason} onChange={(e) => setReason(e.target.value)}>
              <option value="damage">{tr("Damaged")}</option>
              <option value="loss">{tr("Lost or stolen")}</option>
              <option value="adjustment">{tr("Correction")}</option>
            </select>
          </Field>
        )}
        <Field label={tr("Quantity")}>
          <input value={qty} onChange={(e) => setQty(e.target.value)} inputMode="decimal" required />
        </Field>
      </div>
      <Field label={tr("Note")} hint={tr("required — say what happened")}>
        <input value={note} onChange={(e) => setNote(e.target.value)} minLength={3} required />
      </Field>
      <button type="submit" disabled={busy || !product}>
        {busy ? tr("Saving…") : tr("Record adjustment")}
      </button>
    </form>
  );
}

// --------------------------------------------------------------------------- //
// Between branches: sending stock, and asking for it
// --------------------------------------------------------------------------- //

type Decision = { transfer: Transfer; action: "approve" | "reject" | "cancel" };

/**
 * One list for both directions. A branch with stock to spare sends it; a branch
 * that has run out asks, and the owner decides. Requests and transfers are the
 * same record at different stages, so what was asked for, allowed, refused and
 * actually moved reads as a single history.
 */
function Transfers() {
  const { can, canWrite } = useSession();
  const locations = useLocations();
  const [branches, setBranches] = useState<TransferBranch[]>([]);
  const [transfers, setTransfers] = useState<Transfer[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [form, setForm] = useState<"none" | "request" | "send">("none");
  const [receiving, setReceiving] = useState<Transfer | null>(null);
  const [decision, setDecision] = useState<Decision | null>(null);
  const mayMove = canWrite && can("stock:transfer");
  const mayDecide = canWrite && can("stock:transfer_approve");

  const load = useCallback(async () => {
    try {
      setTransfers(await api.transfers({ limit: 200 }));
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not load transfers")));
    }
  }, []);

  useEffect(() => {
    void load();
    if (can("stock:transfer")) {
      api.transferBranches().then(setBranches).catch(() => setBranches([]));
    }
  }, [load, can]);

  const mine = new Set(branches.filter((b) => b.is_mine).map((b) => b.branch_id));
  const isMine = (branchId: string | null) => branchId === null || mine.has(branchId);
  const toDecide = mayDecide ? transfers.filter((t) => t.status === "requested") : [];
  // An approved request is the asking branch's to take up or turn down.
  const toAccept = transfers.filter(
    (t) => t.status === "approved" && (t.to_branch_id === null || mine.has(t.to_branch_id)),
  );

  async function act(action: () => Promise<unknown>) {
    try {
      await action();
      setReceiving(null);
      setDecision(null);
      await load();
    } catch (cause) {
      setError(describeError(cause, tr("Could not update the transfer")));
    }
  }

  const where = (transfer: Transfer) =>
    `${transfer.from_branch_name ?? transfer.from_location_name ?? "…"} → ${
      transfer.to_branch_name ?? transfer.to_location_name ?? "…"
    }`;

  const lines = (transfer: Transfer) =>
    transfer.lines.map((line) => (
      <div key={line.id} style={{ fontSize: "0.88rem" }}>
        {line.name ?? tr("Product")} × {quantity(line.quantity_sent)}
        {line.quantity_received !== null && line.quantity_received !== line.quantity_sent && (
          <span className="badge warn" style={{ marginLeft: 6 }}>
            {tr("received {quantity}", { quantity: quantity(line.quantity_received) })}
          </span>
        )}
      </div>
    ));

  return (
    <>
      <Alert>{error}</Alert>
      {mayMove && form === "none" && (
        <div className="row" style={{ marginBottom: 12 }}>
          <button type="button" onClick={() => setForm("request")}>
            {tr("Ask another branch for stock")}
          </button>
          <button type="button" className="secondary" onClick={() => setForm("send")}>
            {tr("Send stock to another branch")}
          </button>
        </div>
      )}
      {form === "request" && (
        <RequestStock
          branches={branches}
          onDone={(saved) => {
            setForm("none");
            if (saved) void load();
          }}
        />
      )}
      {form === "send" && (
        <NewTransfer
          locations={locations}
          onDone={() => {
            setForm("none");
            void load();
          }}
        />
      )}
      {receiving && (
        <ReceiveTransfer
          transfer={receiving}
          onSubmit={(received) => act(() => api.receiveTransfer(receiving.id, received))}
          onCancel={() => setReceiving(null)}
        />
      )}
      {decision && (
        <DecisionForm
          decision={decision}
          onSubmit={(note) =>
            act(() => {
              if (decision.action === "approve") return api.approveTransfer(decision.transfer.id, note);
              if (decision.action === "reject") return api.rejectTransfer(decision.transfer.id, note);
              return api.cancelTransfer(decision.transfer.id, note);
            })
          }
          onCancel={() => setDecision(null)}
        />
      )}

      {toDecide.length > 0 && (
        <div className="card">
          <div className="card-title">{tr("Waiting for your decision ({count})", { count: toDecide.length })}</div>
          <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
            {tr("Approving does not move anything yet — the branch that asked still has to accept.")}
          </p>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th data-fold="meta">{tr("Reference")}</th>
                  <th data-fold="title">{tr("From → to")}</th>
                  <th data-fold="body">{tr("Asked for")}</th>
                  <th data-fold="body">{tr("Why")}</th>
                  <th data-fold="actions" />
                </tr>
              </thead>
              <tbody>
                {toDecide.map((transfer) => (
                  <tr key={transfer.id}>
                    <td className="nowrap">{transfer.reference}</td>
                    <td>{where(transfer)}</td>
                    <td>{lines(transfer)}</td>
                    <td className="muted">
                      {transfer.note ?? "—"}
                      <div style={{ fontSize: "0.8rem" }}>
                        {transfer.requested_by_name ?? tr("someone")}
                        {transfer.requested_at ? `, ${dateTime(transfer.requested_at)}` : ""}
                      </div>
                    </td>
                    <td className="num nowrap">
                      <button
                        type="button"
                        className="link"
                        onClick={() => setDecision({ transfer, action: "approve" })}
                      >
                        {tr("Approve")}
                      </button>
                      <span className="muted sep"> · </span>
                      <button
                        type="button"
                        className="link"
                        onClick={() => setDecision({ transfer, action: "reject" })}
                      >
                        {tr("Reject")}
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {mayMove && toAccept.length > 0 && (
        <div className="card">
          <div className="card-title">{tr("Approved — yours to accept ({count})", { count: toAccept.length })}</div>
          <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
            {tr("Accepting moves the stock now: it leaves the other branch and arrives at yours in one step. Turn it down instead if you no longer need it.")}
          </p>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th data-fold="meta">{tr("Reference")}</th>
                  <th data-fold="title">{tr("From → to")}</th>
                  <th>{tr("Approved")}</th>
                  <th data-fold="actions" />
                </tr>
              </thead>
              <tbody>
                {toAccept.map((transfer) => (
                  <tr key={transfer.id}>
                    <td className="nowrap">{transfer.reference}</td>
                    <td>
                      {where(transfer)}
                      {lines(transfer)}
                    </td>
                    <td className="muted">
                      {transfer.decided_by_name ?? "—"}
                      {transfer.decided_at && (
                        <div style={{ fontSize: "0.8rem" }}>{dateTime(transfer.decided_at)}</div>
                      )}
                      {transfer.decision_note && (
                        <div style={{ fontSize: "0.8rem" }}>{transfer.decision_note}</div>
                      )}
                    </td>
                    <td className="num nowrap">
                      <button
                        type="button"
                        className="link"
                        onClick={() => act(() => api.acceptTransfer(transfer.id))}
                      >
                        {tr("Accept")}
                      </button>
                      <span className="muted sep"> · </span>
                      <button
                        type="button"
                        className="link"
                        onClick={() => setDecision({ transfer, action: "cancel" })}
                      >
                        {tr("Turn down")}
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}

      <div className="card">
        <div className="card-title">{tr("Transfers and requests")}</div>
        <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
          {tr("Everything asked for, allowed, refused and moved between branches. Stock sent the other way — by a branch with some to spare — leaves on dispatch and arrives on receipt, and anything received short is posted as a loss so every unit is accounted for.")}
        </p>
        {transfers.length === 0 ? (
          <Empty title={tr("Nothing between branches yet")} />
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th data-fold="meta">{tr("Reference")}</th>
                  <th data-fold="title">{tr("From → to")}</th>
                  <th data-fold="body">{tr("Lines")}</th>
                  <th data-fold="status">{tr("Status")}</th>
                  <th data-fold="actions" />
                </tr>
              </thead>
              <tbody>
                {transfers.map((transfer) => (
                  <tr key={transfer.id}>
                    <td className="nowrap">{transfer.reference}</td>
                    <td>{where(transfer)}</td>
                    <td>{lines(transfer)}</td>
                    <td className="nowrap">
                      <Badge status={transfer.status} />
                      {transfer.decision_note && (
                        <div className="muted" style={{ fontSize: "0.8rem" }}>
                          {transfer.decision_note}
                        </div>
                      )}
                    </td>
                    <td className="num nowrap">
                      {/* Sending is for the branch the stock leaves, and saying
                          what arrived is for the branch it reaches.  The server
                          refuses anybody else, so they are not offered it. */}
                      {mayMove && transfer.status === "draft" && isMine(transfer.from_branch_id) && (
                        <button
                          type="button"
                          className="link"
                          onClick={() => act(() => api.dispatchTransfer(transfer.id))}
                        >
                          {tr("Dispatch")}
                        </button>
                      )}
                      {mayMove && transfer.status === "dispatched" && isMine(transfer.to_branch_id) && (
                        <button type="button" className="link" onClick={() => setReceiving(transfer)}>
                          {tr("Receive")}
                        </button>
                      )}
                      {/* An approved request is called off from its own panel
                          above, where "turn down" is the word for it. */}
                      {mayMove && (transfer.status === "draft" || transfer.status === "requested") && (
                        <>
                          {transfer.status === "draft" && isMine(transfer.from_branch_id) && (
                            <span className="muted sep"> · </span>
                          )}
                          <button
                            type="button"
                            className="link"
                            onClick={() => setDecision({ transfer, action: "cancel" })}
                          >
                            {tr("Cancel")}
                          </button>
                        </>
                      )}
                    </td>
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

/** Ask another branch for stock: source, products, quantities and why. */
function RequestStock({
  branches,
  onDone,
}: {
  branches: TransferBranch[];
  onDone: (saved: boolean) => void;
}) {
  const ours = useMemo(
    () => branches.filter((b) => b.is_mine && b.location_id),
    [branches],
  );
  const [to, setTo] = useState("");
  const [from, setFrom] = useState("");
  const [lines, setLines] = useState<Array<{ variantId: string; name: string; quantity: string }>>([]);
  const [note, setNote] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    setTo((current) => current || ours[0]?.branch_id || "");
  }, [ours]);

  // You cannot ask a branch for stock it would be sending to itself.
  const sources = useMemo(
    () => branches.filter((b) => b.branch_id !== to && b.location_id),
    [branches, to],
  );
  useEffect(() => {
    setFrom((current) =>
      sources.some((b) => b.branch_id === current) ? current : sources[0]?.branch_id || "",
    );
  }, [sources]);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    const source = branches.find((b) => b.branch_id === from);
    const destination = branches.find((b) => b.branch_id === to);
    if (!source?.location_id || !destination?.location_id) return;
    setBusy(true);
    setError(null);
    try {
      await api.requestTransfer({
        from_location_id: source.location_id,
        to_location_id: destination.location_id,
        lines: lines.map((l) => ({ variant_id: l.variantId, quantity: l.quantity })),
        note: note || undefined,
      });
      onDone(true);
    } catch (cause) {
      setError(describeError(cause, tr("Could not send the request")));
    } finally {
      setBusy(false);
    }
  }

  if (branches.length < 2 || ours.length === 0) {
    return (
      <div className="card">
        <Alert kind="warn">
          {tr("A request needs two branches, one of them yours. Add a branch under Settings first.")}
        </Alert>
        <button type="button" className="secondary" onClick={() => onDone(false)}>
          {tr("Close")}
        </button>
      </div>
    );
  }

  return (
    <form className="card" onSubmit={submit}>
      <div className="card-title">{tr("Ask another branch for stock")}</div>
      <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
        {tr("Ask for what you need. Nothing moves until the owner approves it and you accept — and whoever decides can see what every branch holds, so you do not have to.")}
      </p>
      <Alert>{error}</Alert>
      <div className="grid">
        <Field label={tr("Ask")}>
          <select value={from} onChange={(e) => setFrom(e.target.value)}>
            {sources.map((branch) => (
              <option key={branch.branch_id} value={branch.branch_id}>
                {branch.branch_name}
              </option>
            ))}
          </select>
        </Field>
        <Field label={tr("For")}>
          <select value={to} onChange={(e) => setTo(e.target.value)}>
            {ours.map((branch) => (
              <option key={branch.branch_id} value={branch.branch_id}>
                {branch.branch_name}
              </option>
            ))}
          </select>
        </Field>
      </div>
      <ProductPicker
        onPick={(product) => {
          const variant = product.variants[0];
          if (variant && !lines.some((l) => l.variantId === variant.id)) {
            setLines((all) => [
              ...all,
              { variantId: variant.id, name: nameOf(product), quantity: "1" },
            ]);
          }
        }}
      />
      {lines.map((line) => (
        <div key={line.variantId} className="row" style={{ marginBottom: 8 }}>
          <span style={{ flex: 1 }}>{line.name}</span>
          <input
            style={{ width: 100, textAlign: "right" }}
            inputMode="decimal"
            aria-label={tr("How many {product}", { product: line.name })}
            value={line.quantity}
            onChange={(e) =>
              setLines((all) =>
                all.map((l) =>
                  l.variantId === line.variantId ? { ...l, quantity: e.target.value } : l,
                ),
              )
            }
          />
          <button
            type="button"
            className="link"
            onClick={() => setLines((all) => all.filter((l) => l.variantId !== line.variantId))}
          >
            {tr("Remove")}
          </button>
        </div>
      ))}
      <Field label={tr("Why you need it")} hint={tr("optional, but it is what the owner reads")}>
        <input
          value={note}
          onChange={(e) => setNote(e.target.value)}
          placeholder={tr("e.g. sold out before lunch")}
        />
      </Field>
      <div className="row">
        <button type="submit" disabled={busy || lines.length === 0 || !from || from === to}>
          {busy ? tr("Sending…") : tr("Send the request")}
        </button>
        <button type="button" className="secondary" onClick={() => onDone(false)}>
          {tr("Cancel")}
        </button>
      </div>
    </form>
  );
}

/** The note that goes with a decision. A refusal needs one; the rest may have one. */
function DecisionForm({
  decision,
  onSubmit,
  onCancel,
}: {
  decision: Decision;
  onSubmit: (note: string) => Promise<void>;
  onCancel: () => void;
}) {
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const required = decision.action === "reject";
  const reference = decision.transfer.reference;
  const titles = {
    approve: tr("Approve {reference}", { reference }),
    reject: tr("Turn down {reference}", { reference }),
    cancel: tr("Cancel {reference}", { reference }),
  };
  const hints = {
    approve: tr("Nothing moves yet — the branch that asked still has to accept."),
    reject: tr("Say why. Whoever asked will read it."),
    cancel: tr("Nothing has moved, so nothing is reversed."),
  };

  return (
    <form
      className="card"
      onSubmit={(event) => {
        event.preventDefault();
        setBusy(true);
        void onSubmit(note).finally(() => setBusy(false));
      }}
    >
      <div className="card-title">{titles[decision.action]}</div>
      <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
        {hints[decision.action]}
      </p>
      <Field label={required ? tr("Reason") : tr("Note")} hint={required ? undefined : tr("optional")}>
        <input value={note} onChange={(e) => setNote(e.target.value)} autoFocus />
      </Field>
      <div className="row">
        <button type="submit" disabled={busy || (required && !note.trim())}>
          {busy ? tr("Saving…") : titles[decision.action]}
        </button>
        <button type="button" className="secondary" onClick={onCancel}>
          {tr("Back")}
        </button>
      </div>
    </form>
  );
}

function NewTransfer({ locations, onDone }: { locations: StockLocation[]; onDone: () => void }) {
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [lines, setLines] = useState<Array<{ variantId: string; name: string; quantity: string }>>([]);
  const [note, setNote] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (locations.length > 1) {
      setFrom((f) => f || locations[0].id);
      setTo((t) => t || locations[1].id);
    }
  }, [locations]);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await api.createTransfer({
        from_location_id: from,
        to_location_id: to,
        lines: lines.map((l) => ({ variant_id: l.variantId, quantity: l.quantity })),
        note: note || undefined,
      });
      onDone();
    } catch (cause) {
      setError(describeError(cause, tr("Could not create the transfer")));
    } finally {
      setBusy(false);
    }
  }

  if (locations.length < 2) {
    return (
      <div className="card">
        <Alert kind="warn">{tr("A transfer needs two locations. Add a branch under Settings first.")}</Alert>
      </div>
    );
  }

  return (
    <form className="card" onSubmit={submit}>
      <div className="card-title">{tr("New transfer")}</div>
      <Alert>{error}</Alert>
      <div className="grid">
        <Field label={tr("From")}>
          <select value={from} onChange={(e) => setFrom(e.target.value)}>
            {locations.map((l) => (
              <option key={l.id} value={l.id}>
                {l.name}
              </option>
            ))}
          </select>
        </Field>
        <Field label={tr("To")}>
          <select value={to} onChange={(e) => setTo(e.target.value)}>
            {locations.map((l) => (
              <option key={l.id} value={l.id}>
                {l.name}
              </option>
            ))}
          </select>
        </Field>
      </div>
      <ProductPicker
        onPick={(p) => {
          const v = p.variants[0];
          if (v && !lines.some((l) => l.variantId === v.id)) setLines((all) => [...all, { variantId: v.id, name: nameOf(p), quantity: "1" }]);
        }}
      />
      {lines.map((line) => (
        <div key={line.variantId} className="row" style={{ marginBottom: 8 }}>
          <span style={{ flex: 1 }}>{line.name}</span>
          <input
            style={{ width: 100, textAlign: "right" }}
            inputMode="decimal"
            value={line.quantity}
            onChange={(e) => setLines((all) => all.map((l) => (l.variantId === line.variantId ? { ...l, quantity: e.target.value } : l)))}
          />
          <button type="button" className="link" onClick={() => setLines((all) => all.filter((l) => l.variantId !== line.variantId))}>
            {tr("Remove")}
          </button>
        </div>
      ))}
      <Field label={tr("Note")} hint={tr("optional")}>
        <input value={note} onChange={(e) => setNote(e.target.value)} />
      </Field>
      <div className="row">
        <button type="submit" disabled={busy || lines.length === 0 || from === to}>
          {busy ? tr("Saving…") : tr("Save as draft")}
        </button>
        <button type="button" className="secondary" onClick={onDone}>
          {tr("Cancel")}
        </button>
      </div>
    </form>
  );
}

function ReceiveTransfer({
  transfer,
  onSubmit,
  onCancel,
}: {
  transfer: Transfer;
  onSubmit: (received: Record<string, string>) => Promise<void>;
  onCancel: () => void;
}) {
  const [received, setReceived] = useState<Record<string, string>>(
    Object.fromEntries(transfer.lines.map((l) => [l.id, l.quantity_sent])),
  );
  const [busy, setBusy] = useState(false);

  return (
    <form
      className="card"
      onSubmit={(event) => {
        event.preventDefault();
        setBusy(true);
        void onSubmit(received).finally(() => setBusy(false));
      }}
    >
      <div className="card-title">Receive {transfer.reference}</div>
      <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
        {tr("Enter what actually arrived. Less than was sent is recorded as a loss in transit.")}
      </p>
      {transfer.lines.map((line) => (
        <div key={line.id} className="row" style={{ marginBottom: 8 }}>
          <span style={{ flex: 1 }}>
            {line.name ?? tr("Product")}{" "}
            <span className="muted">{tr("(sent {quantity})", { quantity: quantity(line.quantity_sent) })}</span>
          </span>
          <input
            style={{ width: 110, textAlign: "right" }}
            inputMode="decimal"
            value={received[line.id]}
            onChange={(e) => setReceived((all) => ({ ...all, [line.id]: e.target.value }))}
          />
        </div>
      ))}
      <div className="row">
        <button type="submit" disabled={busy}>
          {busy ? tr("Saving…") : tr("Confirm receipt")}
        </button>
        <button type="button" className="secondary" onClick={onCancel}>
          {tr("Cancel")}
        </button>
      </div>
    </form>
  );
}

// --------------------------------------------------------------------------- //
// The ledger
// --------------------------------------------------------------------------- //

const LEDGER_PAGE = 50;

/** Not one reason but a few: whatever moved because somebody said so. */
const BY_HAND = "by_hand";

/** Why stock moved, as a shopkeeper would say it. */
const LEDGER_REASONS = [
  { value: "", label: english("Any reason") },
  { value: BY_HAND, label: english("Changed by hand") },
  { value: "sale", label: english("Sold") },
  { value: "sale_return", label: english("Came back") },
  { value: "sale_void", label: english("Sale voided") },
  { value: "purchase", label: english("Received|delivery") },
  { value: "purchase_return", label: english("Returned to supplier") },
  { value: "transfer_out", label: english("Sent to a branch") },
  { value: "transfer_in", label: english("Had from a branch") },
  { value: "count_adjustment", label: english("Counted") },
  { value: "adjustment", label: english("Adjusted") },
  { value: "damage", label: english("Damaged") },
  { value: "loss", label: english("Lost") },
  { value: "opening", label: english("Opening stock") },
] as const;

/**
 * The stock ledger: every change, with who, when and why (PRD 9).
 *
 * Never trimmed and never reordered — an append-only record read newest
 * first — so the only way through it is to narrow it and page it.  The
 * names come from the server: resolving them here would mean holding the
 * whole catalogue, and a catalogue fetched one page deep mislabels
 * everything past it.
 */
function Movements({
  initial,
}: {
  /** What a link here asked for, as the evening message's does. */
  initial: { productId: string; branchId: string; reason: string; since: string; until: string };
}) {
  const { session } = useSession();
  const [page, setPage] = useState<Page<Movement> | null>(null);
  // One product's, where a link asked for it: what happened to it.
  const [productId, setProductId] = useState(initial.productId);
  const [branchId, setBranchId] = useState(initial.branchId);
  const [reason, setReason] = useState(initial.reason);
  const [since, setSince] = useState(initial.since);
  const [until, setUntil] = useState(initial.until);
  const [offset, setOffset] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);

  const branches = session?.branches ?? [];

  useEffect(() => {
    setOffset(0);
  }, [productId, branchId, reason, since, until]);

  useEffect(() => {
    setLoading(true);
    api
      .movements({
        product_id: productId || undefined,
        branch_id: branchId || undefined,
        ...(reason === BY_HAND ? { by_hand: true } : { reason: reason || undefined }),
        since: since || undefined,
        until: until || undefined,
        limit: LEDGER_PAGE,
        offset,
      })
      .then((result) => {
        setPage(result);
        setError(null);
      })
      .catch((cause) => setError(describeError(cause, tr("Could not load the ledger"))))
      .finally(() => setLoading(false));
  }, [productId, branchId, reason, since, until, offset]);

  const rows = page?.items ?? [];
  const narrowed = Boolean(productId || branchId || reason || since || until);

  return (
    <div className="card">
      <div className="card-title">{tr("Movements")}</div>
      <p className="muted" style={{ marginTop: 0, fontSize: "0.9rem" }}>
        {tr("Every change to stock, newest first. Nothing here is edited or removed — a mistake is corrected by a movement that undoes it, and both stay on the record.")}
      </p>
      <Alert>{error}</Alert>
      <FilterBar active={[branchId, reason, since, until].filter(Boolean).length}>
        {branches.length > 1 && (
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
        <Picker label={tr("Reason")} value={reason} onChange={setReason} options={translated(LEDGER_REASONS)} />
        <label className="field filter">
          <span>{tr("From|date")}</span>
          <input type="date" value={since} max={until || undefined} onChange={(e) => setSince(e.target.value)} />
          <EthiopianDay value={since} />
        </label>
        <label className="field filter">
          <span>{tr("To|date")}</span>
          <input type="date" value={until} min={since || undefined} onChange={(e) => setUntil(e.target.value)} />
          <EthiopianDay value={until} />
        </label>
        {narrowed && (
          <button
            type="button"
            className="secondary"
            onClick={() => {
              setProductId("");
              setBranchId("");
              setReason("");
              setSince("");
              setUntil("");
            }}
          >
            {tr("Clear")}
          </button>
        )}
      </FilterBar>
      {productId && rows[0]?.product_name && (
        <p className="filter-note">
          {tr("Only {name}", { name: rows[0].product_name })}{" "}
          <button type="button" className="link" onClick={() => setProductId("")}>
            {tr("Show all products")}
          </button>
        </p>
      )}

      {rows.length === 0 && !loading ? (
        <Empty title={narrowed ? tr("Nothing moved in that window") : tr("Nothing has moved yet")}>
          {narrowed ? <p>{tr("Widen the dates, or clear the filters.")}</p> : undefined}
        </Empty>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th data-fold="meta">{tr("When")}</th>
                <th data-fold="title">{tr("Product")}</th>
                {branches.length > 1 && <th data-fold="note">{tr("Branch")}</th>}
                <th data-fold="status">{tr("Reason")}</th>
                <th className="num" data-fold="amount">{tr("Change|quantity")}</th>
                <th className="num" data-fold="fact">{tr("After")}</th>
                <th data-fold="note">{tr("Who")}</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((m) => (
                <tr key={m.id}>
                  <td className="muted nowrap">{dateTime(m.occurred_at)}</td>
                  <td>
                    {m.product_name ?? tr("Product")}
                    {m.note && (
                      <div className="muted" style={{ fontSize: "0.8rem" }}>
                        {serverNote(m.note)}
                      </div>
                    )}
                  </td>
                  {branches.length > 1 && (
                    <td className="muted" data-fold-as={m.branch_name ? undefined : "hide"}>
                      {m.branch_name ?? "—"}
                    </td>
                  )}
                  <td className="nowrap">
                    <Badge status={m.reason} />
                  </td>
                  <td className="num">
                    {Number(m.quantity) > 0 ? "+" : ""}
                    {quantity(m.quantity)}
                  </td>
                  <td className="num muted">{quantity(m.balance_after)}</td>
                  <td className="muted nowrap" data-fold-as={m.by_name ? undefined : "hide"}>
                    {m.by_name ?? "—"}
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
          limit={LEDGER_PAGE}
          offset={offset}
          onOffset={setOffset}
          noun={tr("movements|count")}
        />
      )}
    </div>
  );
}
