"use client";

/**
 * What was paid on a debt: how much, by which way, and, where a phone of the
 * shop reads the bank's messages, whether the money really came in.
 */

import { useRef, useState } from "react";

import { isPaymentNumber, useMoneyWait, type MoneySeen } from "@/components/MoneyWait";
import { Alert, Field } from "@/components/ui";
import { ApiError } from "@/lib/api";
import { currencySymbol } from "@/lib/format";
import { english, tr } from "@/lib/i18n";
import { describeError } from "@/lib/session";

const PAYMENT_METHODS = [
  ["cash", english("Cash")],
  ["telebirr", english("Telebirr")],
  ["cbe_birr", english("CBE Birr")],
  ["bank_transfer", english("Bank transfer")],
  ["cheque", english("Cheque")],
  ["mobile_money", english("Mobile money")],
  ["other", english("Other")],
] as const;

export type PaymentBody = {
  amount: string;
  method: string;
  reference?: string;
  note?: string;
  idempotency_key: string;
  arrival_id?: string;
  is_another?: boolean;
};

export function PaymentForm<Answer>({
  title,
  explained,
  balance,
  currency,
  comesIn,
  send,
  onPaid,
  onCancel,
}: {
  title: string;
  /** What is owed, and what may be paid of it. */
  explained: string;
  balance: string;
  currency: string;
  /** A customer pays the shop, and not the shop its supplier. */
  comesIn: boolean;
  send: (body: PaymentBody) => Promise<Answer>;
  onPaid: (answer: Answer) => void;
  onCancel: () => void;
}) {
  const [amount, setAmount] = useState(balance);
  const [method, setMethod] = useState("cash");
  const [reference, setReference] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // One key for one payment, however many times it is sent. A request can
  // reach the server and its answer be lost; sent again with the same key
  // the payment is recorded once. Change what is typed and it is another
  // payment, with a key of its own. The money seen for it goes with it: it
  // may be tied to this payment already, and would be waited for in vain.
  const attempt = useRef<{ typed: string; key: string; seen?: MoneySeen } | null>(null);
  const { seeMoney, moneyWait } = useMoneyWait();

  async function submit() {
    const body = {
      amount: amount.replace(/[,\s]/g, ""),
      method,
      reference: reference || undefined,
      note: note || undefined,
    };
    const typed = JSON.stringify(body);
    if (attempt.current?.typed !== typed) {
      attempt.current = { typed, key: crypto.randomUUID() };
    }
    const mine = attempt.current;
    if (!mine.seen && comesIn && Number(body.amount) > 0) {
      const seen = await seeMoney(
        { amount: Number(body.amount).toFixed(2), method },
        isPaymentNumber(reference) ? reference : undefined,
      );
      if (!seen) return;
      mine.seen = seen;
    }
    const whole = { ...body, ...mine.seen, idempotency_key: mine.key };
    try {
      onPaid(await send(whole));
    } catch (cause) {
      if (cause instanceof ApiError && cause.code === "already_down") {
        // The same money may have written itself down out of the bank's
        // message. Only whoever stands here knows if this is another.
        if (window.confirm(cause.message)) onPaid(await send({ ...whole, is_another: true }));
        else onCancel();
        return;
      }
      // Refused, it was not saved, and the money is there to be seen again.
      if (cause instanceof ApiError && cause.isRefusal) mine.seen = undefined;
      throw cause;
    }
  }

  return (
    <form
      className="card"
      onSubmit={(event) => {
        event.preventDefault();
        setBusy(true);
        setError(null);
        void submit()
          .catch((cause) => setError(describeError(cause, tr("Could not record the payment"))))
          .finally(() => setBusy(false));
      }}
    >
      <div className="card-title">{title}</div>
      <p className="muted" style={{ marginTop: 0 }}>
        {explained}
      </p>
      <Alert>{error}</Alert>
      <div className="grid">
        <Field label={tr("Amount ({currency})", { currency: currencySymbol(currency) })}>
          <input
            value={amount}
            onChange={(event) => setAmount(event.target.value)}
            inputMode="decimal"
            required
          />
        </Field>
        <Field label={tr("Method")}>
          <select value={method} onChange={(event) => setMethod(event.target.value)}>
            {PAYMENT_METHODS.map(([value, label]) => (
              <option key={value} value={value}>
                {tr(label)}
              </option>
            ))}
          </select>
        </Field>
        <Field label={tr("Reference")} hint={tr("optional")}>
          <input value={reference} onChange={(event) => setReference(event.target.value)} />
        </Field>
        <Field label={tr("Note")} hint={tr("optional")}>
          <input value={note} onChange={(event) => setNote(event.target.value)} />
        </Field>
      </div>
      <div className="row">
        <button type="submit" disabled={busy}>
          {busy ? tr("Saving…") : tr("Record payment")}
        </button>
        <button type="button" className="secondary" onClick={onCancel}>
          {tr("Cancel")}
        </button>
      </div>
      {moneyWait}
    </form>
  );
}
