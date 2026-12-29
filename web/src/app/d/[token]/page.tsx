"use client";

/**
 * A customer's own page of what they owe a shop (docs/debt-page.md): what
 * they took, what they paid, what is left, and where to pay.
 *
 * They come to it from a message the shop sent from its own phone, mostly on
 * a phone that has never opened Suqe. So it asks for nothing, says each thing
 * in a few plain words, and what it lists adds up to what is left.
 *
 * It is asked for by the browser and not on the server, so that a chat
 * drawing a preview of the link is not taken for the customer opening it.
 */

import Link from "next/link";
import { use, useCallback, useEffect, useState, type FormEvent, type ReactNode } from "react";

import { BrandMark } from "@/components/Brand";
import { Alert, Field } from "@/components/ui";
import { ApiError, type ShopAccount } from "@/lib/api";
import { copyText } from "@/lib/copy";
import { debtPageApi, entryTitle, entryWay, type DebtEntry, type DebtPage } from "@/lib/debt-page";
import { plainDay, plainMoney, quantity, unitLabel } from "@/lib/format";
import { hasChosenLanguage, LANGUAGES, tr, useLanguage } from "@/lib/i18n";
import { accountNumber, localPhone, telHref } from "@/lib/phone";
import { saidQuantity } from "@/lib/units";

export default function CustomersPage({ params }: { params: Promise<{ token: string }> }) {
  const { token } = use(params);
  return <TheirPage token={token} />;
}

/**
 * Whether somebody in the shop is looking at what their customer sees, which
 * is not the customer having opened it. It is taken out of the address, which
 * may be passed on to the customer, and kept for this tab.
 */
function isShopLooking(token: string): boolean {
  const key = `suqe.shop-looks.${token}`;
  const here = new URL(window.location.href);
  try {
    if (here.searchParams.get("shop") !== "1") return window.sessionStorage.getItem(key) === "1";
    window.sessionStorage.setItem(key, "1");
  } catch {
    // Storage switched off: asked again, it counts as opened.
  }
  if (here.searchParams.get("shop") !== "1") return false;
  here.searchParams.delete("shop");
  window.history.replaceState(null, "", here);
  return true;
}

function TheirPage({ token }: { token: string }) {
  const { language, setLanguage } = useLanguage();
  const [page, setPage] = useState<DebtPage | null>(null);
  const [problem, setProblem] = useState<ApiError | null>(null);
  const [isAsking, setIsAsking] = useState(true);

  const load = useCallback(async () => {
    setIsAsking(true);
    try {
      const answer = await debtPageApi.page(token, isShopLooking(token));
      if (answer.language && answer.language !== language && !hasChosenLanguage()) {
        // Written to in the other language: everything is drawn, and asked
        // for, again in it.
        setLanguage(answer.language);
        return;
      }
      setPage(answer);
      setProblem(null);
    } catch (cause) {
      setProblem(cause instanceof ApiError ? cause : new ApiError(0, "error", String(cause)));
    }
    setIsAsking(false);
  }, [token, language, setLanguage]);

  useEffect(() => {
    void load();
  }, [load]);

  if (!page) {
    return (
      <main className="debt-page">
        <div className="debt-shop">
          <span className="debt-shop-name" />
          <OtherLanguage />
        </div>
        {isAsking ? (
          <p className="muted">{tr("Loading…")}</p>
        ) : (
          <div className="card">
            <p style={{ marginTop: 0 }}>{problem?.message}</p>
            {/* A closed link stays closed; anything else may pass. */}
            {problem?.status !== 404 && (
              <button type="button" onClick={() => void load()}>
                {tr("Try again")}
              </button>
            )}
          </div>
        )}
      </main>
    );
  }

  return (
    <main className="debt-page">
      <Shop shop={page.shop} />
      <Left page={page} />
      <Paying token={token} page={page} onPage={setPage} />
      <Listed page={page} />
      <Foot page={page} language={language} />
    </main>
  );
}

/** Whose page it is a page of: the shop they know, not us. */
function Shop({ shop }: { shop: DebtPage["shop"] }) {
  return (
    <header className="debt-shop">
      {shop.logo_url ? (
        // eslint-disable-next-line @next/next/no-img-element -- served by the API
        <img src={shop.logo_url} alt="" />
      ) : (
        <span className="debt-initial" aria-hidden="true">
          {shop.name.trim().charAt(0)}
        </span>
      )}
      <div className="debt-shop-name">
        <strong>{shop.name}</strong>
        {shop.address && <span className="muted">{shop.address}</span>}
      </div>
      <OtherLanguage />
    </header>
  );
}

/** The one language it is not in, by its own name: there is no room for both. */
function OtherLanguage() {
  const { language, setLanguage } = useLanguage();
  const other = LANGUAGES.find((one) => one.code !== language) ?? LANGUAGES[0];
  return (
    <button
      type="button"
      className="link debt-lang no-print"
      lang={other.code}
      onClick={() => setLanguage(other.code)}
    >
      {other.name}
    </button>
  );
}

function whenToPay({ due, currency, today }: DebtPage): string | null {
  if (!due) return null;
  const day = plainDay(due.on, today);
  if (due.is_all) {
    if (due.state === "today") return tr("The day to pay is today.");
    return due.state === "past"
      ? tr("The day to pay was {day}.", { day })
      : tr("The day to pay is {day}.", { day });
  }
  const part = plainMoney(due.amount, currency);
  if (due.state === "today") return tr("The day to pay {part} of it is today.", { part });
  return due.state === "past"
    ? tr("The day to pay {part} of it was {day}.", { part, day })
    : tr("The day to pay {part} of it is {day}.", { part, day });
}

function Left({ page }: { page: DebtPage }) {
  const left = Number(page.left);
  const when = whenToPay(page);
  return (
    <section className={left > 0 ? "debt-left" : "debt-left is-clear"}>
      <h1>
        {tr("Your credit|page")}
        <span>{tr("For {name}", { name: page.customer.name })}</span>
      </h1>
      {left === 0 ? (
        <p className="debt-sum">
          {page.entries.length > 0 ? tr("You have paid everything.") : tr("You owe nothing.")}
        </p>
      ) : (
        <>
          <p className="debt-label">{left > 0 ? tr("Left to pay") : tr("The shop owes you")}</p>
          <p className="debt-sum">{plainMoney(page.left, page.currency)}</p>
        </>
      )}
      {when && <p className="debt-when">{when}</p>}
    </section>
  );
}

// --------------------------------------------------------------------------- //
// Paying
// --------------------------------------------------------------------------- //

function Paying({
  token,
  page,
  onPage,
}: {
  token: string;
  page: DebtPage;
  onPage: (page: DebtPage) => void;
}) {
  const [isTelling, setIsTelling] = useState(false);
  const [told, setTold] = useState<string | null>(null);
  const showAccounts = page.accounts.length > 0 && Number(page.left) > 0;
  if (!showAccounts && !page.can_say_paid && page.claims.length === 0 && !told) return null;

  return (
    <section className="card">
      {showAccounts && (
        <>
          <h2 className="card-title">{tr("Send the money here")}</h2>
          <ul className="debt-accounts">
            {page.accounts.map((account) => (
              <Account key={`${account.bank}-${account.account_number}`} account={account} />
            ))}
          </ul>
        </>
      )}

      {page.claims.map((claim) => (
        <Alert key={`${claim.number}-${claim.state}`} kind="warn">
          {claim.state === "waiting"
            ? tr("The shop is looking for your {amount}, number {number}.", {
                amount: plainMoney(claim.amount, page.currency),
                number: claim.number,
              })
            : tr("The shop did not find your {amount}, number {number}. Please call them.", {
                amount: plainMoney(claim.amount, page.currency),
                number: claim.number,
              })}
        </Alert>
      ))}
      {told && <Alert kind="ok">{told}</Alert>}

      {page.can_say_paid &&
        (isTelling ? (
          <TellThem
            token={token}
            onCancel={() => setIsTelling(false)}
            onTold={(state, fresh) => {
              setIsTelling(false);
              setTold(
                state === "taken"
                  ? tr("Thank you. Your money has reached the shop.")
                  : tr("Thank you. The shop will look for it, and you will see it here."),
              );
              onPage(fresh);
            }}
          />
        ) : (
          <div className="debt-paid no-print">
            <span>{tr("Paid by telebirr or the bank?")}</span>
            <button
              type="button"
              className="secondary"
              onClick={() => {
                setTold(null);
                setIsTelling(true);
              }}
            >
              {tr("I have paid")}
            </button>
          </div>
        ))}
    </section>
  );
}

function Account({ account }: { account: ShopAccount }) {
  const [isCopied, setIsCopied] = useState(false);
  return (
    <li>
      <span className="debt-account">
        <strong>{account.bank_name}</strong>
        {account.account_name && <span className="muted">{account.account_name}</span>}
        <span className="debt-account-number">{accountNumber(account)}</span>
      </span>
      <button
        type="button"
        className="secondary no-print"
        aria-label={tr("Copy the number of {bank}", { bank: account.bank_name })}
        onClick={() => {
          // As a bank's app takes it: with no spaces in it.
          void copyText(account.account_number.replace(/\s+/g, "")).then(setIsCopied);
        }}
      >
        {isCopied ? tr("Copied") : tr("Copy")}
      </button>
    </li>
  );
}

/** The number of a payment they made. Its money may be here already. */
function TellThem({
  token,
  onTold,
  onCancel,
}: {
  token: string;
  onTold: (state: "taken" | "waiting", page: DebtPage) => void;
  onCancel: () => void;
}) {
  const [number, setNumber] = useState("");
  const [amount, setAmount] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [isBusy, setIsBusy] = useState(false);

  async function tell(event: FormEvent) {
    event.preventDefault();
    setIsBusy(true);
    setError(null);
    try {
      const answer = await debtPageApi.sayPaid(token, {
        number: number.trim(),
        amount: amount.replace(/[,\s]/g, ""),
      });
      onTold(answer.state, answer.page);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : String(cause));
      setIsBusy(false);
    }
  }

  return (
    <form onSubmit={tell} className="debt-tell no-print">
      <Alert>{error}</Alert>
      <Field
        label={tr("Payment number")}
        help={tr("It is in the message from telebirr or your bank. You can paste the whole message.")}
      >
        <textarea
          rows={2}
          value={number}
          onChange={(event) => setNumber(event.target.value)}
          autoCapitalize="characters"
          autoCorrect="off"
          spellCheck={false}
          maxLength={2000}
          required
          autoFocus
        />
      </Field>
      <Field label={tr("How much did you pay?")}>
        <input
          value={amount}
          onChange={(event) => setAmount(event.target.value)}
          inputMode="decimal"
          required
        />
      </Field>
      <div className="row">
        <button type="submit" disabled={isBusy}>
          {isBusy ? tr("Sending…") : tr("Tell the shop")}
        </button>
        <button type="button" className="secondary" onClick={onCancel}>
          {tr("Cancel")}
        </button>
      </div>
    </form>
  );
}

// --------------------------------------------------------------------------- //
// What they took and what they paid
// --------------------------------------------------------------------------- //

function howMuch(item: DebtEntry["items"][number]): string {
  if (item.pack_name) return saidQuantity(item.quantity, item);
  return [quantity(item.quantity), item.unit ? unitLabel(item.unit) : null].filter(Boolean).join(" ");
}

function Listed({ page }: { page: DebtPage }) {
  const isShort = page.earlier.length > 0;
  if (page.entries.length === 0) return null;
  // What was cut off stands under the oldest line there is.
  const before = page.before && (
    <li className="debt-before">
      <span>{tr("Left before these")}</span>
      <span className="debt-amount">{plainMoney(page.before.left, page.currency)}</span>
    </li>
  );
  return (
    <>
      <section className="card">
        <h2 className="card-title">{tr("What you took and what you paid")}</h2>
        <ul className="debt-rows">
          {page.entries.map((entry, index) => (
            <Row key={index} entry={entry} page={page} />
          ))}
          {!isShort && before}
        </ul>
      </section>
      {isShort && (
        <details className="card fold-card">
          <summary>{tr("Earlier")}</summary>
          <ul className="debt-rows">
            {page.earlier.map((entry, index) => (
              <Row key={index} entry={entry} page={page} />
            ))}
            {before}
          </ul>
        </details>
      )}
    </>
  );
}

function Row({ entry, page }: { entry: DebtEntry; page: DebtPage }) {
  // One thing taken is its own title; with several, each is on its own line.
  const only = entry.items.length === 1 && entry.more_items === 0 ? entry.items[0] : null;
  const way = entryWay(entry);
  return (
    <li className={entry.takes_off ? "is-off" : undefined}>
      <span className="debt-what">
        {only ? (
          <>
            {only.name} <span className="nowrap">· {howMuch(only)}</span>
          </>
        ) : (
          entryTitle(entry)
        )}
      </span>
      <span className="debt-amount">
        {entry.takes_off ? "−" : ""}
        {plainMoney(entry.amount, page.currency)}
      </span>
      <span className="debt-day muted">
        {[plainDay(entry.on, page.today), way].filter(Boolean).join(" · ")}
      </span>
      {!only && entry.items.length > 0 && (
        <ul className="debt-items muted">
          {entry.items.map((item, index) => (
            <li key={index}>
              <span>
                {item.name} <span className="nowrap">· {howMuch(item)}</span>
              </span>
              {item.total !== null && <span>{plainMoney(item.total, page.currency)}</span>}
            </li>
          ))}
          {entry.more_items > 0 && <li>{tr("and {count} more", { count: entry.more_items })}</li>}
        </ul>
      )}
    </li>
  );
}

// --------------------------------------------------------------------------- //
// Under it
// --------------------------------------------------------------------------- //

function Foot({ page, language }: { page: DebtPage; language: string }) {
  const { shop } = page;
  const ways: ReactNode[] = [];
  if (shop.phone) {
    ways.push(
      <a key="call" href={telHref(shop.phone)} className="btn secondary">
        {tr("Call {phone}", { phone: localPhone(shop.phone) })}
      </a>,
    );
  }
  if (shop.telegram_username) {
    ways.push(
      <a
        key="telegram"
        href={`https://t.me/${shop.telegram_username}`}
        target="_blank"
        rel="noreferrer"
        className="btn secondary"
      >
        {tr("Message on Telegram")}
      </a>,
    );
  }
  if (shop.slug) {
    ways.push(
      <Link key="online" href={`/shop/${shop.slug}`} className="btn secondary">
        {tr("See what the shop sells")}
      </Link>,
    );
  }
  return (
    <>
      <section className="card no-print">
        <p className="debt-wrong">{tr("If something here is not right, tell the shop.")}</p>
        {ways.length > 0 && <div className="row">{ways}</div>}
      </section>
      <footer className="debt-foot no-print">
        <p className="muted">{tr("Only somebody who has this link can see this page.")}</p>
        <Link href={`/register?lang=${language}`} className="debt-suqe">
          <BrandMark size={34} />
          <span>
            <strong>{tr("Do you have a shop too?")}</strong>
            <span>{tr("Keep your sales and credit with Suqe. Try it free.")}</span>
          </span>
        </Link>
      </footer>
    </>
  );
}
