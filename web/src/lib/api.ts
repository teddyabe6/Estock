/**
 * Typed client for the Suqe API.
 *
 * Business rules live in the backend; this client only carries the session
 * token and turns API errors into something the UI can show (PRD 18).
 */

import { currentLanguage, tr } from "./i18n";

const CONFIGURED_BASE_URL =
  process.env.NEXT_PUBLIC_API_BASE_URL ?? "http://localhost:8000/api/v1";

/**
 * Where to call the API from the browser.
 *
 * In development the API runs on the same host as this page. When the page is
 * opened from somewhere other than localhost — a WSL VM address, or a LAN
 * address while testing on a phone — a configured `localhost` would send the
 * browser back to itself and every request would fail.
 *
 * So a *local* configured host is rewritten to whatever host served the page.
 * Anything else is used exactly as configured, which is what a deployment sets.
 */
export function apiBaseUrl(): string {
  return resolveBaseUrl();
}

function resolveBaseUrl(): string {
  if (typeof window === "undefined") return CONFIGURED_BASE_URL;
  try {
    const configured = new URL(CONFIGURED_BASE_URL, window.location.origin);
    const configuredIsLocal =
      configured.hostname === "localhost" || configured.hostname === "127.0.0.1";
    if (configuredIsLocal && window.location.hostname !== configured.hostname) {
      configured.hostname = window.location.hostname;
      return configured.toString().replace(/\/$/, "");
    }
    return CONFIGURED_BASE_URL;
  } catch {
    return CONFIGURED_BASE_URL;
  }
}

const TOKEN_KEY = "estock.token";

export class ApiError extends Error {
  readonly status: number;
  readonly code: string;
  readonly details: unknown;

  constructor(status: number, code: string, message: string, details?: unknown) {
    super(message);
    this.name = "ApiError";
    this.status = status;
    this.code = code;
    this.details = details;
  }

  /** True when the caller needs to sign in again. */
  get isAuthError(): boolean {
    return this.status === 401;
  }

  /** True when the server looked at it and said no, so nothing was saved.
   *  With no answer at all, it may have been. */
  get isRefusal(): boolean {
    return this.status >= 400 && this.status < 500;
  }
}

export function getToken(): string | null {
  if (typeof window === "undefined") return null;
  return window.localStorage.getItem(TOKEN_KEY);
}

export function setToken(token: string | null): void {
  if (typeof window === "undefined") return;
  if (token) window.localStorage.setItem(TOKEN_KEY, token);
  else window.localStorage.removeItem(TOKEN_KEY);
}

type RequestOptions = {
  method?: string;
  body?: unknown;
  /** Public storefront endpoints are called without a token. */
  anonymous?: boolean;
  signal?: AbortSignal;
  /**
   * Use this bearer token instead of the signed-in shop's. The platform
   * console is a separate identity with its own token, and the two must not
   * share one: signing in as the operator would otherwise take over whatever
   * shop session was open in the same browser.
   */
  token?: string | null;
};

function authHeaders(anonymous: boolean, token?: string | null): Record<string, string> {
  // The server says its messages in the language it is asked for, so ask in
  // the one on the screen rather than the browser's own: a browser set to
  // English would otherwise get English refusals inside Amharic pages.
  const headers: Record<string, string> = {
    Accept: "application/json",
    "Accept-Language": currentLanguage(),
  };
  if (!anonymous) {
    // undefined means "use the shop session"; null means "no token at all".
    const bearer = token === undefined ? getToken() : token;
    if (bearer) headers.Authorization = `Bearer ${bearer}`;
  }
  return headers;
}

async function toError(response: Response): Promise<ApiError> {
  const text = await response.text();
  const payload = (text ? safeParse(text) : null) as {
    code?: string;
    message?: string;
    details?: unknown;
  } | null;
  return new ApiError(
    response.status,
    payload?.code ?? "error",
    payload?.message ?? tr("Something went wrong ({status}). Try again.", { status: response.status }),
    payload?.details,
  );
}

/** Said when the request never reached the server, so in the screen's language. */
function networkMessage(): string {
  return tr("No connection. Check the internet and try again.");
}

export async function request<T>(
  path: string,
  { method = "GET", body, anonymous = false, signal, token }: RequestOptions = {},
): Promise<T> {
  const headers = authHeaders(anonymous, token);
  if (body !== undefined) headers["Content-Type"] = "application/json";

  let response: Response;
  try {
    response = await fetch(`${resolveBaseUrl()}${path}`, {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
      signal,
    });
  } catch (cause) {
    // A network failure is not the same as a rejected request; say so plainly.
    throw new ApiError(0, "network_error", networkMessage(), cause);
  }

  if (response.status === 204) return undefined as T;
  if (!response.ok) throw await toError(response);

  const text = await response.text();
  return (text ? safeParse(text) : null) as T;
}

/** Multipart upload, for the spreadsheet import. */
export async function upload<T>(path: string, form: FormData): Promise<T> {
  let response: Response;
  try {
    response = await fetch(`${resolveBaseUrl()}${path}`, {
      method: "POST",
      headers: authHeaders(false),
      body: form,
    });
  } catch (cause) {
    throw new ApiError(0, "network_error", networkMessage(), cause);
  }
  if (!response.ok) throw await toError(response);
  return (await response.json()) as T;
}

/**
 * Fetch a file the API serves behind a token, to show it on the page — a slip
 * to check, say. `token` as in every call: undefined for the shop's session,
 * or the operator's for the platform console.
 */
export async function fetchFile(
  path: string,
  token?: string | null,
): Promise<{ url: string; type: string }> {
  let response: Response;
  try {
    response = await fetch(`${resolveBaseUrl()}${path}`, { headers: authHeaders(false, token) });
  } catch (cause) {
    throw new ApiError(0, "network_error", networkMessage(), cause);
  }
  if (!response.ok) throw await toError(response);
  const blob = await response.blob();
  return { url: URL.createObjectURL(blob), type: blob.type };
}

/** Fetch a file the API serves with the session token, and save it. */
export async function download(path: string, fallbackName: string): Promise<void> {
  let response: Response;
  try {
    response = await fetch(`${resolveBaseUrl()}${path}`, { headers: authHeaders(false) });
  } catch (cause) {
    throw new ApiError(0, "network_error", networkMessage(), cause);
  }
  if (!response.ok) throw await toError(response);
  const blob = await response.blob();
  const disposition = response.headers.get("content-disposition") ?? "";
  const match = /filename="?([^";]+)"?/.exec(disposition);
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = match?.[1] ?? fallbackName;
  document.body.appendChild(link);
  link.click();
  link.remove();
  URL.revokeObjectURL(url);
}

function safeParse(text: string): unknown {
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

// --------------------------------------------------------------------------- //
// Types mirroring the API responses we use
// --------------------------------------------------------------------------- //

export type User = {
  id: string;
  /** Empty for somebody who signed up, or joined, with only a phone number. */
  email: string | null;
  full_name: string;
  phone: string | null;
};

export type Branch = {
  id: string;
  name: string;
  code?: string | null;
  phone?: string | null;
  address?: string | null;
  is_default: boolean;
  is_active: boolean;
};

export type Session = {
  user: User;
  tenant_id: string;
  tenant_name: string;
  currency: string;
  locale: string;
  role: string;
  permissions: string[];
  all_branches: boolean;
  branches: Branch[];
  timezone: string;
  /** The tax a sale adds when a product has no rate of its own: "0.1500" is 15%. */
  default_tax_rate?: string | null;
  is_support: boolean;
  /** The day this shop is erased, because its only owner deleted their account. */
  deletion_due_on?: string | null;
  /** The owner chose to show related products at the till. */
  related_at_till?: boolean;
  /**
   * Whether the till waits for transferred money before it saves a sale, and
   * the ways of paying some phone of the shop reads the bank's messages for.
   * With none, it asks for the number on the customer's phone.
   */
  payment_check?: { at_till: boolean; ways: string[] };
  /** Whether the evening message can come on Telegram, and does for whoever asks. */
  evening_message?: { is_ready: boolean; is_on: boolean };
  subscription: {
    tenant_status: string;
    subscription_status: string | null;
    trial_ends_on: string | null;
    read_only: boolean;
    days_remaining: number | null;
    payment_under_review?: boolean;
    message: string | null;
  };
};

/**
 * A pack a product also comes in: a carton of 24, a sack of 50 kg.  Stock is
 * counted in the product's own unit; a pack is so many of it.
 */
export type Pack = {
  id: string;
  name: string;
  /** How many of the product's own unit are in one. */
  units: string;
  barcode: string | null;
  /** Its own price, when it has one. */
  selling_price: string | null;
  /** What one sells for: its own price, else its pieces'. */
  price: string | null;
  /** What one last cost to buy; only for who may see cost. */
  purchase_price?: string | null;
};

/** A pack as the product form sends it; with an id, that pack is kept. */
export type PackIn = {
  id?: string;
  name: string;
  units: string;
  barcode?: string | null;
  selling_price?: string | null;
};

export type Variant = {
  id: string;
  product_id?: string | null;
  product_name?: string | null;
  display_name?: string | null;
  /** The product's own unit: pcs, kg. */
  unit_of_measure?: string | null;
  name: string | null;
  sku: string | null;
  barcode: string | null;
  is_default?: boolean;
  selling_price: string | null;
  tax_rate?: string | null;
  quantity_on_hand: string | null;
  purchase_price?: string | null;
  transport_cost?: string | null;
  other_costs?: string | null;
  landed_cost: string | null;
  average_cost: string | null;
  min_stock: string | null;
  reorder_level: string | null;
  /** The packs it also comes in, smallest first. */
  packs?: Pack[];
  /** The pack a barcode lookup found, when the code was a pack's own. */
  pack?: Pack | null;
};

export type Product = {
  id: string;
  name: string;
  /** Its name in Amharic, searched alongside the name. */
  local_name?: string | null;
  sku: string | null;
  description?: string | null;
  brand?: string | null;
  category_id?: string | null;
  category_name: string | null;
  unit_of_measure: string;
  is_active?: boolean;
  /** On this shop's own storefront. */
  is_published: boolean;
  /** On the central marketplace, beside other shops'. A separate choice. */
  on_marketplace: boolean;
  track_stock: boolean;
  image_asset_id?: string | null;
  image_url?: string | null;
  variants: Variant[];
  quantity_on_hand: string | null;
  stock_status: string | null;
  /** Only when the list was asked for them: what goes with it, best first. */
  related_ids?: string[] | null;
};

/** A product the owner chose to show with another one. */
export type RelatedPick = { id: string; name: string };

export type Page<T> = {
  items: T[];
  total: number;
  limit: number;
  offset: number;
};

export type CreditSummary = {
  kind: string;
  currency: string;
  total_outstanding: string;
  due_today: string;
  due_within_7_days: string;
  overdue: string;
  no_due_date: string;
  transaction_count: number;
};

export type Dashboard = {
  date: string;
  timezone?: string;
  currency: string;
  today?: {
    sale_count: number;
    items_sold: string;
    net_sales: string;
    gross_sales: string;
    discounts: string;
    tax: string;
    cost_of_goods?: string;
    gross_profit?: string;
    profit_basis?: string;
  };
  low_stock_count?: number;
  low_stock?: Array<{
    product_id: string;
    variant_id: string;
    name: string;
    branch_id: string;
    branch_name: string;
    quantity: string;
    severity: string;
  }>;
  receivables?: CreditSummary;
  payables?: CreditSummary;
  branches?: Array<{
    branch_id: string;
    branch_name: string;
    sale_count: number;
    total_sales: string;
    gross_profit?: string;
  }>;
  /** Branches with no stock recorded against them yet. */
  stock_setup?: Array<{ branch_id: string; branch_name: string; product_count: number }>;
  /** Branches where this person counts the day's items, and they are not all counted yet. */
  to_count?: Array<{ branch_id: string; branch_name: string; is_started: boolean; left: number }>;
  /** How many sell too cheaply, at a loss and for much less, for whoever may change prices. */
  prices?: { loss: number; less: number };
  setup?: Array<{ key: string; label: string; why?: string; done: boolean; action_url: string | null }>;
  setup_complete?: boolean;
};

/** Where customers pay a shop, as it is told to them. */
export type ShopAccount = {
  /** A bank's key ("telebirr", "cbe"), or its name when it is none we know. */
  bank: string;
  bank_name: string;
  account_name: string | null;
  account_number: string;
};

/** Where this shop's customers pay, and what there is to choose from. */
export type PayTo = {
  accounts: ShopAccount[];
  banks: Array<{ key: string; name: string }>;
  may_change: boolean;
};

/** A customer said on their page that they paid, and nobody has looked yet. */
export type PaymentClaim = {
  id: string;
  customer_id: string;
  customer_name?: string;
  amount: string;
  method: string;
  number: string;
  state: "waiting" | "taken" | "refused";
  at: string;
  /** The bank's own page about this payment. */
  receipt_url: string | null;
};

/** What the shop's own screen of a customer says of that customer's page. */
export type CustomerPage = {
  /** Null until the first message is written, or after it was closed. */
  link: string | null;
  has_accounts: boolean;
  last_message_at: string | null;
  opened_at: string | null;
  claims: PaymentClaim[];
};

/** Why a customer is written to: what they owe, what they took, what they paid. */
export type MessageKind = "reminder" | "taken" | "thanks";

/** What to send a customer. The shop's own phone sends it; the server never does. */
export type DebtMessage = {
  kind: MessageKind;
  language: "am" | "en";
  link: string;
  texts: Record<"am" | "en", { opening: string; words: string | null; our_words: string | null }>;
  /** May keep other words at its end for every reminder from now on. */
  may_keep_words: boolean;
  phone: string | null;
  telegram_username: string | null;
  has_accounts: boolean;
  last_message_at: string | null;
  opened_at: string | null;
};

/** A payment for whatever a customer owes, however many debts it went to. */
export type CustomerPaid = {
  payment_id: string;
  amount: string;
  method: string;
  debts_paid: number;
  left: string;
};

/** Somebody who owes, and why it may be them who sent some money. */
export type LikelyPayer = {
  customer_id: string;
  name: string;
  phone: string | null;
  owed: string;
  why: Array<"paid_before" | "phone" | "name" | "amount">;
};

export type CreditTransaction = {
  id: string;
  reference: string;
  kind: string;
  status: string;
  cancel_reason?: string | null;
  branch_id: string | null;
  customer_id: string | null;
  supplier_id: string | null;
  sale_id: string | null;
  purchase_id: string | null;
  counterparty_name: string | null;
  original_amount: string;
  amount_paid: string;
  balance: string;
  currency: string;
  issued_on: string;
  due_date: string | null;
  agreement_note?: string | null;
  is_overdue: boolean;
  days_overdue: number | null;
  /** What a debt written down by hand was for; null for a sale's. */
  what_for?: string | null;
  /** Written down by hand a moment ago, by whoever asks: they may take it back. */
  may_take_back?: boolean;
};

export type Payment = {
  id: string;
  method: string;
  amount: string;
  paid_at: string;
  reference: string | null;
  note: string | null;
  is_reversed: boolean;
  reversal_reason?: string | null;
  /** When the money itself was seen: by a bank's message, or by the owner. */
  money_seen_at?: string | null;
  /** All that was handed over at once, when this is only one debt's part of it. */
  handover_amount?: string | null;
  /** Written by the bank's message, with nobody at the till. */
  by_itself?: boolean;
};

export type FollowUp = {
  id: string;
  kind: string;
  occurred_at: string;
  note: string | null;
  promised_amount: string | null;
  promised_date: string | null;
  outcome: string | null;
};

export type SaleLine = {
  id: string;
  product_id: string;
  variant_id: string;
  description: string;
  /** In what it was sold in: packs when pack_name says so. */
  quantity: string;
  pack_name?: string | null;
  units_per_pack?: string;
  /** How many of the product's own unit left the shelf. */
  base_quantity?: string | null;
  unit_price: string;
  discount_amount: string;
  tax_rate: string;
  tax_amount: string;
  line_total: string;
  unit_cost?: string | null;
};

export type Sale = {
  id: string;
  number: string;
  branch_id: string;
  customer_id: string | null;
  /** Whose sale it was; absent for a walk-in. */
  customer_name: string | null;
  salesperson_id: string | null;
  sold_at: string;
  status: string;
  subtotal: string;
  discount_total: string;
  tax_total: string;
  total_amount: string;
  amount_paid: string;
  balance_due: string;
  currency: string;
  note: string | null;
  lines: SaleLine[];
  payments: Payment[];
  cost_total?: string | null;
  gross_profit?: string | null;
  /** Value taken back, and what the customer owes once it is accounted for. */
  returned_total: string;
  effective_total: string | null;
  returns: SaleReturn[];
  /** When it was cancelled, by whom and why; absent while it stands. */
  voided_at?: string | null;
  voided_by_name?: string | null;
  void_reason?: string | null;
};

export type SaleReturnLine = {
  id: string;
  sale_line_id: string;
  product_id: string;
  variant_id: string;
  description: string;
  quantity: string;
  pack_name?: string | null;
  units_per_pack?: string;
  base_quantity?: string | null;
  unit_price: string;
  discount_amount: string;
  tax_rate: string;
  tax_amount: string;
  line_total: string;
  /** False when the goods were not fit to sell again. */
  restock: boolean;
  unit_cost: string | null;
};

export type SaleReturn = {
  id: string;
  number: string;
  sale_id: string;
  branch_id: string;
  customer_id: string | null;
  returned_at: string;
  reason: string;
  subtotal: string;
  discount_total: string;
  tax_total: string;
  total_amount: string;
  currency: string;
  /** cash, credit, mixed or none — where the value went. */
  refund_method: string;
  refunded_amount: string;
  credited_amount: string;
  note: string | null;
  lines: SaleReturnLine[];
  cost_total: string | null;
};

export type ReturnableLine = {
  sale_line_id: string;
  variant_id: string;
  description: string;
  /** The pack the line was sold in, or null for the product's own unit. */
  pack_name?: string | null;
  units_per_pack?: string;
  /** The product's own unit: pcs, kg. */
  unit?: string | null;
  /** In what the line was sold in. */
  quantity_sold: string;
  quantity_returned: string;
  quantity_returnable: string;
  /** In the product's own unit, for bringing back part of a pack. */
  base_quantity_sold?: string;
  base_quantity_returned?: string;
  base_quantity_returnable?: string;
  unit_price: string;
};

export type SaleResponse = {
  sale: Sale;
  credit_transaction_id: string | null;
  warnings: string[];
};

export type Receipt = {
  business: {
    name: string;
    phone: string | null;
    address: string | null;
    tin: string | null;
    /** The shop's own logo, when it has uploaded one. */
    logo_url: string | null;
  };
  branch: { name: string | null };
  sale: {
    number: string;
    sold_at: string;
    status: string;
    currency: string;
    subtotal: string;
    discount_total: string;
    tax_total: string;
    total_amount: string;
    amount_paid: string;
    balance_due: string;
  };
  customer: { name: string; phone: string | null } | null;
  lines: Array<{
    description: string;
    quantity: string;
    /** Sold by the pack: "2 Carton (24)". */
    pack_name?: string | null;
    units_per_pack?: string;
    /** The product's own unit: pcs, kg. */
    unit?: string | null;
    unit_price: string;
    discount_amount: string;
    line_total: string;
  }>;
  payments: Array<{ method: string; amount: string; direction: string }>;
  /** Say "This is not a tax receipt." on it: on unless the platform turned it off. */
  tax_notice?: boolean;
};

export type Customer = {
  id: string;
  name: string;
  phone: string | null;
  telegram_username?: string | null;
  email?: string | null;
  address?: string | null;
  company?: string | null;
  notes?: string | null;
  credit_limit?: string | null;
  credit_limit_behaviour?: string | null;
  is_active?: boolean;
  /** The customer every new shop starts with, for people who buy and go. */
  is_walk_in?: boolean;
  outstanding_balance: string | null;
};

export type Supplier = {
  id: string;
  name: string;
  phone: string | null;
  email?: string | null;
  contact_person?: string | null;
  address?: string | null;
  tin?: string | null;
  notes?: string | null;
  is_active?: boolean;
  outstanding_balance: string | null;
};

export type CustomerHistory = {
  customer: Customer;
  outstanding_balance: string | null;
  sales: Array<{ id: string; number: string; sold_at: string; total_amount: string; balance_due: string }>;
  credit_transactions: CreditTransaction[];
  /** Null for the customer nobody is named by, and for who may not see credit. */
  debt_page?: CustomerPage | null;
};

export type StockLevel = {
  product_id: string;
  variant_id: string;
  name: string;
  branch_id: string;
  branch_name: string | null;
  /** What the row groups and filters under besides its branch. */
  category_id: string | null;
  category_name: string | null;
  quantity: string;
  min_stock: string | null;
  reorder_level: string | null;
  status: string;
};

export type BranchStockSetup = {
  branch_id: string;
  branch_name: string;
  location_id: string | null;
  product_count: number;
};

export type OpeningSheet = {
  branch_id: string;
  branch_name: string;
  location_id: string;
  location_name: string;
  rows: Array<{
    product_id: string;
    variant_id: string;
    name: string;
    sku: string | null;
    unit: string;
    quantity: string;
  }>;
  total: number;
  limit: number;
  offset: number;
  recorded: number;
  product_count: number;
};

export type StockOverview = {
  branches: Array<{ branch_id: string; name: string; is_default: boolean; total: string }>;
  rows: Array<{
    product_id: string;
    variant_id: string;
    name: string;
    sku: string | null;
    unit: string;
    category_name: string | null;
    min_stock: string | null;
    reorder_level: string | null;
    /** Keyed by branch id; every branch in `branches` has an entry. */
    quantities: Record<string, string>;
    /**
     * The branches that have ever carried this line. A branch outside it
     * holds none because it does not stock the thing, not because it has
     * run out — which the zero in `quantities` cannot say on its own.
     */
    stocked_at: string[];
    total: string;
    status: string;
  }>;
  grand_total: string;
  total: number;
  limit: number;
  offset: number;
};

/** What a list can be ordered by — and so, grouped by. */
export type StockSort = "product" | "branch" | "category" | "quantity" | "status";
export type OverviewSort = "product" | "category" | "total";
export type SaleSort = "when" | "total" | "branch";
export type ProductSort = "name" | "price" | "stock" | "category";
export type CreditSort = "due" | "outstanding" | "issued" | "name";

export type StockLocation = {
  id: string;
  name: string;
  branch_id: string;
  kind: string;
  is_default: boolean;
};

export type Movement = {
  id: string;
  product_id: string;
  variant_id: string;
  branch_id: string;
  location_id: string;
  quantity: string;
  balance_after: string;
  reason: string;
  note: string | null;
  occurred_at: string;
  source_type: string | null;
  /** Resolved by the API: a ledger of identifiers reads as no ledger at all. */
  product_name: string | null;
  branch_name: string | null;
  by_name: string | null;
};

export type TransferBranch = {
  branch_id: string;
  branch_name: string;
  location_id: string | null;
  /** The signed-in user may operate here, so it can be the receiving end. */
  is_mine: boolean;
};

export type Transfer = {
  id: string;
  reference: string;
  from_location_id: string;
  from_location_name: string | null;
  from_branch_id: string | null;
  from_branch_name: string | null;
  to_location_id: string;
  to_location_name: string | null;
  to_branch_id: string | null;
  to_branch_name: string | null;
  status: string;
  requested_at: string | null;
  requested_by_name: string | null;
  decided_at: string | null;
  decided_by_name: string | null;
  decision_note: string | null;
  accepted_at: string | null;
  dispatched_at: string | null;
  received_at: string | null;
  note: string | null;
  lines: Array<{
    id: string;
    product_id: string;
    variant_id: string;
    name: string | null;
    quantity_sent: string;
    quantity_received: string | null;
    note: string | null;
  }>;
};

export type Purchase = {
  id: string;
  number: string;
  supplier_id: string | null;
  /** Who it came from and where it went, so a list reads without lookups. */
  supplier_name?: string | null;
  branch_id: string;
  branch_name?: string | null;
  /** Who wrote it down. */
  received_by_name?: string | null;
  status: string;
  received_at: string;
  goods_total: string;
  transport_cost: string;
  other_costs: string;
  total_amount: string;
  amount_paid: string;
  balance_due: string;
  currency: string;
  cost_allocation_method: string;
  supplier_invoice_ref: string | null;
  note: string | null;
  lines: Array<{
    id: string;
    product_id: string;
    variant_id: string;
    description: string;
    /** In what it came in: packs when pack_name says so. */
    quantity: string;
    pack_name?: string | null;
    units_per_pack?: string;
    base_quantity?: string | null;
    unit_cost: string;
    allocated_cost: string;
    line_total: string;
  }>;
};

export type PurchaseResponse = {
  purchase: Purchase;
  credit_transaction_id: string | null;
  repriced_variant_ids: string[];
  /** What of it now sells too cheaply; nothing for whoever may not change prices. */
  too_low: TooCheap[];
};

/** Something with a price: a product's own unit, or a pack with a price of its own. */
export type Priced = {
  product_id: string;
  variant_id: string;
  pack_id: string | null;
  name: string;
  local_name: string | null;
  variant_name: string | null;
  pack_name: string | null;
  /** How many of the product's own unit are in one. */
  units: string;
  unit_of_measure: string;
};

/** What sells too cheaply since it was last bought (docs/price-warning.md). */
export type TooCheap = Priced & {
  category_id: string | null;
  category_name: string | null;
  /** It sells for its cost or less, or it earns much less than it did. */
  reason: "loss" | "less";
  price: string;
  /** What one cost the last time, its share of the transport included. */
  cost: string;
  with_transport: boolean;
  /** What it earned on each when its price was set, where it did. */
  earned: string | null;
  proposed: string | null;
  /** The cost at least doubled: more often a slip of the finger. */
  is_doubtful: boolean;
  bought_at: string | null;
  /** The purchase the cost comes from, for whoever may open it. */
  purchase: { id: string; number: string; supplier: string | null } | null;
};

/** Which goods a raise is for: some that were picked, a kind, those of none, or all. */
export type RaiseScope = "picked" | "kind" | "no_kind" | "all";

/** Prices that were raised in one go, and can still be put back. */
export type PriceRaise = {
  id: string;
  made_at: string;
  by: string | null;
  scope: RaiseScope;
  /** The kind of goods, where it was for one. */
  name: string | null;
  /** 0.05 is 5%. */
  rate: string | null;
  count: number;
  /** The one price, where there was one. */
  only:
    | (Pick<Priced, "name" | "local_name" | "variant_name" | "pack_name"> & {
        from: string;
        to: string;
      })
    | null;
};

export type PricesToLookAt = { items: TooCheap[]; raises: PriceRaise[]; may_change: boolean };

/** A kind of goods whose prices can be raised together. */
export type PriceKind = {
  scope: RaiseScope;
  category_id: string | null;
  name: string | null;
  goods: number;
  /** How many of them cost more now than when their price was set. */
  dearer: number;
};

/** One price of a kind of goods, as it is and so much higher. */
export type PriceLine = Priced & {
  price: string;
  /** Null where so little changes nothing: 3% of a 2 birr sweet. */
  to: string | null;
  cost: string | null;
  is_dearer: boolean;
  /** It is not what it was a day ago. */
  just_changed: boolean;
};

export type PriceList = {
  scope: RaiseScope;
  category_id: string | null;
  name: string | null;
  rate: string;
  goods: number;
  dearer: number;
  /** By how much most of them became dearer. */
  rise: string | null;
  lines: PriceLine[];
};

/** A price as it is on the screen, and as it will be. */
export type NewPrice = { variant_id: string; pack_id: string | null; price: string; to: string };

/** What came of raising prices, or of putting them back. */
export type PricesChanged = {
  /** Null where nothing was changed. */
  id: string | null;
  prices: Array<{ variant_id: string; pack_id: string | null; price: string }>;
  /** What somebody else had changed meanwhile; without a price, it is gone. */
  skipped: Array<{ variant_id: string; pack_id: string | null; price: string | null }>;
};

/** What money that bought no stock went on. A fixed list, so totals compare. */
export type ExpenseCategory =
  | "rent"
  | "salaries"
  | "utilities"
  | "phone_internet"
  | "transport"
  | "tea_food"
  | "taxes_fees"
  | "repairs"
  | "supplies"
  | "other";

export type Expense = {
  id: string;
  number: string;
  branch_id: string;
  branch_name: string | null;
  category: ExpenseCategory;
  amount: string;
  currency: string;
  /** The shop's calendar day it was spent. */
  spent_on: string;
  payment_method: string;
  paid_to: string | null;
  note: string | null;
  /** "voided" when cancelled: kept, and left out of every total. */
  status: "recorded" | "voided";
  recorded_by_id: string | null;
  recorded_by_name: string | null;
  recorded_at: string;
  voided_at: string | null;
  voided_by_name: string | null;
  void_reason: string | null;
};

export type ExpensePage = Page<Expense> & {
  /** What the matching expenses add up to, cancelled ones left out. */
  total_amount: string;
};

export type ExpenseReport = {
  period: { start: string; end: string; timezone?: string };
  currency: string;
  count: number;
  total: string;
  by_category: Array<{ category: ExpenseCategory; count: number; total: string }>;
  by_branch: Array<{ branch_id: string; branch_name: string | null; count: number; total: string }>;
  by_person: Array<{ user_id: string | null; name: string | null; count: number; total: string }>;
  by_payment_method: Array<{ method: string; count: number; total: string }>;
  basis: string;
};

/** One way of paying on one day: what came in, and what went out. */
export type CashWay = {
  method: string;
  sales: string;
  debts: string;
  refunds: string;
  suppliers: string;
  expenses: string;
  money_in: string;
  money_out: string;
  net: string;
};

export type CashCount = {
  opening_float: string;
  cash_in: string;
  cash_out: string;
  expected: string;
  counted: string;
  difference: string;
  note: string | null;
  counted_by_name: string | null;
  counted_at: string;
};

/** End of the day: the money by each way, and for one branch, its drawer. */
export type CashDay = {
  day: string;
  today: string;
  currency: string;
  branch_id: string | null;
  branch_name: string | null;
  branches: Array<{ id: string; name: string }> | null;
  methods: CashWay[];
  totals: CashWay;
  cash_in: string;
  cash_out: string;
  usual_float: string;
  count: CashCount | null;
};

/** Money that came into the shop's account, as the bank's message told it. */
export type MoneyArrival = {
  id: string;
  bank: string | null;
  bank_name: string | null;
  method: string;
  amount: string;
  payer_name: string | null;
  /** The last four digits of the payer's phone. */
  payer_number: string | null;
  /** The number the bank gave the payment. */
  reference: string | null;
  arrived_at: string;
};

/** What is known of an amount the till is waiting for. */
export type MoneyLook = {
  /** Whether any phone reads that bank's messages at all. */
  is_watched: boolean;
  /** The phones that do have not been heard from for hours. */
  is_quiet: boolean;
  last_seen_at: string | null;
  /** The one of `arrivals` that is this customer's beyond asking. */
  taken: string | null;
  arrivals: Array<MoneyArrival & { minutes_ago: number; is_other_way: boolean }>;
};

/** What is known of the payment number on a customer's phone. */
export type MoneyNumber = {
  /** The number as the bank writes it. */
  reference: string;
  /** Its money, when the bank's message has come. */
  arrival: MoneyArrival | null;
  /** The bank's own page about this payment. */
  receipt_url: string | null;
};

/** A payment written in the books, on a sale or on a debt. */
export type BookedPayment = {
  payment_id: string;
  sale_id: string | null;
  sale_number: string | null;
  is_debt: boolean;
  /** Null for one that went to several debts at once. */
  debt_reference: string | null;
  customer_name: string | null;
  customer_id?: string | null;
  /** Null when nobody took it: the bank's message wrote it down. */
  taken_by: string | null;
  /** Written out of the money that came in, it goes when the two are taken apart. */
  from_money?: boolean;
  branch_id: string | null;
  branch_name: string | null;
  method: string;
  amount: string;
  at: string;
  reference: string | null;
};

export type CountAndTotal = { count: number; total: string };

/** One day's money that came in, against that day's sales. */
export type MoneyDay = {
  /** Whether any phone was ever reading the bank's messages. */
  is_on: boolean;
  day: string;
  today: string;
  currency: string;
  branch_id: string | null;
  ways: string[];
  phones: Array<{ name: string; last_seen_at: string | null; is_quiet: boolean }>;
  came_in: CountAndTotal;
  with_sale: CountAndTotal;
  no_sale: CountAndTotal;
  no_money: CountAndTotal;
  waiting: CountAndTotal;
  set_aside: CountAndTotal;
  seen_by_hand: CountAndTotal;
  /** The owner: may say that money is not the shop's, or that they saw it. */
  may_decide: boolean;
  arrivals: Array<
    MoneyArrival & {
      /** Tied to a sale, new and still looked for, alone, or not the shop's. */
      state: "tied" | "new" | "alone" | "aside";
      how: string | null;
      payment: BookedPayment | null;
      /** So much more came in than the sale was for. */
      over: string | null;
    }
  >;
  /** Payments whose money was not seen; part of it when `came_in` is told. */
  payments: Array<BookedPayment & { is_new: boolean; came_in: string | null }>;
};

/** One line of the answer to how a day went (docs/evening-message.md). */
export type DayLine = {
  kind: "answer" | "shop" | "look" | "good" | "unchecked" | "figure" | "waiting" | "note";
  text: string;
  /** What it is about, and so where it is looked into. */
  place:
    | "cash"
    | "money_in"
    | "sales"
    | "cancelled"
    | "stock"
    | "debts"
    | "orders"
    | "restock"
    | "shelf"
    | "prices"
    | null;
};

/** The one answer to how a day went, in the reader's language. */
export type DayAnswer = {
  day: string;
  /** Today where the shop is, by the server's clock. */
  today: string;
  state: "look" | "good" | "fine" | "plain" | "empty";
  /** False while the shop is still selling: the answer is only so far. */
  is_over: boolean;
  looks: number;
  lines: DayLine[];
};

/** One of the few goods a day that the app picks to be counted, and what came of it. */
export type CountedItem = {
  id: string;
  product_id: string;
  variant_id: string;
  name: string;
  local_name: string | null;
  variant_name: string | null;
  unit: string;
  image_url: string | null;
  /** The largest pack it comes in, to count whole ones by. */
  pack: { name: string; units: string } | null;
  /** `again` is a first number that does not fit: it is counted once more. */
  state: "to_count" | "again" | "right" | "missing" | "more";
  /** How often it was counted. */
  tries: number;
  counted: string | null;
  /**
   * What the books say. Null, and `difference` with it, until whoever counts
   * may be told: after the second count, or when the first one fits.
   */
  should_be: string | null;
  difference: string | null;
  /** What the missing ones sell for. */
  worth: string | null;
  /** The first number, where the last one is another. */
  first_counted: string | null;
  /** So many were sold before the count, on a phone without a connection. */
  explained: string | null;
  /** It fits, but only since the app said how many there should be. */
  fits_since_told: boolean;
  counted_at: string | null;
  counted_by: string | null;
  note: string | null;
  put_right_at: string | null;
  put_right_by: string | null;
  may_put_right: boolean;
  /** The last day before that it was right, and who counted then. */
  right_before: { day: string; by: string | null } | null;
};

/** One branch's goods to count on one day. */
export type BranchCount = {
  id: string;
  name: string;
  is_started: boolean;
  /** The last time anything was counted, and by whom. */
  counted_at: string | null;
  counted_by: string | null;
  items: CountedItem[];
};

/** Five items a day, counted on the shelf, at the branches this person sees. */
export type FiveItems = {
  day: string;
  /** Today where the shop is, by the server's clock. */
  today: string;
  currency: string;
  /** Whether this person may count goods of this day, */
  may_count: boolean;
  /** and look at who counted what, on any day. */
  may_look_back: boolean;
  branches: BranchCount[];
};

/** The evening message on Telegram: whether it can come, and how it comes to whoever asks. */
export type EveningMessage = {
  /** Suqe's bot there; null while there is none, and nothing can come. */
  bot: { username: string; name: string; is_working: boolean } | null;
  /** When it may come, in minutes after midnight. */
  times: number[];
  mine: {
    is_connected: boolean;
    is_on: boolean;
    /** They blocked the bot on Telegram: only pressing START there helps. */
    was_blocked: boolean;
    chat_name: string | null;
    /** When that Telegram was connected: another moment is another number used. */
    linked_at: string | null;
    send_at: number;
    language: "am" | "en";
    /** The day the next one comes, where the shop is. */
    next_day: string | null;
    told_day: string | null;
    told_at: string | null;
  };
  /** Who else of the shop gets it; null for whoever may not know. */
  others: Array<{
    id: string;
    name: string;
    chat_name: string | null;
    is_on: boolean;
    send_at: number;
  }> | null;
};

/** What connects a Telegram, once and for a short while. */
export type ConnectCode = {
  /** Eight digits, to write to the bot. */
  code: string;
  until: string;
  minutes: number;
  link: string;
  /** The bot's, without the @. */
  username: string;
  /** The link as a scan code, a row of ones and zeros at a time. */
  scan: string[];
};

/** The owner's settings: the switch, and the phones that read the messages. */
export type PaymentCheck = {
  at_till: boolean;
  ways: string[];
  phones: Array<{
    id: string;
    name: string;
    owner_name: string | null;
    is_mine: boolean;
    banks: Array<{ key: string; name: string }>;
    started_at: string;
    last_seen_at: string | null;
    is_quiet: boolean;
  }>;
  banks: Array<{ key: string; name: string; method: string; is_known: boolean }>;
  /** Where the owner's own app is, the one that can read messages. */
  owner_app_url: string | null;
};

export type ImportUpload = {
  job_id: string;
  filename: string;
  total_rows: number;
  detected_headers: string[];
  suggested_mapping: Record<string, string>;
  available_fields: Array<{ field: string; label: string; required: boolean }>;
};

export type ImportPreview = {
  job_id: string;
  total_rows: number;
  valid_rows: number;
  error_rows: number;
  duplicate_rows: number;
  sample: Array<Record<string, string>>;
  issues: Array<{ row_number: number; column: string | null; code: string; message: string; value: string | null }>;
};

export type ImportResult = {
  job_id: string;
  status: string;
  total_rows: number;
  created_products: number;
  skipped_rows: number;
  error_rows: number;
};

export type PaymentSlipRow = {
  id: string;
  quotation_id: string;
  status: "submitted" | "accepted" | "rejected";
  amount_claimed: string | null;
  method: string | null;
  reference: string | null;
  paid_on: string | null;
  note: string | null;
  sender_name: string | null;
  sender_phone: string | null;
  submitted_at: string | null;
  reviewed_at: string | null;
  review_note: string | null;
  file_asset_id?: string;
};

/** What the sign-up form must ask for, and how long a new shop is free. */
export type SignUpNeeds = {
  open: boolean;
  verify_phone: boolean;
  /** Absent from a server older than the field. */
  trial_days?: number;
};

export type Store = {
  id: string;
  slug: string;
  display_name: string;
  tagline: string | null;
  about: string | null;
  contact_phone: string | null;
  contact_email: string | null;
  telegram_username: string | null;
  address: string | null;
  is_published: boolean;
  /** Whether this shop's listed products appear on the central marketplace. */
  list_on_marketplace: boolean;
  show_prices: boolean;
  default_terms: string | null;
  checkout_note: string | null;
  public_url: string | null;
  marketplace_url: string | null;
};

export type Enquiry = {
  id: string;
  reference: string;
  status: string;
  contact_name: string;
  contact_phone: string;
  contact_email: string | null;
  company: string | null;
  delivery_location: string | null;
  message: string | null;
  wants_proforma: boolean;
  created_at: string;
  items: Array<{ product_id?: string | null; name?: string | null; quantity?: string }>;
};

export type QuotationLine = {
  id: string;
  product_id: string | null;
  variant_id: string | null;
  description: string;
  quantity: string;
  unit_price: string;
  discount_amount: string;
  tax_rate: string;
  tax_amount: string;
  line_total: string;
};

export type Quotation = {
  id: string;
  number: string;
  status: string;
  /**
   * Where the request came from: "storefront" is this shop's own page,
   * "marketplace" means the buyer asked several shops at once, "staff" means
   * somebody here raised it.
   */
  source: "storefront" | "marketplace" | "staff";
  can_edit: boolean;
  customer_message: string | null;
  created_at?: string | null;
  sent_at?: string | null;
  accepted_at?: string | null;
  customer_id: string | null;
  customer_name: string;
  customer_phone: string | null;
  customer_email: string | null;
  customer_company: string | null;
  delivery_location: string | null;
  issued_on: string;
  valid_until: string | null;
  subtotal: string;
  discount_total: string;
  tax_total: string;
  delivery_charge: string;
  total_amount: string;
  currency: string;
  terms: string | null;
  note: string | null;
  lines: QuotationLine[];
  share: { url: string | null; telegram: string | null; mailto: string | null } | null;
  converted_sale_id: string | null;
};

export type Business = {
  id: string;
  name: string;
  phone: string | null;
  email: string | null;
  address: string | null;
  tin: string | null;
  business_type: string | null;
  currency: string;
  locale: string;
  timezone: string;
  allow_negative_stock: boolean;
  require_customer_for_credit: boolean;
  hide_out_of_stock_online: boolean;
  reminder_lead_days: number;
  default_tax_rate: string | null;
  /** A share: 0.1000 is 10%. The most staff may take off a price without a manager. */
  max_discount_percent: string | null;
  /** Shown at the top of every proforma the shop sends; null until uploaded. */
  logo_url: string | null;
  /** Suggest what goes with an item when it is added at the till. Off unless turned on. */
  show_related_at_till?: boolean;
  status: string;
};

export type Membership = {
  id: string;
  user: User;
  role_name: string;
  status: string;
  has_all_branches: boolean;
  branch_ids: string[];
  /** Present while an invitation is pending, for the inviter to pass on. */
  invitation_url?: string | null;
  /**
   * The six-digit code to hand over in person while it is good — to join,
   * or to choose a new password. Shown only to people who manage the team.
   */
  access_code?: string | null;
  access_code_purpose?: "join" | "reset" | null;
  access_code_expires_at?: string | null;
};

export type Role = {
  id: string;
  name: string;
  label: string;
  description: string | null;
  permissions: string[];
};

export type PricingRule = {
  id: string;
  scope: string;
  basis: string;
  rate: string;
  category_id: string | null;
  product_id: string | null;
  rounding_increment: string | null;
  is_active: boolean;
};

export type Category = {
  id: string;
  name: string;
  parent_id: string | null;
  is_active: boolean;
  /** How many products are in it. */
  product_count?: number;
};

export type Subscription = {
  tenant_status: string;
  subscription_status: string | null;
  trial_ends_on: string | null;
  days_remaining: number | null;
  read_only: boolean;
  /** A slip the shop sent that Suqe has not checked yet. */
  payment_under_review?: boolean;
  message: string | null;
  billing?: {
    paid_until: string | null;
    /** How many months the shop last paid for at once. */
    period_months?: number;
    balance_due: string;
    unpaid_count: number;
    currency: string;
  };
  /** The plans a shop may choose, in the order Suqe set. */
  plans?: OfferedPlan[];
  /** Where to send the money once a plan is chosen. */
  pay_to?: { accounts: PayAccount[]; note: string | null };
  /** The last slip the shop sent, and what became of it. */
  payment?: SubscriptionSlip | null;
  /** Only the owner sends a slip. */
  can_pay?: boolean;
};

export type OfferedPlan = {
  id: string;
  code: string;
  name: string;
  description: string | null;
  features: string[];
  /** What one month costs. */
  price: string;
  currency: string;
  max_branches: number | null;
  max_users: number | null;
  max_products: number | null;
  is_featured: boolean;
  is_current: boolean;
  /** Each length it can be paid for at once: a month always.  Absent from a
   *  server older than lengths. */
  lengths?: PlanLength[];
};

export type PlanLength = {
  months: number;
  price: string;
  /** Against paying month by month; null when it saves nothing. */
  saving: string | null;
};

export type PayAccount = { bank: string; account_name: string; account_number: string };

export type SubscriptionSlip = {
  id: string;
  status: "submitted" | "approved" | "rejected";
  plan_id: string | null;
  plan_name: string | null;
  /** How many months it pays for: 1, 3, 6 or 12. */
  months: number;
  amount: string;
  currency: string;
  reference: string | null;
  paid_on: string | null;
  note: string | null;
  submitted_at: string | null;
  reviewed_at: string | null;
  /** Why it was rejected, in Suqe's words. */
  review_note: string | null;
};

export type Notification = {
  id: string;
  kind: string;
  title: string;
  body: string | null;
  link: string | null;
  created_at: string;
  read: boolean;
};

export type NotificationPage = { total: number; unread: number; items: Notification[] };

export type SalesReport = {
  summary: {
    period: { start: string; end: string; timezone?: string };
    currency: string;
    sale_count: number;
    items_sold: string;
    gross_sales: string;
    discounts: string;
    tax: string;
    net_sales: string;
    /** What customers brought back in the period.  Profit is after these. */
    return_count?: number;
    returns_value?: string;
    net_after_returns?: string;
    cost_of_goods?: string;
    gross_profit?: string;
    profit_basis?: string;
    /** Spent on running the shop over the same days (expense:view only). */
    expenses?: string;
    /** Gross profit less those expenses (with cost:view as well). */
    profit_after_expenses?: string;
  };
  by_day: Array<{ date: string; sale_count: number; total: string }>;
  by_payment_method: Array<{ method: string; count: number; total: string }>;
  basis: string;
};

export type ProductReport = {
  period: { start: string; end: string };
  currency: string;
  products: Array<{
    product_id: string;
    name: string;
    quantity_sold: string;
    revenue: string;
    cost?: string;
    gross_profit?: string;
  }>;
  categories: Array<{ category: string; quantity_sold: string; revenue: string }>;
  note: string;
};

export type BranchReport = {
  period: { start: string; end: string };
  currency: string;
  branches: Array<{
    branch_id: string;
    branch_name: string;
    sale_count: number;
    /** Sold, before returns. */
    total_sales: string;
    returns_value?: string;
    net_after_returns?: string;
    /** After returns, like the sales report. */
    gross_profit?: string;
  }>;
  note: string;
};

export type InventoryReport = {
  as_of: string;
  currency: string;
  total_quantity: string;
  product_count: number;
  value_at_cost: string | null;
  potential_sales_value: string | null;
  valuation_basis: string;
  low_stock_count: number;
};

export type CreditReport = {
  as_of: string;
  summary: CreditSummary;
  aging: Array<{ bucket: string; amount: string; as_of: string }>;
  basis: string;
};

export type ReportPeriod = "today" | "yesterday" | "7d" | "30d" | "month" | "year";

// --------------------------------------------------------------------------- //
// Endpoint helpers
// --------------------------------------------------------------------------- //

/** What asking for a sign-up code got: nothing needed, or a code on its way. */
export type PhoneCodeSent =
  | { required: false }
  | {
      required: true;
      /** "0911 •• •• 77": enough to recognise one's own number. */
      sent_to: string;
      operator: string | null;
      expires_in_seconds: number;
      resend_in_seconds: number;
    };

/** Who runs Suqe and how to reach its support: anybody may know. */
export type About = {
  operator_name: string;
  support: { phone: string | null; telegram: string | null; email: string | null };
  tax_notice: boolean;
  links: { privacy: string; terms: string; delete_account: string };
};

/** A shop that goes with its owner's account, and the day it does. */
export type ShopToErase = { id: string; name: string; erase_on: string | null };

export const api = {
  /** Who runs Suqe and how to reach support; works signed out. */
  about: () => request<About>("/app/about", { anonymous: true }),

  // Auth
  /** By email or phone number, whichever was typed. */
  login: (who: string, password: string) =>
    request<{ access_token: string; user: User; tenant_id: string | null }>(
      "/auth/login",
      {
        method: "POST",
        body: { [who.includes("@") ? "email" : "phone"]: who.trim(), password },
        anonymous: true,
      },
    ),
  /** What the sign-up form must ask for, before anybody fills it in. */
  signUpNeeds: () =>
    request<SignUpNeeds>("/auth/register", { anonymous: true }),
  /** A code by SMS to the number a new shop signs up with, when it is asked for. */
  sendPhoneCode: (phone: string) =>
    request<PhoneCodeSent>("/auth/phone-code", {
      method: "POST",
      body: { phone, purpose: "register" },
      anonymous: true,
    }),
  /** The right code buys a token that proves the number for the sign-up. */
  verifyPhoneCode: (phone: string, code: string) =>
    request<{ phone: string; phone_token: string }>("/auth/phone-code/verify", {
      method: "POST",
      body: { phone, code, purpose: "register" },
      anonymous: true,
    }),
  register: (body: {
    business_name: string;
    full_name: string;
    email?: string;
    password: string;
    phone?: string;
    phone_token?: string;
  }) =>
    request<{ access_token: string; user: User; tenant_id: string }>(
      "/auth/register",
      // A shop that signs up in Amharic gets its starter categories and its
      // walk-in customer named in Amharic.
      { method: "POST", body: { ...body, locale: currentLanguage() }, anonymous: true },
    ),
  acceptInvitation: (body: { token: string; password?: string; full_name?: string }) =>
    request<{ access_token: string }>("/auth/accept-invitation", {
      method: "POST",
      body,
      anonymous: true,
    }),
  requestPasswordReset: (email: string) =>
    request<{ message: string; detail: string | null }>("/auth/password-reset/request", {
      method: "POST",
      body: { email },
      anonymous: true,
    }),
  confirmPasswordReset: (token: string, password: string) =>
    request<{ message: string }>("/auth/password-reset/confirm", {
      method: "POST",
      body: { token, password },
      anonymous: true,
    }),
  /** Which ways of choosing a new password work on this server. */
  resetWays: () =>
    request<{ sms: boolean; email: boolean }>("/auth/password-reset", { anonymous: true }),
  /** A code by SMS to choose a new password with; the same reply for any number. */
  sendResetCode: (phone: string) =>
    request<Extract<PhoneCodeSent, { required: true }>>("/auth/password-reset/phone-code", {
      method: "POST",
      body: { phone },
      anonymous: true,
    }),
  resetPasswordByPhone: (phone: string, code: string, password: string) =>
    request<{ message: string }>("/auth/password-reset/phone", {
      method: "POST",
      body: { phone, code, password },
      anonymous: true,
    }),
  /** What deleting the signed-in account would take with it. */
  accountDeletion: () =>
    request<{ grace_days: number; shops: ShopToErase[] }>("/auth/account/deletion"),
  deleteAccount: (password: string) =>
    request<{ erased_now: boolean; shops: ShopToErase[] }>("/auth/account/delete", {
      method: "POST",
      body: { password },
    }),
  /** Keep a shop its owner had asked to delete. */
  keepShop: () =>
    request<{ message: string; detail: string | null }>("/auth/account/deletion/cancel", {
      method: "POST",
    }),
  session: () => request<Session>("/auth/session"),

  // Home
  dashboard: () => request<Dashboard>("/dashboard"),

  // Catalogue
  products: (
    params: {
      /** A name, SKU, barcode or brand. */
      q?: string;
      category_id?: string;
      /** True for the ones on the online shop, false for the ones not. */
      published?: boolean;
      include_inactive?: boolean;
      /** The order, which is also the grouping. */
      sort?: ProductSort;
      direction?: "asc" | "desc";
      limit?: number;
      offset?: number;
      /** Count only this branch's shelf, as a till selling from it does. */
      branch_id?: string;
    } = {},
  ) => request<Page<Product>>(`/products${toQuery(params)}`),
  product: (id: string) => request<Product>(`/products/${id}`),
  /**
   * What goes with a product, best first: the owner's picks, then what is
   * bought with it, then the rest of its group. Stock is the branch's.
   */
  relatedProducts: (id: string, branchId?: string) =>
    request<{ items: Product[] }>(`/products/${id}/related${toQuery({ branch_id: branchId })}`),
  /** The products the owner chose to show with this one, in their order. */
  relatedPicks: (id: string) => request<{ items: RelatedPick[] }>(`/products/${id}/related-picks`),
  setRelatedPicks: (id: string, productIds: string[]) =>
    request<{ items: RelatedPick[] }>(`/products/${id}/related-picks`, {
      method: "PUT",
      body: { product_ids: productIds },
    }),
  /** What each of the reader's branches has of a product, variant by variant. */
  productStock: (id: string) =>
    request<Array<{ branch_id: string; variant_id: string; quantity: string }>>(
      `/products/${id}/stock`,
    ),
  createProduct: (body: Record<string, unknown>) =>
    request<Product>("/products", { method: "POST", body }),
  updateProduct: (id: string, body: Record<string, unknown>) =>
    request<Product>(`/products/${id}`, { method: "PATCH", body }),
  updateVariant: (id: string, body: Record<string, unknown>) =>
    request<Variant>(`/variants/${id}`, { method: "PATCH", body }),
  publishProduct: (id: string, published: boolean) =>
    request<Product>(`/products/${id}/publish?published=${published}`, { method: "POST" }),
  // Proof of payment a buyer sent. A claim to check against your own account,
  // not a posting — take the money on the sale as usual.
  paymentSlips: (quotationId: string) =>
    request<{ items: PaymentSlipRow[] }>(`/shop/quotations/${quotationId}/payment-slips`),
  reviewPaymentSlip: (slipId: string, accept: boolean, note?: string) =>
    request<PaymentSlipRow>(`/shop/payment-slips/${slipId}/review`, {
      method: "POST",
      body: { accept, note },
    }),
  paymentSlipFileUrl: (slipId: string) => `/shop/payment-slips/${slipId}/file`,

  listProductOnMarketplace: (id: string, listed: boolean) =>
    request<Product>(`/products/${id}/marketplace?listed=${listed}`, { method: "POST" }),
  uploadProductImage: (id: string, file: File) => {
    const form = new FormData();
    form.append("file", file);
    return upload<Product>(`/products/${id}/image`, form);
  },
  deleteProductImage: (id: string) => request<Product>(`/products/${id}/image`, { method: "DELETE" }),
  /** With a branch, the stock it gives is that branch's shelf. */
  lookupBarcode: (barcode: string, branchId?: string) =>
    request<Variant>(
      `/products/lookup/barcode/${encodeURIComponent(barcode)}${toQuery({ branch_id: branchId })}`,
    ),
  categories: () => request<Category[]>("/categories"),
  createCategory: (name: string) =>
    request<Category>("/categories", { method: "POST", body: { name } }),
  renameCategory: (id: string, name: string) =>
    request<Category>(`/categories/${id}`, { method: "PATCH", body: { name } }),
  /** Its products stay, with no category. */
  removeCategory: (id: string) =>
    request<{ removed: boolean; products_ungrouped: number }>(`/categories/${id}`, {
      method: "DELETE",
    }),
  pricingRules: () => request<PricingRule[]>("/pricing-rules"),
  savePricingRule: (body: Record<string, unknown>) =>
    request<PricingRule>("/pricing-rules", { method: "PUT", body }),
  suggestPrice: (cost: string, variantId?: string) =>
    request<{ suggested_price: string; explanation: string }>(
      `/pricing/suggest${toQuery({ cost, variant_id: variantId })}`,
    ),

  // Import
  importTemplate: () => download("/imports/template", "suqe-product-template.xlsx"),
  importUpload: (file: File) => {
    const form = new FormData();
    form.append("file", file);
    return upload<ImportUpload>("/imports", form);
  },
  importValidate: (jobId: string, mapping: Record<string, string>) =>
    request<ImportPreview>(`/imports/${jobId}/validate`, { method: "POST", body: { mapping } }),
  importCommit: (jobId: string, skipRowsWithErrors: boolean) =>
    request<ImportResult>(`/imports/${jobId}/commit`, {
      method: "POST",
      body: { skip_rows_with_errors: skipRowsWithErrors },
    }),

  // Stock
  stockLevels: (
    params: {
      branch_id?: string;
      category_id?: string;
      q?: string;
      /** One status, or "low" for anything needing attention. */
      status?: string;
      /** The order, which is also the grouping. */
      sort?: StockSort;
      direction?: "asc" | "desc";
      limit?: number;
      offset?: number;
    } = {},
  ) => request<Page<StockLevel>>(`/stock/levels${toQuery(params)}`),
  lowStock: () => request<StockLevel[]>("/stock/low"),
  stockOverview: (
    params: {
      branch_id?: string;
      category_id?: string;
      q?: string;
      sort?: OverviewSort;
      direction?: "asc" | "desc";
      limit?: number;
      offset?: number;
    } = {},
  ) => request<StockOverview>(`/stock/overview${toQuery(params)}`),
  stockSetup: () => request<BranchStockSetup[]>("/stock/setup"),
  openingSheet: (params: { branch_id: string; q?: string; limit?: number; offset?: number }) =>
    request<OpeningSheet>(`/stock/opening${toQuery(params)}`),
  recordOpeningStock: (body: {
    branch_id: string;
    lines: Array<{ variant_id: string; quantity: string }>;
    note?: string;
    idempotency_key?: string;
  }) =>
    request<{ branch_id: string; recorded: number; unchanged: number }>("/stock/opening", {
      method: "POST",
      body,
    }),
  exportStock: () => download("/stock/levels/export", "suqe-stock.csv"),
  movements: (
    params: {
      product_id?: string;
      variant_id?: string;
      branch_id?: string;
      reason?: string;
      /** Only what somebody changed by hand: a correction, a count, goods lost. */
      by_hand?: boolean;
      /** Whole days in the shop's own time zone, not the browser's. */
      since?: string;
      until?: string;
      limit?: number;
      offset?: number;
    } = {},
  ) => request<Page<Movement>>(`/stock/movements${toQuery(params)}`),
  adjustStock: (body: Record<string, unknown>) =>
    request<Movement>("/stock/adjust", { method: "POST", body }),
  locations: () => request<StockLocation[]>("/locations"),
  transfers: (params: { status?: string[]; limit?: number } = {}) =>
    request<Transfer[]>(`/stock/transfers${toQuery(params)}`),
  createTransfer: (body: Record<string, unknown>) =>
    request<Transfer>("/stock/transfers", { method: "POST", body }),
  transferBranches: () => request<TransferBranch[]>("/stock/branches"),
  requestTransfer: (body: Record<string, unknown>) =>
    request<Transfer>("/stock/requests", { method: "POST", body }),
  approveTransfer: (id: string, note?: string) =>
    request<Transfer>(`/stock/transfers/${id}/approve`, { method: "POST", body: { note } }),
  rejectTransfer: (id: string, note: string) =>
    request<Transfer>(`/stock/transfers/${id}/reject`, { method: "POST", body: { note } }),
  acceptTransfer: (id: string) =>
    request<Transfer>(`/stock/transfers/${id}/accept`, { method: "POST" }),
  cancelTransfer: (id: string, note?: string) =>
    request<Transfer>(`/stock/transfers/${id}/cancel`, { method: "POST", body: { note } }),
  dispatchTransfer: (id: string) =>
    request<Transfer>(`/stock/transfers/${id}/dispatch`, { method: "POST" }),
  receiveTransfer: (id: string, received: Record<string, string>) =>
    request<Transfer>(`/stock/transfers/${id}/receive`, { method: "POST", body: { received } }),

  // Purchasing
  returnableLines: (saleId: string) =>
    request<{ sale_id: string; lines: ReturnableLine[] }>(
      `/sales/${saleId}/returnable`,
    ),
  saleReturns: (saleId: string) =>
    request<SaleReturn[]>(`/sales/${saleId}/returns`),
  recordReturn: (
    saleId: string,
    body: {
      lines: { sale_line_id: string; quantity: string; restock?: boolean }[];
      reason: string;
      refund_method?: string;
      note?: string;
      idempotency_key?: string;
    },
  ) =>
    request<SaleReturn>(`/sales/${saleId}/returns`, { method: "POST", body }),

  purchases: (
    params: {
      /** A purchase number, part of the supplier's name, or their invoice number. */
      q?: string;
      supplier_id?: string;
      branch_id?: string;
      date_from?: string;
      date_to?: string;
      limit?: number;
      offset?: number;
    } = {},
  ) => request<Page<Purchase>>(`/purchases${toQuery(params)}`),
  purchase: (id: string) => request<Purchase>(`/purchases/${id}`),
  receivePurchase: (body: Record<string, unknown>) =>
    request<PurchaseResponse>("/purchases", { method: "POST", body }),

  // What sells too cheaply since it was last bought, and raising prices
  prices: () => request<PricesToLookAt>("/prices"),
  priceKinds: () => request<PriceKind[]>("/prices/kinds"),
  priceList: (params: { scope: RaiseScope; category_id?: string; rate?: string }) =>
    request<PriceList>(`/prices/list${toQuery(params)}`),
  raisePrices: (body: {
    lines: NewPrice[];
    scope?: RaiseScope;
    category_id?: string | null;
    rate?: string;
    idempotency_key: string;
  }) => request<PricesChanged>("/prices/raise", { method: "POST", body }),
  putPricesBack: (raiseId: string) =>
    request<PricesChanged>(`/prices/raises/${raiseId}/put-back`, { method: "POST" }),
  /** Says no more of a price until its goods cost more than `cost`; null says it again. */
  leavePrice: (of: { variant_id: string; pack_id: string | null; cost: string | null }) =>
    request<{ before: string | null }>("/prices/leave", { method: "POST", body: of }),
  /**
   * What one really cost, where its purchase had a slip of the finger; and
   * what of these goods, and of their packs, sells too cheaply even so.
   */
  correctCost: (of: { variant_id: string; pack_id: string | null; cost: string }) =>
    request<{ cost: string; too_low: TooCheap[] }>("/prices/cost", {
      method: "POST",
      body: of,
    }),

  // Expenses
  expenses: (
    params: {
      q?: string;
      category?: string;
      branch_id?: string;
      date_from?: string;
      date_to?: string;
      status?: "recorded" | "voided" | "all";
      mine?: boolean;
      limit?: number;
      offset?: number;
    } = {},
  ) => request<ExpensePage>(`/expenses${toQuery(params)}`),
  recordExpense: (body: {
    category: ExpenseCategory;
    amount: string;
    spent_on?: string;
    branch_id?: string;
    payment_method?: string;
    paid_to?: string;
    note?: string;
    idempotency_key?: string;
  }) => request<Expense>("/expenses", { method: "POST", body }),
  voidExpense: (id: string, reason: string) =>
    request<Expense>(`/expenses/${id}/void`, { method: "POST", body: { reason } }),

  // Sales
  createSale: (body: Record<string, unknown>) =>
    request<SaleResponse>("/sales", { method: "POST", body }),
  sales: (
    params: {
      branch_id?: string;
      customer_id?: string;
      /** A sale number, or part of a customer's name. */
      q?: string;
      date_from?: string;
      date_to?: string;
      /** Only what was cancelled on this day, whenever it was sold. */
      cancelled_on?: string;
      status?: "completed" | "voided" | "all";
      /** The order, which is also the grouping. */
      sort?: SaleSort;
      direction?: "asc" | "desc";
      limit?: number;
      offset?: number;
    } = {},
  ) => request<Page<Sale>>(`/sales${toQuery(params)}`),
  sale: (id: string) => request<Sale>(`/sales/${id}`),
  receipt: (id: string) => request<Receipt>(`/sales/${id}/receipt`),
  voidSale: (id: string, reason: string) =>
    request<Sale>(`/sales/${id}/void`, { method: "POST", body: { reason } }),

  // Contacts
  customers: (params: { q?: string; limit?: number } = {}) =>
    request<Page<Customer>>(`/customers${toQuery(params)}`),
  createCustomer: (body: Record<string, unknown>) =>
    request<Customer>("/customers", { method: "POST", body }),
  updateCustomer: (id: string, body: Record<string, unknown>) =>
    request<Customer>(`/customers/${id}`, { method: "PATCH", body }),
  customerHistory: (id: string) => request<CustomerHistory>(`/customers/${id}/history`),
  suppliers: (params: { q?: string; limit?: number } = {}) =>
    request<Page<Supplier>>(`/suppliers${toQuery(params)}`),
  createSupplier: (body: Record<string, unknown>) =>
    request<Supplier>("/suppliers", { method: "POST", body }),
  updateSupplier: (id: string, body: Record<string, unknown>) =>
    request<Supplier>(`/suppliers/${id}`, { method: "PATCH", body }),

  // Credit
  creditSummary: (kind: "receivable" | "payable") =>
    request<CreditSummary>(`/credit/summary?kind=${kind}`),
  creditTransactions: (
    params: {
      kind?: string;
      view?: string;
      branch_id?: string;
      /** A reference, or part of the other party's name. */
      q?: string;
      sort?: CreditSort;
      direction?: "asc" | "desc";
      limit?: number;
      offset?: number;
    } = {},
  ) => request<Page<CreditTransaction>>(`/credit/transactions${toQuery(params)}`),
  creditTransaction: (id: string) => request<CreditTransaction>(`/credit/transactions/${id}`),
  creditPayments: (id: string) => request<Payment[]>(`/credit/transactions/${id}/payments`),
  creditActivities: (id: string) => request<FollowUp[]>(`/credit/transactions/${id}/activities`),
  recordCreditPayment: (
    id: string,
    body: {
      amount: string;
      method: string;
      reference?: string;
      note?: string;
      paid_on?: string;
      idempotency_key?: string;
      /** The money that came in for it, when the bank's message was seen. */
      arrival_id?: string;
      /** Said yes to "is this another payment?" (the refusal `already_down`). */
      is_another?: boolean;
    },
  ) =>
    request<CreditTransaction>(`/credit/transactions/${id}/payments`, { method: "POST", body }),
  reversePayment: (paymentId: string, reason: string) =>
    request<Payment>(`/credit/payments/${paymentId}/reverse`, { method: "POST", body: { reason } }),
  changeDueDate: (id: string, body: { due_date?: string | null; due_date_preset?: string; note?: string }) =>
    request<CreditTransaction>(`/credit/transactions/${id}/due-date`, { method: "PATCH", body }),
  cancelCredit: (id: string, reason: string) =>
    request<CreditTransaction>(`/credit/transactions/${id}/cancel`, { method: "POST", body: { reason } }),
  addFollowUp: (id: string, body: Record<string, unknown>) =>
    request<FollowUp>(`/credit/transactions/${id}/activities`, { method: "POST", body }),
  /** Money for whatever they owe, off the debts that come first. */
  payForCustomer: (
    id: string,
    body: {
      amount: string;
      method: string;
      reference?: string;
      note?: string;
      idempotency_key?: string;
      arrival_id?: string;
      is_another?: boolean;
    },
  ) => request<CustomerPaid>(`/customers/${id}/payments`, { method: "POST", body }),
  /** A debt from the paper notebook: no sale, and no goods leave the shelf. */
  writeDownDebt: (
    id: string,
    body: {
      amount: string;
      issued_on?: string;
      due_date?: string;
      what_for?: string;
      idempotency_key?: string;
    },
  ) => request<CreditTransaction>(`/customers/${id}/debts`, { method: "POST", body }),

  // A customer's own page (docs/debt-page.md)
  openCustomerPage: (id: string) =>
    request<{ link: string }>(`/customers/${id}/page`, { method: "POST" }),
  closeCustomerPage: (id: string) => request<void>(`/customers/${id}/page`, { method: "DELETE" }),
  messageFor: (id: string, body: { kind: MessageKind; credit_id?: string; payment_id?: string }) =>
    request<DebtMessage>(`/customers/${id}/message`, { method: "POST", body }),
  /** It was handed to this phone's SMS, or to Telegram. */
  messageSent: (id: string, body: { language: "am" | "en"; payment_id?: string }) =>
    request<{ id: string | null }>(`/customers/${id}/message/sent`, { method: "POST", body }),
  messageNotSent: (id: string, noted: string) =>
    request<void>(`/customers/${id}/message/sent/${noted}`, { method: "DELETE" }),
  keepReminderWords: (language: "am" | "en", words: string) =>
    request<{ words: string }>("/credit/reminder-words", { method: "PUT", body: { language, words } }),
  claims: () => request<PaymentClaim[]>("/credit/claims"),
  answerClaim: (claim: PaymentClaim, came: boolean) =>
    request<PaymentClaim>(`/customers/${claim.customer_id}/claims/${claim.id}`, {
      method: "POST",
      body: { came },
    }),
  payTo: () => request<PayTo>("/business/pay-to"),
  setPayTo: (accounts: Array<{ bank: string; account_name: string; account_number: string }>) =>
    request<PayTo>("/business/pay-to", { method: "PUT", body: { accounts } }),
  exportCredit: (kind: string, view: string, q?: string) =>
    download(
      `/credit/transactions/export${toQuery({ kind, view, q })}`,
      `suqe-${kind}s.csv`,
    ),

  // Online shop
  store: () => request<Store>("/shop/settings"),
  updateStore: (body: Record<string, unknown>) =>
    request<Store>("/shop/settings", { method: "PATCH", body }),
  listPublishedOnMarketplace: () =>
    request<{ listed: number }>("/shop/marketplace/list-published", { method: "POST" }),
  enquiries: (params: { status?: string; limit?: number } = {}) =>
    request<Page<Enquiry>>(`/shop/enquiries${toQuery(params)}`),
  updateEnquiry: (id: string, status: string) =>
    request<Enquiry>(`/shop/enquiries/${id}?status=${status}`, { method: "PATCH" }),
  shopSummary: () => request<{ proforma_requests: number; new_enquiries: number }>("/shop/summary"),
  quotations: (params: { status?: string; limit?: number } = {}) =>
    request<Page<Quotation>>(`/shop/quotations${toQuery(params)}`),
  quotation: (id: string) => request<Quotation>(`/shop/quotations/${id}`),
  updateQuotation: (id: string, body: Record<string, unknown>) =>
    request<Quotation>(`/shop/quotations/${id}`, { method: "PATCH", body }),
  cancelQuotation: (id: string, reason?: string) =>
    request<Quotation>(`/shop/quotations/${id}/cancel`, { method: "POST", body: { reason: reason || undefined } }),
  createQuotation: (body: Record<string, unknown>) =>
    request<Quotation>("/shop/quotations", { method: "POST", body }),
  sendQuotation: (id: string) =>
    request<Quotation>(`/shop/quotations/${id}/send`, { method: "POST" }),
  convertQuotation: (id: string, body: Record<string, unknown>) =>
    request<SaleResponse>(`/shop/quotations/${id}/convert`, { method: "POST", body }),

  // Business, branches, team
  business: () => request<Business>("/business"),
  updateBusiness: (body: Record<string, unknown>) =>
    request<Business>("/business", { method: "PATCH", body }),
  uploadLogo: (picture: Blob, name: string) => {
    const form = new FormData();
    form.append("file", picture, name);
    return upload<Business>("/business/logo", form);
  },
  removeLogo: () => request<Business>("/business/logo", { method: "DELETE" }),
  branches: () => request<Branch[]>("/branches"),
  createBranch: (body: Record<string, unknown>) =>
    request<Branch>("/branches", { method: "POST", body }),
  updateBranch: (id: string, body: Record<string, unknown>) =>
    request<Branch>(`/branches/${id}`, { method: "PATCH", body }),
  team: () => request<Membership[]>("/team"),
  invite: (body: Record<string, unknown>) =>
    request<Membership>("/team/invite", { method: "POST", body }),
  /** A fresh code: to join for an invitation, to reset a password otherwise. */
  giveAccessCode: (id: string) =>
    request<Membership>(`/team/${id}/access-code`, { method: "POST" }),
  updateMembership: (id: string, body: Record<string, unknown>) =>
    request<Membership>(`/team/${id}`, { method: "PATCH", body }),
  roles: () => request<Role[]>("/roles"),
  subscription: () => request<Subscription>("/subscription"),
  /** The slip for a plan, for Suqe to check: a photo or a PDF. */
  sendSubscriptionSlip: (form: FormData) => upload<SubscriptionSlip>("/subscription/slips", form),

  // Notifications
  notifications: (params: { unread_only?: boolean; limit?: number } = {}) =>
    request<NotificationPage>(`/notifications${toQuery(params)}`),
  markNotificationRead: (id: string) =>
    request<{ ok: boolean }>(`/notifications/${id}/read`, { method: "POST" }),

  // Reports
  salesReport: (period: ReportPeriod, branchId?: string) =>
    request<SalesReport>(`/reports/sales${toQuery({ period, branch_id: branchId })}`),
  exportSalesReport: (period: ReportPeriod) =>
    download(`/reports/sales/export?period=${period}`, "suqe-sales.csv"),
  productReport: (period: ReportPeriod) => request<ProductReport>(`/reports/products?period=${period}`),
  branchReport: (period: ReportPeriod) => request<BranchReport>(`/reports/branches?period=${period}`),
  inventoryReport: () => request<InventoryReport>("/reports/inventory"),
  expenseReport: (period: ReportPeriod, branchId?: string) =>
    request<ExpenseReport>(`/reports/expenses${toQuery({ period, branch_id: branchId })}`),
  creditReport: (kind: "receivable" | "payable") =>
    request<CreditReport>(`/reports/credit?kind=${kind}`),
  cashDay: (day?: string, branchId?: string) =>
    request<CashDay>(`/reports/cash-day${toQuery({ day, branch_id: branchId })}`),
  countCash: (body: {
    day: string;
    branch_id: string;
    opening_float: string;
    counted: string;
    note?: string;
  }) => request<CashDay>("/reports/cash-day/count", { method: "PUT", body }),

  // How the day went, and having it come every evening on Telegram
  dayAnswer: (day?: string) => request<DayAnswer>(`/evening-message/day${toQuery({ on: day })}`),
  eveningMessage: () => request<EveningMessage>("/evening-message"),
  connectCode: () => request<ConnectCode>("/evening-message/code", { method: "POST" }),
  changeEveningMessage: (body: { send_at?: number; language?: "am" | "en"; is_on?: boolean }) =>
    request<EveningMessage>("/evening-message", { method: "PATCH", body }),
  disconnectTelegram: () => request<void>("/evening-message", { method: "DELETE" }),
  stopEveningMessageFor: (id: string) =>
    request<void>(`/evening-message/others/${id}`, { method: "DELETE" }),

  // Five items a day, counted on the shelf
  fiveItems: (day?: string, branchId?: string) =>
    request<FiveItems>(`/stock/spot-check${toQuery({ day, branch_id: branchId })}`),
  beginFiveItems: (branchId: string) =>
    request<BranchCount>("/stock/spot-check", { method: "POST", body: { branch_id: branchId } }),
  /** `tries` is how often it was counted when this number was typed. */
  countFiveItem: (id: string, counted: number, tries: number) =>
    request<BranchCount>(`/stock/spot-check/items/${id}`, {
      method: "PUT",
      body: { counted: String(counted), tries },
    }),
  explainFiveItem: (id: string, note: string) =>
    request<BranchCount>(`/stock/spot-check/items/${id}/note`, { method: "PUT", body: { note } }),
  putFiveItemRight: (id: string) =>
    request<BranchCount>(`/stock/spot-check/items/${id}/put-right`, { method: "POST" }),

  // Did the money come in?
  paymentCheck: () => request<PaymentCheck>("/payment-check"),
  waitAtTill: (on: boolean) =>
    request<PaymentCheck>("/payment-check", { method: "PATCH", body: { at_till: on } }),
  stopPaymentPhone: (id: string) =>
    request<PaymentCheck>(`/payment-check/phones/${id}`, { method: "DELETE" }),
  findMoney: (amount: string, method: string) =>
    request<MoneyLook>(`/payment-check/find${toQuery({ amount, method })}`),
  checkPaymentNumber: (body: { number: string; amount: string; method: string }) =>
    request<MoneyNumber>("/payment-check/number", { method: "POST", body }),
  moneyDay: (day?: string, branchId?: string) =>
    request<MoneyDay>(`/payment-check/day${toQuery({ day, branch_id: branchId })}`),
  tieMoney: (arrivalId: string, paymentId: string) =>
    request<void>(`/payment-check/arrivals/${arrivalId}/payment/${paymentId}`, { method: "PUT" }),
  untieMoney: (arrivalId: string, paymentId: string) =>
    request<void>(`/payment-check/arrivals/${arrivalId}/payment/${paymentId}`, {
      method: "DELETE",
    }),
  setMoneyAside: (arrivalId: string, on: boolean) =>
    request<void>(`/payment-check/arrivals/${arrivalId}/aside`, { method: on ? "PUT" : "DELETE" }),
  /** Who may have sent this money, of everybody who owes: the likeliest first. */
  likelyPayers: (arrivalId: string) =>
    request<LikelyPayer[]>(`/payment-check/arrivals/${arrivalId}/customers`),
  /** It was for what this customer owes. */
  moneyForDebt: (arrivalId: string, customerId: string) =>
    request<void>(`/payment-check/arrivals/${arrivalId}/debt`, {
      method: "POST",
      body: { customer_id: customerId },
    }),
  saySeen: (paymentId: string, on: boolean) =>
    request<void>(`/payment-check/payments/${paymentId}/seen`, { method: on ? "PUT" : "DELETE" }),
};

function toQuery(params: Record<string, unknown>): string {
  const search = new URLSearchParams();
  for (const [key, value] of Object.entries(params)) {
    if (value === undefined || value === null || value === "") continue;
    // An array becomes one parameter per element — `status=a&status=b` — which
    // is what the API reads as a list. Joining them with a comma would arrive
    // as a single nonsense value.
    if (Array.isArray(value)) {
      for (const item of value) {
        if (item !== undefined && item !== null && item !== "") search.append(key, String(item));
      }
    } else {
      search.append(key, String(value));
    }
  }
  const query = search.toString();
  return query ? `?${query}` : "";
}
