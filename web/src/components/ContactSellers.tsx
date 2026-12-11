"use client";

/**
 * "View contact" in a basket, beside the proforma request, for a buyer who
 * would rather call or message the seller: each shop's phone number, and a
 * Telegram link when the shop has set its username.
 *
 * The numbers are a tap away rather than on show, so the page still leads
 * with the request; in the marketplace they are only fetched when asked for.
 */

import { useState } from "react";

import { Alert } from "@/components/ui";
import { tr } from "@/lib/i18n";
import { localPhone, telHref, telegramName } from "@/lib/phone";

export type SellerContact = {
  /** The shop's name, as the buyer saw it in the basket. */
  name: string;
  phone: string | null;
  telegram: string | null;
};

export function ContactSellers({
  sellers,
  load,
}: {
  /** How many shops are in the basket: one seller, or several. */
  sellers: number;
  /** The contacts, fetched or already at hand. */
  load: () => Promise<SellerContact[]>;
}) {
  const [contacts, setContacts] = useState<SellerContact[] | null>(null);
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  const several = sellers > 1;

  async function show() {
    setBusy(true);
    setFailed(false);
    try {
      setContacts(await load());
    } catch {
      setFailed(true);
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className="card contact-sellers">
      <div className="card-title">{several ? tr("Contact the sellers") : tr("Contact the seller")}</div>
      <p className="muted">
        {several
          ? tr("Call or message each shop about prices, stock or delivery.")
          : tr("Call or message the seller about prices, stock or delivery.")}
      </p>
      {contacts === null ? (
        <>
          {failed && <Alert>{tr("Could not load the contacts. Try again.")}</Alert>}
          <button type="button" className="secondary" onClick={show} disabled={busy}>
            {busy ? tr("Loading…") : several ? tr("View contacts") : tr("View contact")}
          </button>
        </>
      ) : (
        <ul className="contact-list">
          {contacts.map((contact, index) => (
            <ContactRow key={`${contact.name}-${index}`} contact={contact} showName={several} />
          ))}
        </ul>
      )}
    </section>
  );
}

function ContactRow({ contact, showName }: { contact: SellerContact; showName: boolean }) {
  const telegram = telegramName(contact.telegram);
  const phone = contact.phone?.trim() || null;
  return (
    <li>
      {showName && <strong className="contact-name">{contact.name}</strong>}
      {phone || telegram ? (
        <div className="contact-ways">
          {phone && (
            <a href={telHref(phone)} className="contact-phone" aria-label={tr("Call {phone}", { phone: localPhone(phone) })}>
              <span aria-hidden="true">☎</span> {localPhone(phone)}
            </a>
          )}
          {telegram && (
            <a href={`https://t.me/${telegram}`} target="_blank" rel="noreferrer" className="contact-telegram">
              {tr("Telegram")} @{telegram}
            </a>
          )}
        </div>
      ) : (
        <span className="muted">{tr("This shop has not shared a phone number yet.")}</span>
      )}
    </li>
  );
}
