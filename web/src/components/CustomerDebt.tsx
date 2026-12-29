"use client";

/**
 * What the shop does about what a customer owes (docs/debt-page.md): writes
 * to them from its own phone, with the link to their page; answers when they
 * say they paid; and writes down what they owed before Suqe.
 */

import Link from "next/link";
import { useCallback, useEffect, useState, type FormEvent } from "react";

import { Alert, Box, EthiopianDay, Field, Tabs } from "@/components/ui";
import {
  api,
  type CustomerPage,
  type CreditTransaction,
  type DebtMessage,
  type MessageKind,
  type PaymentClaim,
} from "@/lib/api";
import { copyText } from "@/lib/copy";
import { currencySymbol, dateTime, money, paymentMethodLabel, shortDate } from "@/lib/format";
import { tr } from "@/lib/i18n";
import { LANGUAGES, type Language } from "@/lib/language";
import { ethiopianMobile } from "@/lib/phone";
import { describeError } from "@/lib/session";

// --------------------------------------------------------------------------- //
// Writing to them
// --------------------------------------------------------------------------- //

/** Whether this is a phone, whose own SMS can open: a computer has none. */
function hasSms(): boolean {
  return typeof window !== "undefined" && window.matchMedia("(pointer: coarse)").matches;
}

/**
 * The phone's own SMS with the message written in it. No standard says where
 * the words go: Android takes them after "?", an iPhone after "&", and both
 * read "?&".
 */
function smsLink(phone: string | null, text: string): string {
  const number = phone ? (ethiopianMobile(phone) ?? phone.replace(/[^\d+]/g, "")) : "";
  return `sms:${number}?&body=${encodeURIComponent(text)}`;
}

/**
 * Their chat on Telegram with the message written in it: by their name there,
 * else by their number, which opens for those who let others find them by it.
 * With neither, Telegram asks whom it is for.
 */
function telegramLink(message: DebtMessage, words: string): string {
  const text = encodeURIComponent(`${words}\n${message.link}`);
  if (message.telegram_username) return `https://t.me/${message.telegram_username}?text=${text}`;
  const mobile = ethiopianMobile(message.phone);
  if (mobile) return `https://t.me/${mobile}?text=${text}`;
  return `https://t.me/share/url?url=${encodeURIComponent(message.link)}&text=${encodeURIComponent(words)}`;
}

/**
 * A polite message with the link to their page, which this person's own phone
 * or computer sends. Suqe sends nothing to a customer (PRD 11.4).
 */
export function WriteToCustomer({
  customerId,
  name,
  kind = "reminder",
  creditId,
  paymentId,
  onClose,
}: {
  customerId: string;
  name: string;
  kind?: MessageKind;
  creditId?: string;
  paymentId?: string;
  /** `noted`: it was written down that they were written to. */
  onClose: (noted: boolean) => void;
}) {
  const [message, setMessage] = useState<DebtMessage | null>(null);
  const [language, setLanguage] = useState<Language>("am");
  const [words, setWords] = useState<Partial<Record<Language, string>>>({});
  const [isChanging, setIsChanging] = useState(false);
  const [isKept, setIsKept] = useState(false);
  const [noted, setNoted] = useState<{ id: string | null } | null>(null);
  const [isCopied, setIsCopied] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    setError(null);
    try {
      const answer = await api.messageFor(customerId, {
        kind,
        credit_id: creditId,
        payment_id: paymentId,
      });
      setMessage(answer);
      setLanguage(answer.language);
    } catch (cause) {
      setError(describeError(cause, tr("Could not write the message")));
    }
  }, [customerId, kind, creditId, paymentId]);

  useEffect(() => {
    void load();
  }, [load]);

  /** It was handed over to be sent: kept with the debts it is about. */
  async function note() {
    try {
      if (isKept && words[language] !== undefined) {
        await api.keepReminderWords(language, words[language] ?? "");
      }
      // Sent two ways, it is one message.
      if (!noted) setNoted(await api.messageSent(customerId, { language, payment_id: paymentId }));
    } catch (cause) {
      setError(describeError(cause));
    }
  }

  async function notSent() {
    if (!noted) return;
    try {
      if (noted.id) await api.messageNotSent(customerId, noted.id);
      setNoted(null);
      setIsCopied(false);
    } catch (cause) {
      setError(describeError(cause));
    }
  }

  const title = tr("Write to {name}", { name });
  if (!message) {
    return (
      <Box title={title} onClose={() => onClose(false)}>
        {error ? <Alert>{error}</Alert> : <p className="muted">{tr("Loading…")}</p>}
      </Box>
    );
  }

  const text = message.texts[language];
  const mine = words[language];
  const said = [text.opening, mine ?? text.words].filter(Boolean).join(" ");
  const whole = `${said}\n${message.link}`;

  return (
    <Box title={title} onClose={() => onClose(noted?.id != null)}>
      <Alert>{error}</Alert>
      <Before message={message} />
      <Tabs
        value={language}
        options={LANGUAGES.map((one) => ({ value: one.code, label: one.name }))}
        onChange={(next) => {
          setLanguage(next);
          setIsCopied(false);
        }}
      />
      <div className="message-bubble" lang={language}>
        {said}
        {"\n"}
        <a href={`${message.link}?shop=1`} target="_blank" rel="noreferrer">
          {message.link}
        </a>
      </div>

      {text.words !== null &&
        (isChanging ? (
          <Field label={tr("Your words at the end")}>
            <textarea
              rows={2}
              lang={language}
              value={mine ?? text.words}
              maxLength={250}
              onChange={(event) => {
                setWords({ ...words, [language]: event.target.value });
                setIsCopied(false);
              }}
            />
          </Field>
        ) : (
          <p>
            <button type="button" className="link" onClick={() => setIsChanging(true)}>
              {tr("Change the words")}
            </button>
          </p>
        ))}
      {isChanging && message.may_keep_words && (
        <label className="toggle">
          <input
            type="checkbox"
            checked={isKept}
            onChange={(event) => setIsKept(event.target.checked)}
          />
          <span>{tr("Use these words every time")}</span>
        </label>
      )}

      <div className="message-ways">
        {hasSms() && (
          <a className="btn" href={smsLink(message.phone, whole)} onClick={() => void note()}>
            {tr("SMS")}
          </a>
        )}
        <a
          className="btn"
          href={telegramLink(message, said)}
          target="_blank"
          rel="noreferrer"
          onClick={() => void note()}
        >
          {tr("Telegram")}
        </a>
        <button
          type="button"
          className="secondary"
          onClick={() => {
            void copyText(whole).then((done) => {
              setIsCopied(done);
              if (done) void note();
            });
          }}
        >
          {isCopied ? tr("Copied") : tr("Copy")}
        </button>
      </div>

      {noted ? (
        <Alert kind="ok">
          {tr("Written down: a message today.")}{" "}
          <button type="button" className="link" onClick={() => void notSent()}>
            {tr("It was not sent")}
          </button>
        </Alert>
      ) : (
        <p className="muted" style={{ margin: 0 }}>
          {tr("You send it yourself. Suqe sends nothing to your customers.")}
        </p>
      )}
      {!message.has_accounts && message.may_keep_words && kind !== "thanks" && (
        <p className="muted" style={{ marginBottom: 0 }}>
          {tr("Their page can say where to pay.")}{" "}
          <Link href="/settings#pay-to">{tr("Write your accounts")} →</Link>
        </p>
      )}
    </Box>
  );
}

/** When they were last written to, and whether they looked. */
function Before({ message }: { message: Pick<CustomerPage, "last_message_at" | "opened_at"> }) {
  const said = [
    message.last_message_at &&
      tr("Last message: {when}", { when: shortDate(message.last_message_at) }),
    message.opened_at && tr("They opened their page: {when}", { when: dateTime(message.opened_at) }),
  ].filter(Boolean);
  if (said.length === 0) return null;
  return (
    <p className="muted" style={{ margin: "0 0 10px", fontSize: "0.9rem" }}>
      {said.join(" · ")}
    </p>
  );
}

/** A customer's own page, as the shop sees to it. */
export function TheirPage({
  customerId,
  name,
  page,
  owes,
  onChanged,
}: {
  customerId: string;
  name: string;
  page: CustomerPage;
  owes: boolean;
  onChanged: () => void;
}) {
  const [isWriting, setIsWriting] = useState(false);
  const [link, setLink] = useState(page.link);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => setLink(page.link), [page.link]);

  async function see() {
    setError(null);
    // Opened at once and led there after, or the browser takes it for a pop-up.
    const tab = window.open("", "_blank");
    try {
      const theirs = link ?? (await api.openCustomerPage(customerId)).link;
      setLink(theirs);
      const address = `${theirs}?shop=1`;
      if (tab) tab.location.href = address;
      else window.location.href = address;
    } catch (cause) {
      tab?.close();
      setError(describeError(cause));
    }
  }

  async function close() {
    if (!window.confirm(tr("Close this link? Whoever has it cannot open the page any more."))) return;
    try {
      await api.closeCustomerPage(customerId);
      setLink(null);
      onChanged();
    } catch (cause) {
      setError(describeError(cause));
    }
  }

  return (
    <div className="card">
      <div className="card-title">{tr("Their own page")}</div>
      <Alert>{error}</Alert>
      <p className="muted" style={{ marginTop: 0 }}>
        {tr("They see what they took, what they paid and what is left.")}
      </p>
      <Before message={page} />
      <div className="row">
        {owes && (
          <button type="button" onClick={() => setIsWriting(true)}>
            {tr("Send a reminder")}
          </button>
        )}
        <button type="button" className="secondary" onClick={() => void see()}>
          {tr("See their page")}
        </button>
        {link && (
          <button type="button" className="link" onClick={() => void close()}>
            {tr("Close this link")}
          </button>
        )}
      </div>
      {isWriting && (
        <WriteToCustomer
          customerId={customerId}
          name={name}
          onClose={(noted) => {
            setIsWriting(false);
            // The first message makes the link, sent or not.
            if (noted || !link) onChanged();
          }}
        />
      )}
    </div>
  );
}

// --------------------------------------------------------------------------- //
// "I have paid"
// --------------------------------------------------------------------------- //

/** Customers who say they paid, until somebody has looked for the money. */
export function Claims({
  claims,
  currency,
  isMine = false,
  mayAnswer,
  onAnswered,
}: {
  claims: PaymentClaim[];
  currency: string;
  /** On the customer's own drawer, where everybody knows who it is. */
  isMine?: boolean;
  mayAnswer: boolean;
  onAnswered: () => void;
}) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function answer(claim: PaymentClaim, came: boolean) {
    setBusy(true);
    setError(null);
    try {
      await api.answerClaim(claim, came);
    } catch (cause) {
      setError(describeError(cause));
    } finally {
      setBusy(false);
      onAnswered();
    }
  }

  if (claims.length === 0 && !error) return null;
  return (
    <div className="card">
      <div className="card-title">
        {isMine ? tr("They say they paid") : tr("Customers who say they paid")}
      </div>
      <Alert>{error}</Alert>
      <ul className="claims">
        {claims.map((claim) => (
          <li key={claim.id}>
            <p>
              {!isMine && (
                <>
                  <Link href={`/contacts?customer=${claim.customer_id}`}>{claim.customer_name}</Link>
                  {" · "}
                </>
              )}
              <strong>{money(claim.amount, currency)}</strong> · {paymentMethodLabel(claim.method)} ·{" "}
              {claim.number} <span className="muted">· {dateTime(claim.at)}</span>
            </p>
            <div className="row">
              {mayAnswer && (
                <>
                  <button type="button" disabled={busy} onClick={() => void answer(claim, true)}>
                    {tr("It came")}
                  </button>
                  <button
                    type="button"
                    className="secondary"
                    disabled={busy}
                    onClick={() => void answer(claim, false)}
                  >
                    {tr("It did not come")}
                  </button>
                </>
              )}
              {claim.receipt_url && (
                <a href={claim.receipt_url} target="_blank" rel="noreferrer">
                  {tr("See the bank's page")} →
                </a>
              )}
            </div>
          </li>
        ))}
      </ul>
      {claims.length > 0 && (
        <p className="muted" style={{ marginBottom: 0 }}>
          {tr("Look in your account first. “It came” takes it off what they owe.")}
        </p>
      )}
    </div>
  );
}

// --------------------------------------------------------------------------- //
// From the paper notebook
// --------------------------------------------------------------------------- //

/** Today where this browser is, as a date box writes it. */
function today(): string {
  const now = new Date();
  const two = (value: number) => String(value).padStart(2, "0");
  return `${now.getFullYear()}-${two(now.getMonth() + 1)}-${two(now.getDate())}`;
}

/** What a customer already owed: no sale, and no goods leave the shelf. */
export function OldDebtForm({
  customerId,
  currency,
  onSaved,
  onCancel,
}: {
  customerId: string;
  currency: string;
  onSaved: (debt: CreditTransaction) => void;
  onCancel: () => void;
}) {
  const [form, setForm] = useState({ amount: "", issued_on: "", due_date: "", what_for: "" });
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  // Sent again after an answer that was lost, it is still one debt.
  const [key] = useState(() => crypto.randomUUID());

  async function save(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      onSaved(
        await api.writeDownDebt(customerId, {
          amount: form.amount.replace(/[,\s]/g, ""),
          issued_on: form.issued_on || undefined,
          due_date: form.due_date || undefined,
          what_for: form.what_for.trim() || undefined,
          idempotency_key: key,
        }),
      );
    } catch (cause) {
      setError(describeError(cause, tr("Could not save")));
      setBusy(false);
    }
  }

  return (
    <form className="card" onSubmit={save}>
      <div className="card-title">{tr("Write an old debt")}</div>
      <p className="muted" style={{ marginTop: 0 }}>
        {tr("What they owed before you had Suqe. No stock is taken off.")}
      </p>
      <Alert>{error}</Alert>
      <div className="grid">
        <Field label={tr("Amount ({currency})", { currency: currencySymbol(currency) })}>
          <input
            value={form.amount}
            onChange={(event) => setForm({ ...form, amount: event.target.value })}
            inputMode="decimal"
            required
            autoFocus
          />
        </Field>
        <Field label={tr("What for")} hint={tr("optional")}>
          <input
            value={form.what_for}
            maxLength={255}
            onChange={(event) => setForm({ ...form, what_for: event.target.value })}
          />
        </Field>
        <Field label={tr("When they took it")} hint={tr("optional")}>
          <input
            type="date"
            value={form.issued_on}
            max={today()}
            onChange={(event) => setForm({ ...form, issued_on: event.target.value })}
          />
          <EthiopianDay value={form.issued_on} />
        </Field>
        <Field label={tr("To be paid by")} hint={tr("optional")}>
          <input
            type="date"
            value={form.due_date}
            onChange={(event) => setForm({ ...form, due_date: event.target.value })}
          />
          <EthiopianDay value={form.due_date} />
        </Field>
      </div>
      <div className="row">
        <button type="submit" disabled={busy}>
          {busy ? tr("Saving…") : tr("Save")}
        </button>
        <button type="button" className="secondary" onClick={onCancel}>
          {tr("Cancel")}
        </button>
      </div>
    </form>
  );
}
