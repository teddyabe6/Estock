"use client";

/**
 * Waiting for a customer's transfer, before the goods go over the counter
 * (docs/payment-check.md).
 *
 * Where a phone of the shop reads the bank's messages, money sent by
 * telebirr or into the bank is seen to come in before its sale is saved.
 * Whoever serves can always go on without: a till that cannot sell is worse
 * than a payment that is looked for in the evening.
 *
 * Where no phone can read them (an iPhone lets no app), the owner may still
 * have the till ask for the number on the customer's phone, which is refused
 * when it was used before.
 */

import {
  useCallback,
  useEffect,
  useId,
  useLayoutEffect,
  useRef,
  useState,
  type ReactNode,
} from "react";
import { createPortal } from "react-dom";

import { Alert, Field, Pick, PickList } from "@/components/ui";
import { api, ApiError, type MoneyArrival, type MoneyLook } from "@/lib/api";
import { dateTime, money, paymentMethodLabel } from "@/lib/format";
import { tr } from "@/lib/i18n";
import { bankOf, payerOf, TRANSFERS } from "@/lib/money-in";
import { useSession } from "@/lib/session";

/**
 * What was found out about the money for a payment, to send with it: the
 * money itself, out of the bank's message, or only the number on the
 * customer's phone. The server ties that one when its message comes.
 */
export type MoneySeen = { arrival_id?: string; reference?: string };

/** How long the good news stays before the till goes on: long enough to read who paid. */
const SHOWN_FOR = 2200;

/**
 * The number in what was typed or pasted — it may be the bank's whole
 * message — for when the server, which finds it the same way, cannot be
 * asked.
 */
export function tidyNumber(typed: string): string {
  const text = typed.trim().toUpperCase();
  const transfer = text.match(/FT[0-9]{5}[0-9A-Z]{5}/);
  if (transfer) return transfer[0];
  const word = (text.match(/[0-9A-Z]+/g) ?? []).find(
    (one) => one.length === 10 && /[0-9]/.test(one) && /[A-Z]/.test(one),
  );
  if (word) return word;
  const last = text.split(/[/=]/).filter(Boolean).pop() ?? "";
  return last.replace(/[^0-9A-Z]/g, "").slice(0, 40);
}

/** Whether this can be a bank's number, and not somebody's own note. */
export function isPaymentNumber(typed: string): boolean {
  const number = tidyNumber(typed);
  return number.length >= 8 && /[0-9]/.test(number);
}

type Asked = {
  id: number;
  amount: string;
  method: string;
  number?: string;
  /** No message will come: only the number can be looked up. */
  byNumber: boolean;
  done: (seen: MoneySeen | null) => void;
};

/**
 * `seeMoney` waits until a payment's money is seen, and `moneyWait` is the box
 * it waits in, for the page to hold.
 *
 * It answers at once, with nothing seen, for a payment that nobody checks: in
 * cash, in a shop that does not check, or by a way whose messages none of its
 * phones reads. Null is somebody who went back to change something.
 */
export function useMoneyWait(): {
  seeMoney: (
    payment: { amount: string; method: string },
    number?: string,
  ) => Promise<MoneySeen | null>;
  moneyWait: ReactNode;
} {
  const { session } = useSession();
  const [asked, setAsked] = useState<Asked | null>(null);
  const count = useRef(0);
  const check = session?.payment_check;

  const seeMoney = useCallback(
    (payment: { amount: string; method: string }, number?: string) => {
      const byNumber = check?.ways.length === 0;
      if (!check?.at_till || !(byNumber ? TRANSFERS : check.ways).includes(payment.method)) {
        return Promise.resolve<MoneySeen | null>({});
      }
      return new Promise<MoneySeen | null>((resolve) => {
        setAsked({
          id: ++count.current,
          amount: payment.amount,
          method: payment.method,
          number,
          byNumber,
          done: (seen) => {
            setAsked(null);
            resolve(seen);
          },
        });
      });
    },
    [check],
  );

  return {
    seeMoney,
    moneyWait: asked ? (
      // A box of its own for each payment: a second one starts from nothing.
      <MoneyWait key={asked.id} {...asked} currency={session?.currency ?? "ETB"} />
    ) : null,
  };
}

function MoneyWait({
  amount,
  method,
  number: sent,
  byNumber,
  currency,
  done,
}: Omit<Asked, "id"> & { currency: string }) {
  const [look, setLook] = useState<MoneyLook | null>(null);
  /** The server could not be asked just now. */
  const [isCut, setIsCut] = useState(false);
  const [found, setFound] = useState<MoneyArrival | null>(null);
  /** The number that nobody has used, whose money is not seen yet. */
  const [fresh, setFresh] = useState<string | null>(null);
  const began = useRef(Date.now());
  const box = useRef<HTMLDialogElement>(null);
  /** The number is the first thing to do here, so it is ready to be typed. */
  const asksFirst = useRef(byNumber && !sent);
  const title = useId();

  // Closed before it is taken off the page, so that the page has its place back.
  useLayoutEffect(() => {
    const dialog = box.current;
    if (!dialog) return;
    if (typeof dialog.showModal === "function") dialog.showModal();
    // A browser from before there were dialogs still shows what is in one.
    else dialog.setAttribute("open", "");
    // The box and not one of its buttons: a barcode scanner ends with Enter,
    // and that must neither save the sale nor send it back.
    const toType = asksFirst.current ? dialog.querySelector("input") : null;
    (toType ?? dialog).focus();
    return () => dialog.close?.();
  }, []);

  useEffect(() => {
    if (found || byNumber) return;
    let gone = false;
    let timer: ReturnType<typeof setTimeout> | undefined;
    async function ask() {
      try {
        const answer = await api.findMoney(amount, method);
        if (gone) return;
        // No phone reads that bank's messages any more: nothing to wait for.
        if (!answer.is_watched) {
          done({});
          return;
        }
        setLook(answer);
        setIsCut(false);
        const theirs = answer.arrivals.find(
          (one) => one.id === answer.taken || (fresh !== null && one.reference === fresh),
        );
        if (theirs) {
          setFound(theirs);
          return;
        }
      } catch {
        if (gone) return;
        setIsCut(true);
      }
      // Quick while the customer has the phone in their hand, slower after.
      timer = setTimeout(ask, Date.now() - began.current < 120_000 ? 2000 : 6000);
    }
    void ask();
    return () => {
      gone = true;
      clearTimeout(timer);
    };
  }, [amount, method, byNumber, found, fresh, done]);

  useEffect(() => {
    if (!found) return;
    const timer = setTimeout(() => done({ arrival_id: found.id }), SHOWN_FOR);
    return () => clearTimeout(timer);
  }, [found, done]);

  return createPortal(
    <dialog
      ref={box}
      className="money-wait"
      tabIndex={-1}
      aria-labelledby={title}
      onCancel={(event) => {
        event.preventDefault();
        done(null);
      }}
      // It is drawn over the page, but in React it stands inside whatever
      // asked for it: nothing pressed here is meant for that.
      onClick={(event) => event.stopPropagation()}
    >
      <div className="money-wait-head">
        <div id={title}>
          <div className="money-wait-way">{paymentMethodLabel(method)}</div>
          <div className="money-wait-sum">{money(amount, currency)}</div>
        </div>
        {!found && (
          <button type="button" className="secondary" onClick={() => done(null)}>
            {tr("Back")}
          </button>
        )}
      </div>
      {found ? (
        <div className="money-wait-in">
          <svg viewBox="0 0 48 48" width="72" height="72" aria-hidden>
            <circle cx="24" cy="24" r="22" fill="currentColor" />
            <path
              d="M14 25l7 7 14-15"
              fill="none"
              stroke="var(--surface)"
              strokeWidth="4.5"
              strokeLinecap="round"
              strokeLinejoin="round"
            />
          </svg>
          <strong role="status">{tr("The money is in")}</strong>
          <span>
            {payerOf(found)} · {bankOf(found)}
          </span>
          {Number(found.amount) > Number(amount) + 0.004 && (
            <span className="muted">
              {tr("{amount} came in: more than asked.", { amount: money(found.amount, currency) })}
            </span>
          )}
          <button type="button" autoFocus onClick={() => done({ arrival_id: found.id })}>
            {tr("Continue")}
          </button>
        </div>
      ) : (
        <>
          {byNumber ? (
            !sent && (
              <p className="muted">
                {tr("Ask the customer to pay now, then type the payment number.")}
              </p>
            )
          ) : (
            <Waiting look={look} isCut={isCut} hasNumber={Boolean(sent)} />
          )}
          {look && look.arrivals.length > 0 && (
            <>
              <div className="card-title">{tr("Is it one of these?")}</div>
              <PickList>
                {look.arrivals.map((one) => (
                  <Pick
                    key={one.id}
                    onPick={() => setFound(one)}
                    name={payerOf(one)}
                    meta={[
                      bankOf(one),
                      one.minutes_ago < 1
                        ? tr("just now")
                        : tr("{minutes} min ago", { minutes: one.minutes_ago }),
                      one.reference,
                    ]
                      .filter(Boolean)
                      .join(" · ")}
                    action={tr("This one")}
                  />
                ))}
              </PickList>
            </>
          )}
          <NumberCheck
            amount={amount}
            method={method}
            sent={sent}
            byNumber={byNumber}
            onFound={(money) => setFound((was) => was ?? money)}
            onFresh={setFresh}
            onSave={(number) => done({ reference: number })}
          />
          <button type="button" className="link money-wait-skip" onClick={() => done({})}>
            {tr("Save without checking")}
          </button>
        </>
      )}
    </dialog>,
    document.body,
  );
}

/** What is being waited for, or why it cannot be. */
function Waiting({
  look,
  isCut,
  hasNumber,
}: {
  look: MoneyLook | null;
  isCut: boolean;
  hasNumber: boolean;
}) {
  if (isCut) {
    return (
      <Alert kind="warn">
        <strong>{tr("It cannot be checked just now")}</strong>
        <br />
        {tr("There is no connection. Look at the message on the customer's phone.")}
      </Alert>
    );
  }
  return (
    <>
      <div className="money-wait-now" role="status">
        <span className="spinner" aria-hidden />
        <strong>{tr("Waiting for the money")}</strong>
      </div>
      {!hasNumber && (
        <p className="muted">
          {tr("Ask the customer to pay now. It shows here when the bank's message comes.")}
        </p>
      )}
      {look?.is_quiet && (
        <Alert kind="warn">
          <strong>{tr("The owner's phone is not heard from")}</strong>
          <br />
          {look.last_seen_at
            ? tr("Last heard from: {when}. Type the number from the customer's phone.", {
                when: dateTime(look.last_seen_at),
              })
            : tr("Type the number from the customer's phone.")}
        </Alert>
      )}
    </>
  );
}

/**
 * The number on the customer's phone, for when the owner's phone is off or the
 * customer paid earlier. A number that was used before, and money that is less
 * than the price, are what the whole check is there to catch.
 */
function NumberCheck({
  amount,
  method,
  sent,
  byNumber,
  onFound,
  onFresh,
  onSave,
}: {
  amount: string;
  method: string;
  sent?: string;
  byNumber: boolean;
  onFound: (money: MoneyArrival) => void;
  onFresh: (number: string | null) => void;
  onSave: (number: string) => void;
}) {
  const [isTyping, setIsTyping] = useState(Boolean(sent) || byNumber);
  const [typed, setTyped] = useState(sent ?? "");
  const [isChecking, setIsChecking] = useState(false);
  const [refused, setRefused] = useState<{ why: string; isWarning: boolean } | null>(null);
  const [answer, setAnswer] = useState<{
    number: string;
    page: string | null;
    isChecked: boolean;
  } | null>(null);

  // Another number is another question.
  function type(text: string) {
    setTyped(text);
    setRefused(null);
    setAnswer(null);
    onFresh(null);
  }

  const check = useCallback(
    async (number: string) => {
      if (!number.trim()) return;
      setIsChecking(true);
      setRefused(null);
      setAnswer(null);
      try {
        const said = await api.checkPaymentNumber({ number: number.trim(), amount, method });
        if (said.arrival) {
          onFound(said.arrival);
          return;
        }
        setAnswer({ number: said.reference, page: said.receipt_url, isChecked: true });
        onFresh(said.reference);
      } catch (problem) {
        // Asked too often is no answer about the number.
        if (problem instanceof ApiError && problem.isRefusal && problem.status !== 429) {
          setRefused({
            why: problem.message,
            isWarning: problem.code === "money_used" || problem.code === "money_short",
          });
        } else {
          // Not a word about the number: it goes with the payment all the
          // same, and is looked at when it gets there.
          setAnswer({ number: tidyNumber(number), page: null, isChecked: false });
        }
      } finally {
        setIsChecking(false);
      }
    },
    [amount, method, onFound, onFresh],
  );

  // Given one to begin with, it is looked up without being asked.
  const first = useRef(sent);
  useEffect(() => {
    if (!first.current) return;
    const number = first.current;
    first.current = undefined;
    void check(number);
  }, [check]);

  if (!isTyping) {
    return (
      <button type="button" className="secondary" onClick={() => setIsTyping(true)}>
        {tr("Type the number")}
      </button>
    );
  }
  return (
    <form
      className="money-wait-number"
      onSubmit={(event) => {
        event.preventDefault();
        event.stopPropagation();
        if (!isChecking) void check(typed);
      }}
    >
      <Field
        label={tr("Payment number")}
        help={tr("In the message on the customer's phone, like DAB1C2D3E4.")}
      >
        <input
          value={typed}
          onChange={(event) => type(event.target.value)}
          onPaste={(event) => {
            // The bank's whole message may be pasted, lines and all; a box of
            // one line would run the end of one into the start of the next.
            const text = event.clipboardData.getData("text");
            if (!/[\r\n]/.test(text)) return;
            event.preventDefault();
            type(text.replace(/\s+/g, " ").trim().slice(0, 1000));
          }}
          maxLength={1000}
          autoFocus={!sent}
          autoCapitalize="characters"
          autoComplete="off"
          autoCorrect="off"
          spellCheck={false}
        />
      </Field>
      {refused && (
        <Alert>
          {refused.isWarning ? <strong>{refused.why}</strong> : refused.why}
          {refused.isWarning && (
            <>
              <br />
              {tr("Do not hand over the goods for this number.")}
            </>
          )}
        </Alert>
      )}
      {answer ? (
        <>
          <Alert kind="warn">
            <strong>
              {!answer.isChecked
                ? tr("The number could not be checked")
                : byNumber
                  ? tr("This number was not used before")
                  : tr("Not used before, but its money is not seen yet")}
            </strong>
            <br />
            {byNumber
              ? !answer.isChecked
                ? tr("It is kept with the payment.")
                : answer.page
                  ? tr("See the amount on the bank's own page.")
                  : tr("Look at the amount and the time on the customer's phone.")
              : !answer.isChecked
                ? tr("It is kept with the payment and checked later.")
                : answer.page
                  ? tr("Wait a little, or look at the bank's own page.")
                  : tr("Wait a little for the bank's message.")}
          </Alert>
          <div className="row">
            <button type="button" onClick={() => onSave(answer.number)}>
              {tr("Save with this number")}
            </button>
            {answer.page && (
              <a href={answer.page} target="_blank" rel="noreferrer">
                {tr("See the bank's page")}
              </a>
            )}
          </div>
        </>
      ) : (
        <button type="submit" disabled={isChecking || !typed.trim()}>
          {isChecking ? tr("Checking…") : tr("Check the number")}
        </button>
      )}
    </form>
  );
}
