"use client";

/**
 * What a visitor sees at an address that leads nowhere.
 *
 * Without this the framework shows a page of its own: one English sentence
 * and no way on. A mistyped link to a shop, or an old one somebody was sent,
 * ended there whatever language the visitor reads.
 */

import Link from "next/link";
import { tr } from "@/lib/i18n";

export default function NotFound() {
  return (
    <div className="auth">
      <div className="card">
        <h1>{tr("This page is not here")}</h1>
        <p className="sub">
          {tr("The link may be old, or typed wrong. Check it, or start from one of these.")}
        </p>
        <div className="row">
          <Link href="/" className="btn">
            {tr("Home")}
          </Link>
          <Link href="/market" className="btn secondary">
            {tr("Back to the marketplace")}
          </Link>
        </div>
      </div>
    </div>
  );
}
