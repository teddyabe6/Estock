"use client";

import { useAbout } from "@/lib/about";
import { tr } from "@/lib/i18n";
import { localPhone, telHref } from "@/lib/phone";

/**
 * "Need help? Call Suqe support: 0911 22 33 44 · @suqe_support", or nothing
 * at all until the operator has set a contact in the console: a line that
 * names no way to reach anybody helps nobody.
 */
export function SupportContact({ lead, className }: { lead?: string; className?: string }) {
  const about = useAbout();
  const support = about?.support;
  if (!support || (!support.phone && !support.telegram && !support.email)) return null;

  const ways = [];
  if (support.phone) {
    ways.push(
      <a key="phone" href={telHref(support.phone)} className="num">
        {localPhone(support.phone)}
      </a>,
    );
  }
  if (support.telegram) {
    ways.push(
      <a key="telegram" href={`https://t.me/${support.telegram}`} target="_blank" rel="noreferrer">
        @{support.telegram}
      </a>,
    );
  }
  if (support.email) {
    ways.push(
      <a key="email" href={`mailto:${support.email}`}>
        {support.email}
      </a>,
    );
  }

  return (
    <p className={className ?? "sub support-contact"}>
      <span>{lead ?? tr("Need help? Call Suqe support:")}</span>{" "}
      {ways.map((way, index) => (
        // The dot stays with the way before it, so a line never starts with one.
        <span key={index} className="support-way">
          {way}
          {index < ways.length - 1 && " ·"}{" "}
        </span>
      ))}
    </p>
  );
}
