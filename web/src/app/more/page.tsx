"use client";

import Link from "next/link";

import { AppShell } from "@/components/AppShell";
import { LanguageSwitch } from "@/components/LanguageSwitch";
import { GuideLink, LegalLinks } from "@/components/LegalPage";
import { SupportContact } from "@/components/SupportContact";
import { PageHead } from "@/components/ui";
import { seesFiveItems } from "@/lib/five-items";
import { roleName } from "@/lib/format";
import { seesPrices } from "@/lib/prices";
import { useSession } from "@/lib/session";
import { tr } from "@/lib/i18n";

/** Everything that does not earn a place in the primary navigation (PRD 7). */
export default function MorePage() {
  return (
    <AppShell>
      <More />
    </AppShell>
  );
}

function More() {
  const { session, can, canWrite, signOut } = useSession();
  const items = [
    // The phone's bottom tab bar carries five tabs, so these two live here as
    // well — hidden on a wider screen, where the bar already has them.
    {
      href: "/products",
      label: tr("Products"),
      sub: tr("Catalogue, prices, barcodes and stock levels"),
      show: can("product:view"),
      phoneOnly: true,
    },
    {
      href: "/reports",
      label: tr("Reports"),
      sub: tr("Sales, profit, stock movement and credit"),
      show: can("report:sales"),
      phoneOnly: true,
    },
    {
      href: "/purchases",
      label: tr("Purchases"),
      sub: tr("What you bought, each with its number. The stock goes up as you save."),
      show: can("purchase:view") || can("purchase:create"),
    },
    {
      href: "/products/prices",
      label: tr("Prices to look at"),
      sub: tr("What sells too cheaply, and raising prices"),
      show: seesPrices(can),
    },
    {
      href: "/expenses",
      label: tr("Expenses"),
      sub: tr("Rent, wages, transport: where the money goes."),
      show: can("expense:view") || can("expense:create"),
    },
    {
      href: "/cash",
      label: tr("End of day"),
      sub: tr("The day's money, and counting the drawer"),
      show: can("report:sales"),
    },
    {
      href: "/stock/five",
      label: tr("Count five items"),
      sub: tr("Two minutes a day. The app picks them."),
      show: seesFiveItems(can, canWrite),
    },
    {
      href: "/evening",
      label: tr("Evening message"),
      sub: tr("All is good, or where to look"),
      show: can("report:sales"),
    },
    {
      href: "/credit",
      label: tr("Credit"),
      sub: tr("Receivables, payables, payments and follow-up"),
      show: can("credit:view"),
    },
    {
      href: "/contacts",
      label: tr("Customers & suppliers"),
      sub: tr("Contact details, history and balances"),
      show: can("customer:view") || can("supplier:view"),
    },
    {
      href: "/notifications",
      label: tr("Notifications"),
      sub: tr("Reminders, low-stock alerts and new enquiries"),
      show: true,
    },
    {
      href: "/subscription",
      label: tr("Your Suqe plan"),
      sub: tr("Choose a plan, pay, and see what you paid"),
      show: can("business:view"),
    },
    {
      href: "/settings",
      label: tr("Settings"),
      sub: tr("Business details, branches, team, pricing and subscription"),
      show: can("business:view"),
    },
  ].filter((item) => item.show);

  return (
    <>
      <PageHead
        title={tr("More")}
        subtitle={session ? `${session.user.full_name} · ${roleName(session.role)}` : ""}
      />
      <div className="card">
        <ul className="menu-list">
          {items.map((item) => (
            <li key={item.href} className={item.phoneOnly ? "phone-only" : undefined}>
              <Link href={item.href}>
                {item.label}
                <span className="sub">{item.sub}</span>
              </Link>
            </li>
          ))}
        </ul>
      </div>
      <div className="card">
        <div className="card-title">{tr("Language")}</div>
        <LanguageSwitch />
      </div>
      <div className="card">
        <div className="card-title">{tr("Help")}</div>
        <p style={{ marginTop: 0 }}>
          <GuideLink />
          <span className="sub">{tr("Step by step, with pictures")}</span>
        </p>
        <SupportContact lead={tr("Call Suqe support:")} className="support-contact" />
        <p className="sub" style={{ marginBottom: 0 }}>
          <LegalLinks />
        </p>
      </div>
      <div className="card">
        <div className="row" style={{ justifyContent: "space-between" }}>
          <button type="button" className="secondary" onClick={signOut}>
            {tr("Sign out")}
          </button>
          {!session?.is_support && (
            <Link href="/more/delete-account" className="danger-link">
              {tr("Delete your account")}
            </Link>
          )}
        </div>
      </div>
    </>
  );
}
