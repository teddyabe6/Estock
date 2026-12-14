"use client";

/**
 * Choosing a plan and paying for it (PRD 17).
 *
 * When a trial or a paid month ends the shop goes read-only, and the banner
 * on every page sends the owner here. They choose one of the plans Suqe
 * offers, pay into one of Suqe's accounts, and send a photo of the slip. The
 * page then says the payment is being checked; once Suqe finds the money the
 * shop can record again, and if it cannot, the reason is shown here with the
 * plans, to send again.
 */

import { useCallback, useEffect, useRef, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { Alert, Empty, Field, FilePick, PageHead } from "@/components/ui";
import { api, type OfferedPlan, type PlanLength, type Subscription, type SubscriptionSlip } from "@/lib/api";
import { money, shortDate } from "@/lib/format";
import { countOf, tr } from "@/lib/i18n";
import { describeError, useSession } from "@/lib/session";

export default function SubscriptionPage() {
  return (
    <AppShell>
      <Subscribe />
    </AppShell>
  );
}

type Limit = { name: string; used: number; allowed: number | null };

/** "1 year", "6 months": how long one payment lasts. */
function lengthName(months: number): string {
  if (months === 1) return tr("1 month");
  if (months === 12) return tr("1 year");
  return tr("{count} months", { count: months });
}

/** "/ month", "/ year": what a price pays for, after it. */
function perLength(months: number): string {
  if (months === 1) return tr("/ month");
  if (months === 12) return tr("/ year");
  return tr("/ {count} months", { count: months });
}

/** Each length a plan can be paid for; by the month at its price from a
 *  server that does not list them yet. */
function lengthsOf(plan: OfferedPlan): PlanLength[] {
  return plan.lengths?.length ? plan.lengths : [{ months: 1, price: plan.price, saving: null }];
}

/** The plan as a slip names it: with its length when longer than a month. */
function planAndLength(name: string, months: number): string {
  return months > 1 ? `${name}, ${lengthName(months)}` : name;
}

function Subscribe() {
  const { refresh } = useSession();
  const [state, setState] = useState<(Subscription & { limits?: Limit[] }) | null>(null);
  const [chosen, setChosen] = useState<string | null>(null);
  // How long to pay for: what the shop paid for last time, to begin with.
  const [months, setMonths] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);
  const payBox = useRef<HTMLDivElement>(null);

  const load = useCallback(async () => {
    try {
      setState(await api.subscription());
      setError(null);
    } catch (cause) {
      setError(describeError(cause, tr("Could not load your plan")));
    }
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  useEffect(() => {
    if (chosen) payBox.current?.scrollIntoView({ behavior: "smooth", block: "start" });
  }, [chosen]);

  if (!state) {
    return (
      <>
        <PageHead title={tr("Your Suqe plan")} />
        <Alert>{error}</Alert>
      </>
    );
  }

  const plans = state.plans ?? [];
  const slip = state.payment ?? null;
  const waiting = slip?.status === "submitted";
  const paidUntil = state.billing?.paid_until ?? null;
  // Every length some plan is offered for; a month always.
  const lengths = [...new Set(plans.flatMap((each) => lengthsOf(each).map((length) => length.months)))].sort(
    (a, b) => a - b,
  );
  const lastPaid = state.billing?.period_months ?? 1;
  const length = months ?? (lengths.includes(lastPaid) ? lastPaid : 1);
  const plan = plans.find((each) => each.id === chosen) ?? null;
  const planLength = plan ? (lengthsOf(plan).find((each) => each.months === length) ?? null) : null;

  return (
    <>
      <PageHead
        title={tr("Your Suqe plan")}
        subtitle={tr("Choose a plan, pay, and send the slip.")}
      />
      <Alert>{error}</Alert>
      {state.message && !waiting && slip?.status !== "rejected" && (
        <Alert kind={state.read_only ? "warn" : "ok"}>{state.message}</Alert>
      )}

      {waiting && slip && <UnderReview slip={slip} />}
      {slip?.status === "rejected" && <TurnedDown slip={slip} />}
      {/* What it has paid for stands, whatever became of a later slip. */}
      {paidUntil && state.tenant_status === "active" && !state.read_only && (
        <Alert kind="ok">{tr("Your plan is paid until {date}.", { date: shortDate(paidUntil) })}</Alert>
      )}

      {!waiting && (
        <>
          <h2 className="section-title">{tr("Choose a plan")}</h2>
          {lengths.length > 1 && (
            <div className="length-pick" role="radiogroup" aria-label={tr("How long to pay for")}>
              {lengths.map((each) => (
                <button
                  key={each}
                  type="button"
                  role="radio"
                  aria-checked={length === each}
                  className={length === each ? "is-on" : undefined}
                  onClick={() => {
                    setMonths(each);
                    setChosen(null);
                  }}
                >
                  {lengthName(each)}
                </button>
              ))}
            </div>
          )}
          {plans.length === 0 ? (
            <Empty title={tr("No plans to choose yet")}>
              <p>{tr("Suqe will add them soon. Ask Suqe support meanwhile.")}</p>
            </Empty>
          ) : (
            <div className="plan-cards">
              {plans.map((each) => (
                <PlanCard
                  key={each.id}
                  plan={each}
                  months={length}
                  limits={state.limits ?? []}
                  chosen={each.id === chosen}
                  canPay={!!state.can_pay}
                  onChoose={() => setChosen(each.id)}
                />
              ))}
            </div>
          )}
          {!state.can_pay && plans.length > 0 && (
            <p className="muted">{tr("Only the shop's owner can pay for the plan.")}</p>
          )}
        </>
      )}

      {!waiting && plan && planLength && state.can_pay && (
        <div ref={payBox}>
          <Pay
            plan={plan}
            length={planLength}
            payTo={state.pay_to ?? { accounts: [], note: null }}
            onSent={async () => {
              setChosen(null);
              await Promise.all([load(), refresh()]);
              window.scrollTo({ top: 0, behavior: "smooth" });
            }}
          />
        </div>
      )}
    </>
  );
}

/** Sent, and waiting for Suqe to find the money. */
function UnderReview({ slip }: { slip: SubscriptionSlip }) {
  return (
    <div className="card review-card" role="status">
      <div className="review-mark" aria-hidden="true">
        ⏳
      </div>
      <div>
        <div className="card-title">{tr("Payment under review")}</div>
        <p style={{ margin: "4px 0" }}>
          {tr("We are checking your slip for {plan}: {amount}.", {
            plan: planAndLength(slip.plan_name ?? "", slip.months ?? 1),
            amount: money(slip.amount, slip.currency),
          })}
        </p>
        <p className="muted" style={{ margin: 0 }}>
          {tr("It usually takes less than a day. We will tell you when it is done.")}
        </p>
        {slip.submitted_at && (
          <p className="muted" style={{ margin: "6px 0 0" }}>
            {tr("Sent {date}", { date: shortDate(slip.submitted_at) })}
            {slip.reference ? ` · ${slip.reference}` : ""}
          </p>
        )}
      </div>
    </div>
  );
}

/** Suqe could not find the money: why, in its words, and what to do. */
function TurnedDown({ slip }: { slip: SubscriptionSlip }) {
  return (
    <div className="alert warn" role="status">
      <strong>{tr("We could not confirm your payment.")}</strong>
      {slip.review_note && <div style={{ marginTop: 4 }}>{slip.review_note}</div>}
      <div style={{ marginTop: 4 }}>{tr("Choose your plan below and send the slip again.")}</div>
    </div>
  );
}

function PlanCard({
  plan,
  months,
  limits,
  chosen,
  canPay,
  onChoose,
}: {
  plan: OfferedPlan;
  months: number;
  limits: Limit[];
  chosen: boolean;
  canPay: boolean;
  onChoose: () => void;
}) {
  const allowed: Array<[string, number | null]> = [
    ["branches", plan.max_branches],
    ["users", plan.max_users],
    ["products", plan.max_products],
  ];
  // What this shop already has beyond the plan: it keeps it, but should know.
  const over = allowed.filter(([name, most]) => {
    const used = limits.find((limit) => limit.name === name)?.used ?? 0;
    return most !== null && used > most;
  });
  // The price for the length chosen above the cards, where it is offered.
  const length = lengthsOf(plan).find((each) => each.months === months) ?? null;

  return (
    <div className={`card plan-card${plan.is_featured ? " is-featured" : ""}${chosen ? " is-chosen" : ""}`}>
      <div className="plan-card-tags">
        {plan.is_featured && <span className="badge ok">{tr("Most chosen")}</span>}
        {plan.is_current && <span className="badge">{tr("Your plan")}</span>}
      </div>
      <div className="plan-card-name">{plan.name}</div>
      {length ? (
        <>
          <div className="plan-card-price">
            {money(length.price, plan.currency)}
            <span className="muted"> {perLength(months)}</span>
          </div>
          {length.saving && (
            <div className="plan-card-saving">
              {tr("You save {amount}", { amount: money(length.saving, plan.currency) })}
            </div>
          )}
        </>
      ) : (
        <>
          <div className="plan-card-price">
            {money(plan.price, plan.currency)}
            <span className="muted"> {tr("/ month")}</span>
          </div>
          <div className="plan-card-saving muted">{tr("Paid by the month only")}</div>
        </>
      )}
      {plan.description && <p className="muted" style={{ margin: "4px 0 8px" }}>{plan.description}</p>}
      <ul className="plan-card-points">
        {plan.features.map((point) => (
          <li key={point}>{point}</li>
        ))}
        {plan.max_branches !== null && (
          <li>{countOf(plan.max_branches, "Up to 1 branch", "Up to {count} branches")}</li>
        )}
        {plan.max_users !== null && (
          <li>{countOf(plan.max_users, "Up to 1 staff account", "Up to {count} staff accounts")}</li>
        )}
        {plan.max_products !== null && (
          <li>{countOf(plan.max_products, "Up to 1 product", "Up to {count} products")}</li>
        )}
      </ul>
      {over.length > 0 && (
        <p className="plan-card-over">
          {tr("You have more than this plan allows. You keep everything, but cannot add more.")}
        </p>
      )}
      {canPay && length && (
        <button type="button" className={chosen ? undefined : "secondary"} onClick={onChoose}>
          {chosen ? tr("Chosen") : tr("Choose this plan")}
        </button>
      )}
    </div>
  );
}

/** Where to send the money, then the slip. */
function Pay({
  plan,
  length,
  payTo,
  onSent,
}: {
  plan: OfferedPlan;
  length: PlanLength;
  payTo: { accounts: { bank: string; account_name: string; account_number: string }[]; note: string | null };
  onSent: () => Promise<void>;
}) {
  const [file, setFile] = useState<File | null>(null);
  const [reference, setReference] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [copied, setCopied] = useState<string | null>(null);

  async function send(event: React.FormEvent) {
    event.preventDefault();
    if (!file) return;
    setBusy(true);
    setError(null);
    try {
      const form = new FormData();
      form.append("plan_id", plan.id);
      form.append("months", String(length.months));
      if (reference.trim()) form.append("reference", reference.trim());
      form.append("file", file);
      await api.sendSubscriptionSlip(form);
      setFile(null);
      setReference("");
      await onSent();
    } catch (cause) {
      setError(describeError(cause, tr("Could not send the slip")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <form className="card pay-card" onSubmit={send}>
      <div className="card-title">
        {tr("Pay {amount} for {plan}", {
          amount: money(length.price, plan.currency),
          plan: planAndLength(plan.name, length.months),
        })}
      </div>

      <div className="pay-step">
        <span className="pay-step-number">1</span>
        <div style={{ minWidth: 0, flex: 1 }}>
          <strong>{tr("Send the money to one of these")}</strong>
          {payTo.accounts.length === 0 ? (
            <p className="muted">{tr("Suqe has not said where to pay yet. Ask Suqe support.")}</p>
          ) : (
            <ul className="pay-accounts">
              {payTo.accounts.map((account) => (
                <li key={`${account.bank}-${account.account_number}`}>
                  <div className="pay-account-bank">{account.bank}</div>
                  {account.account_name && <div className="muted">{account.account_name}</div>}
                  <div className="pay-account-number">
                    <span>{account.account_number}</span>
                    {account.account_number && (
                      <button
                        type="button"
                        className="link"
                        onClick={() => {
                          void navigator.clipboard
                            ?.writeText(account.account_number)
                            .then(() => setCopied(account.account_number))
                            .catch(() => undefined);
                        }}
                      >
                        {copied === account.account_number ? tr("Copied") : tr("Copy")}
                      </button>
                    )}
                  </div>
                </li>
              ))}
            </ul>
          )}
          {payTo.note && <p className="muted" style={{ marginBottom: 0 }}>{payTo.note}</p>}
        </div>
      </div>

      <div className="pay-step">
        <span className="pay-step-number">2</span>
        <div style={{ minWidth: 0, flex: 1 }}>
          <strong>{tr("Send us the slip")}</strong>
          <p className="muted" style={{ marginTop: 2 }}>
            {tr("A photo of the bank slip, or a screenshot from telebirr or the bank app.")}
          </p>
          <Field label={tr("The slip")}>
            <FilePick
              label={file ? tr("Change the slip") : tr("Choose the slip")}
              chosen={file?.name ?? null}
              accept="image/*,application/pdf"
              onPick={setFile}
            />
          </Field>
          <Field label={tr("Transaction number")} hint={tr("optional, from the slip")}>
            <input
              value={reference}
              onChange={(event) => setReference(event.target.value)}
              placeholder="FT24123ABC45"
              maxLength={120}
            />
          </Field>
        </div>
      </div>

      <Alert>{error}</Alert>
      <button type="submit" disabled={busy || !file}>
        {busy ? tr("Sending…") : tr("Send the slip")}
      </button>
    </form>
  );
}
