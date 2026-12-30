"use client";

/** The signed-in frame: short primary navigation and a session guard (PRD 7). */

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useEffect, useState, type ReactNode } from "react";

import { BrandLockup } from "@/components/Brand";
import { GuideLink } from "@/components/LegalPage";
import { NavIcon, type NavIconName } from "@/components/NavIcons";
import { getAdminToken } from "@/lib/admin";
import { api } from "@/lib/api";
import { seesFiveItems } from "@/lib/five-items";
import { roleName, shortDate } from "@/lib/format";
import { LanguageSwitch } from "@/components/LanguageSwitch";
import { useSession } from "@/lib/session";
import { english, tr } from "@/lib/i18n";

/**
 * Kept short on purpose, and in the order the PRD suggests for the web:
 * Home, Sales, Products, Stock, Online Shop, Reports and More. Each entry is
 * hidden unless the user may use it; everything else lives under More.
 *
 * `phone` marks the five the PRD suggests for a phone (7): Home, Sales, Stock,
 * Shop and More. The other two are not taken away — on a phone they step back
 * into More, which is what More is for. The icon is drawn only there, where
 * the bar sits at the bottom of the screen and a bare label is too thin a
 * thing to aim a thumb at.
 */
const NAV = [
  { href: "/", label: english("Home"), permission: null, icon: "home", phone: true },
  { href: "/sales", label: english("Sales"), permission: "sale:view", icon: "sales", phone: true },
  { href: "/products", label: english("Products"), permission: "product:view", icon: "products", phone: false },
  { href: "/stock", label: english("Stock"), permission: "stock:view", icon: "stock", phone: true },
  { href: "/shop", label: english("Shop"), permission: "shop:view", icon: "shop", phone: true },
  { href: "/reports", label: english("Reports"), permission: "report:sales", icon: "reports", phone: false },
  { href: "/more", label: english("More"), permission: null, icon: "more", phone: true },
] as const;

/** Routes reached from More, so the More tab stays highlighted while on them. */
const MORE_ROUTES = [
  "/more",
  "/credit",
  "/contacts",
  "/notifications",
  "/settings",
  "/subscription",
  "/purchases",
  "/expenses",
  "/cash",
  "/evening",
];

/**
 * A desktop has the room the tabs do not: its sidebar lists every section,
 * so Credit and Customers are a click away rather than behind More.
 */
const SIDE: {
  href: string;
  label: string;
  icon: NavIconName;
  /** Any one of these, or anybody with none; or a rule of its own. */
  can: string[] | typeof seesFiveItems;
}[] = [
  { href: "/", label: english("Home"), icon: "home", can: [] },
  { href: "/sales", label: english("Sales"), icon: "sales", can: ["sale:view"] },
  { href: "/products", label: english("Products"), icon: "products", can: ["product:view"] },
  { href: "/stock", label: english("Stock"), icon: "stock", can: ["stock:view"] },
  { href: "/purchases", label: english("Purchases"), icon: "purchases", can: ["purchase:view", "purchase:create"] },
  { href: "/expenses", label: english("Expenses"), icon: "expenses", can: ["expense:view", "expense:create"] },
  { href: "/cash", label: english("End of day"), icon: "cash", can: ["report:sales"] },
  { href: "/stock/five", label: english("Count five items"), icon: "five", can: seesFiveItems },
  { href: "/evening", label: english("Evening message"), icon: "moon", can: ["report:sales"] },
  { href: "/shop", label: english("Online shop"), icon: "shop", can: ["shop:view"] },
  { href: "/contacts", label: english("Customers & suppliers"), icon: "customers", can: ["customer:view", "supplier:view"] },
  { href: "/credit", label: english("Credit"), icon: "credit", can: ["credit:view"] },
  { href: "/reports", label: english("Reports"), icon: "reports", can: ["report:sales"] },
];

export function AppShell({ children }: { children: ReactNode }) {
  const { session, loading, signOut, can, canWrite, refresh } = useSession();
  const router = useRouter();
  const pathname = usePathname();
  const [unread, setUnread] = useState(0);
  const [isOperator, setIsOperator] = useState(false);
  const [keeping, setKeeping] = useState(false);
  const [kept, setKept] = useState<string | null>(null);

  /** The owner changed their mind about deleting the shop. */
  async function keepShop() {
    setKeeping(true);
    try {
      await api.keepShop();
      await refresh();
      setKept(tr("The shop will not be deleted. Open the online shop again from Online shop."));
    } catch {
      setKept(null);
    } finally {
      setKeeping(false);
    }
  }

  useEffect(() => {
    if (!loading && !session) router.replace("/sign-in");
  }, [loading, session, router]);

  /**
   * Show the way back to the console only to somebody who is signed in to it.
   *
   * A shop owner has no business seeing a link to the operator's console, and
   * would only click it and meet a sign-in that is not theirs. An operator who
   * went into a shop through support access, though, needs a way out —
   * otherwise the only route back is remembering the URL.
   *
   * Read in an effect because localStorage does not exist while rendering on
   * the server, and checked on each navigation in case they signed out of the
   * console in another tab.
   */
  useEffect(() => {
    setIsOperator(Boolean(getAdminToken()));
  }, [pathname]);

  // The unread badge: a light poll, so a reminder or an enquiry shows up
  // without a page reload (PRD 11.4 — in-app is the first channel).
  useEffect(() => {
    if (!session) return;
    let cancelled = false;
    const poll = () =>
      api
        .notifications({ unread_only: true, limit: 1 })
        .then((page) => {
          if (!cancelled) setUnread(page.unread);
        })
        .catch(() => undefined);
    void poll();
    const timer = setInterval(poll, 60_000);
    return () => {
      cancelled = true;
      clearInterval(timer);
    };
  }, [session, pathname]);

  if (loading) {
    return (
      <div className="shell">
        <main>
          <p className="muted">{tr("Loading…")}</p>
        </main>
      </div>
    );
  }

  if (!session) return null;

  const items = NAV.filter((item) => !item.permission || can(item.permission));
  const isCurrent = (href: string) => {
    if (href === "/") return pathname === "/";
    if (href === "/more") return MORE_ROUTES.some((route) => pathname.startsWith(route));
    return pathname.startsWith(href);
  };

  const sideItems = SIDE.filter(({ can: needs }) =>
    typeof needs === "function"
      ? needs(can, canWrite)
      : needs.length === 0 || needs.some((permission) => can(permission)),
  );
  const onPage = (href: string) => (href === "/" ? pathname === "/" : pathname.startsWith(href));
  // Counting five items stands under Stock in the address and beside it in
  // the sidebar: the longest that fits is where somebody is.
  const sideHere = sideItems
    .map((item) => item.href)
    .filter(onPage)
    .sort((a, b) => b.length - a.length)[0];

  return (
    <div className="shell has-tabbar has-sidebar">
      <aside className="sidebar">
        <Link href="/" className="side-brand" aria-label={tr("ሱቄ (Suqe) — Home")}>
          <BrandLockup size={36} />
        </Link>
        {can("sale:create") && (
          <Link
            href="/sales/new"
            className="side-new"
            aria-current={pathname === "/sales/new" ? "page" : undefined}
          >
            <NavIcon name="plus" />
            <span>{tr("New sale")}</span>
          </Link>
        )}
        <nav className="side-nav" aria-label={tr("Sections")}>
          {sideItems.map((item) => (
            <Link
              key={item.href}
              href={item.href}
              aria-current={
                item.href === sideHere && pathname !== "/sales/new" ? "page" : undefined
              }
            >
              <NavIcon name={item.icon} />
              <span>{tr(item.label)}</span>
            </Link>
          ))}
          <div className="side-rule" role="separator" />
          <Link href="/notifications" aria-current={onPage("/notifications") ? "page" : undefined}>
            <NavIcon name="bell" />
            <span>{tr("Notifications")}</span>
            {unread > 0 && <span className="side-count">{unread > 99 ? "99+" : unread}</span>}
          </Link>
          {can("business:view") && (
            <Link href="/settings" aria-current={onPage("/settings") ? "page" : undefined}>
              <NavIcon name="settings" />
              <span>{tr("Settings")}</span>
            </Link>
          )}
          <GuideLink className="side-guide" />
        </nav>
        <div className="side-foot">
          <LanguageSwitch />
        </div>
      </aside>

      <div className="shell-main">
        <header className="topbar">
          <Link href="/" className="brand">
            {session.tenant_name}
          </Link>
          <div className="row">
            <Link
              href="/notifications"
              className="bell"
              aria-label={unread ? tr("{count} unread notifications", { count: unread }) : tr("Notifications")}
            >
              <NavIcon name="bell" />
              {unread > 0 && <span className="bell-count">{unread > 99 ? "99+" : unread}</span>}
            </Link>
            {isOperator && (
              <Link href="/admin" className="btn secondary console-link">
                {tr("Console")}
              </Link>
            )}
            <div className="who">
              {session.user.full_name}
              <br />
              <span className="muted">
                {session.is_support ? tr("support (read-only)") : roleName(session.role)}
              </span>
            </div>
            <button type="button" className="secondary" onClick={signOut}>
              {tr("Sign out")}
            </button>
          </div>
        </header>

        <nav className="nav tabbar" aria-label={tr("Primary")}>
          {items.map((item) => (
            <Link
              key={item.href}
              href={item.href}
              data-phone={item.phone ? "yes" : "no"}
              aria-current={isCurrent(item.href) ? "page" : undefined}
            >
              <NavIcon name={item.icon} />
              <span>{tr(item.label)}</span>
            </Link>
          ))}
        </nav>

        {session.is_support && (
          <div style={{ padding: "0 var(--gutter)", marginTop: 12 }}>
            <div className="alert warn" role="status">
              {tr("Platform support session: you can look at this business but not change anything. The access is recorded in the business's audit log.")}
            </div>
          </div>
        )}

        {session.deletion_due_on && (
          <div style={{ padding: "0 var(--gutter)", marginTop: 12 }}>
            {/* The only owner deleted their account: every page says when
                the shop goes, and the owner can still keep it. */}
            <div className="alert warn plan-banner" role="status">
              <span>
                {tr("This shop will be deleted on {date}.", { date: shortDate(session.deletion_due_on) })}
              </span>
              {session.role === "owner" && !session.is_support && (
                <button
                  type="button"
                  className="link plan-banner-link"
                  onClick={() => void keepShop()}
                  disabled={keeping}
                >
                  {tr("Keep the shop")}
                </button>
              )}
            </div>
          </div>
        )}
        {kept && !session.deletion_due_on && (
          <div style={{ padding: "0 var(--gutter)", marginTop: 12 }}>
            <div className="alert ok" role="status">
              {kept}
            </div>
          </div>
        )}

        {(session.subscription.read_only || session.subscription.message) &&
          !pathname.startsWith("/subscription") && (
            <div style={{ padding: "0 var(--gutter)", marginTop: 12 }}>
              {/* Read-only, a slip being checked, or a trial in its last week:
                  each says so on every page, with the way to the plan page. */}
              <div
                className={`alert ${session.subscription.read_only ? "warn" : "ok"} plan-banner`}
                role="status"
              >
                <span>
                  {session.subscription.message ??
                    tr("This account is read-only. Your data is safe — subscribe to record new transactions.")}
                </span>
                <Link href="/subscription" className="plan-banner-link">
                  {session.subscription.payment_under_review
                    ? tr("See your plan")
                    : session.subscription.read_only
                      ? tr("Choose a plan")
                      : tr("See the plans")}
                </Link>
              </div>
            </div>
          )}

        <main>{children}</main>
      </div>
    </div>
  );
}
