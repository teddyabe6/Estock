"use client";

/**
 * What the shop sells too cheaply since it last bought it, each with a better
 * price in one click (docs/price-warning.md): a line on the first page that
 * leads there, and the cards themselves, on their own page and right after a
 * purchase.
 */

import Link from "next/link";
import {
  useCallback,
  useEffect,
  useRef,
  useState,
  type FormEvent,
  type ReactNode,
  type RefObject,
} from "react";

import { GuideLink } from "@/components/LegalPage";
import { NavIcon, type NavIconName } from "@/components/NavIcons";
import { Alert, Box, Field, WayCard } from "@/components/ui";
import {
  ApiError,
  api,
  type Dashboard,
  type PriceRaise,
  type Priced,
  type PricesChanged,
  type TooCheap,
} from "@/lib/api";
import { currencySymbol, price, quantity, shortDate, unitLabel } from "@/lib/format";
import { countOf, tr } from "@/lib/i18n";
import { keyOf, marginOf, newPrice, sayToLookAt, titleOf, unitOf, whyOf } from "@/lib/prices";
import { describeError, useSession } from "@/lib/session";

/** On the first page, while something sells too cheaply; only for whoever sets prices. */
export function PricesWaiting({ data }: { data: Dashboard }) {
  const { loss, less } = data.prices ?? { loss: 0, less: 0 };
  if (loss + less === 0) return null;
  const { title, line } = sayToLookAt({ loss, less });
  return (
    <WayCard
      href="/products/prices"
      icon="price"
      title={title}
      lines={[line]}
      tone={loss > 0 ? "danger" : "warn"}
    />
  );
}

// --------------------------------------------------------------------------
// What is decided on the page
// --------------------------------------------------------------------------

/** What came of one of the goods that sold too cheaply. */
type Outcome =
  /** It sells for `price` now; `raiseId` puts this one back, where it was raised alone. */
  | { came: "changed"; price: string; raiseId: string | null }
  /** It stays as it is; `before` is what the server wants back to undo that. */
  | { came: "left"; before: string | null }
  /** Its cost was a slip, and at the right one its price is fine. */
  | { came: "corrected"; cost: string }
  /** Somebody else was quicker: it sells for `price` now, or is gone. */
  | { came: "taken"; price: string | null };

type Shown = {
  items: TooCheap[] | null;
  raises: PriceRaise[];
  mayChange: boolean;
  /** What came of each, by its price's key. */
  came: Record<string, Outcome>;
  /** Several changed in one go here: they are put back in one go too. */
  together: { id: string; count: number; keys: string[] } | null;
};

/** A word about the last thing done, and where on the page it belongs. */
type Said = { at: string; kind: "error" | "ok" | "warn"; words: string };

export const TOP = "top";
export const LATELY = "lately";

/**
 * `fresh`, in the order the page has now: nothing moves under a finger. What
 * was decided here stays, though the server has no more to say about it; and
 * so do all other goods, where it speaks `onlyOf` one.
 */
function merged(
  now: TooCheap[],
  fresh: TooCheap[],
  came: Shown["came"],
  { addsNew = true, onlyOf }: { addsNew?: boolean; onlyOf?: string } = {},
): TooCheap[] {
  const byKey = new Map(fresh.map((item) => [keyOf(item), item]));
  const kept = now.flatMap((item) => {
    const key = keyOf(item);
    const again = byKey.get(key);
    byKey.delete(key);
    if (again) return [again];
    return key in came || (onlyOf && item.variant_id !== onlyOf) ? [item] : [];
  });
  return addsNew ? [...kept, ...byKey.values()] : kept;
}

/**
 * What sells too cheaply, and everything that can be done about it. Given
 * `bought`, what of a purchase does, as the server said it on saving that.
 */
export function usePrices(bought?: TooCheap[]) {
  const isPurchase = bought !== undefined;
  const [shown, setShown] = useState<Shown>({
    items: bought ?? null,
    raises: [],
    mayChange: isPurchase,
    came: {},
    together: null,
  });
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [said, setSaid] = useState<Said | null>(null);
  const isAsking = useRef(false);
  // Only the last question's answer counts.
  const asked = useRef(0);
  // The key each wish was sent with, until there is an answer to it: sent
  // again after the connection broke, it is done once.
  const keys = useRef(new Map<string, string>());

  const load = useCallback(
    async (keepsAnswers = false) => {
      const mine = ++asked.current;
      try {
        const found = await api.prices();
        if (mine !== asked.current) return;
        setShown((was) => {
          const came = keepsAnswers ? was.came : {};
          return {
            // After a purchase, only what was bought.
            items: merged(was.items ?? [], found.items, came, { addsNew: !isPurchase }),
            raises: found.raises,
            mayChange: found.may_change,
            came,
            together: keepsAnswers ? was.together : null,
          };
        });
        setError(null);
      } catch (problem) {
        if (mine === asked.current) setError(describeError(problem));
      }
    },
    [isPurchase],
  );

  useEffect(() => {
    if (!isPurchase) void load();
  }, [isPurchase, load]);

  /** Ask for a change, with the buttons off while it lasts; null, and a word about it, when it was not done. */
  async function ask<T>(
    at: string,
    wish: string,
    change: (key: string) => Promise<T>,
  ): Promise<T | null> {
    if (isAsking.current) return null;
    isAsking.current = true;
    setBusy(true);
    setSaid(null);
    const key = keys.current.get(wish) ?? crypto.randomUUID();
    keys.current.set(wish, key);
    try {
      const answer = await change(key);
      keys.current.delete(wish);
      return answer;
    } catch (problem) {
      if (!(problem instanceof ApiError && problem.status === 0)) keys.current.delete(wish);
      setSaid({ at, kind: "error", words: describeError(problem) });
      return null;
    } finally {
      isAsking.current = false;
      setBusy(false);
    }
  }

  function decide(key: string, outcome: Outcome | null) {
    setShown((was) => {
      const came = { ...was.came };
      if (outcome) came[key] = outcome;
      else delete came[key];
      return { ...was, came };
    });
  }

  /** Give each of these its new price, all in one go. */
  async function raise(at: string, wanted: Array<{ item: TooCheap; to: string | number }>) {
    const lines = wanted.map(({ item, to }) => newPrice(item, to));
    const changed = await ask(at, `raise ${JSON.stringify(lines)}`, (key) =>
      api.raisePrices({ lines, idempotency_key: key }),
    );
    if (!changed) return;
    const now = new Map(changed.prices.map((one) => [keyOf(one), one.price]));
    const taken = new Map(changed.skipped.map((one) => [keyOf(one), one.price]));
    setShown((was) => {
      const came = { ...was.came };
      for (const { item } of wanted) {
        const key = keyOf(item);
        const is = now.get(key);
        if (is !== undefined) {
          came[key] = { came: "changed", price: is, raiseId: now.size === 1 ? changed.id : null };
        } else if (taken.has(key)) {
          came[key] = { came: "taken", price: taken.get(key) ?? null };
        }
      }
      const together =
        now.size > 1 && changed.id
          ? { id: changed.id, count: now.size, keys: [...now.keys()] }
          : was.together;
      return { ...was, came, together };
    });
  }

  async function leave(item: TooCheap) {
    const key = keyOf(item);
    const answer = await ask(key, `leave ${key}`, () =>
      api.leavePrice({
        variant_id: item.variant_id,
        pack_id: item.pack_id,
        // The cost they were looking at: one from a purchase that was saved
        // meanwhile is still news.
        cost: item.cost,
      }),
    );
    if (answer) decide(key, { came: "left", before: answer.before });
  }

  async function undo(item: TooCheap) {
    const key = keyOf(item);
    const outcome = shown.came[key];
    if (outcome?.came === "changed" && outcome.raiseId) {
      await putBack(key, outcome.raiseId, [key]);
    } else if (outcome?.came === "left") {
      const answer = await ask(key, `look again ${key}`, () =>
        api.leavePrice({
          variant_id: item.variant_id,
          pack_id: item.pack_id,
          cost: outcome.before,
        }),
      );
      if (answer) decide(key, null);
    }
  }

  /** Put a raise back: every price nobody has changed again since. */
  async function putBack(at: string, raiseId: string, ofKeys: string[]) {
    const changed = await ask(at, `put back ${raiseId}`, () => api.putPricesBack(raiseId));
    if (!changed) return null;
    const taken = new Map(changed.skipped.map((one) => [keyOf(one), one.price]));
    setShown((was) => {
      const came = { ...was.came };
      for (const key of ofKeys) {
        if (taken.has(key)) came[key] = { came: "taken", price: taken.get(key) ?? null };
        else delete came[key];
      }
      return {
        ...was,
        came,
        together: was.together?.id === raiseId ? null : was.together,
        raises: was.raises.filter((one) => one.id !== raiseId),
      };
    });
    return changed;
  }

  /** Several at once, and maybe days ago: how it went is said, and the list asked for again. */
  async function putManyBack(at: string, raiseId: string, ofKeys: string[] = []) {
    const changed = await putBack(at, raiseId, ofKeys);
    if (!changed) return;
    const [back, stayed] = [changed.prices.length, changed.skipped.length];
    setSaid({
      at,
      kind: back > 0 ? "ok" : "warn",
      words: [
        back > 0 && countOf(back, "1 price is as it was.", "{count} prices are as they were."),
        stayed > 0 && tr("{count} stayed: changed again since then.", { count: stayed }),
      ]
        .filter(Boolean)
        .join(" "),
    });
    // What was too cheap before it is so again.
    await load(true);
  }

  /**
   * The cost was a slip of the finger: the price may be right after all. The
   * answer says what of these goods, their packs too, still sells too cheaply.
   */
  async function correct(item: TooCheap, cost: number) {
    const key = keyOf(item);
    const answer = await ask(key, `cost ${key} ${cost}`, () =>
      api.correctCost({
        variant_id: item.variant_id,
        pack_id: item.pack_id,
        cost: cost.toFixed(2),
      }),
    );
    if (!answer) return;
    setShown((was) => {
      const came: Shown["came"] = {
        ...was.came,
        [key]: { came: "corrected", cost: answer.cost },
      };
      // Dearer than its price, even so: asked about once more.
      for (const one of answer.too_low) delete came[keyOf(one)];
      const items = (was.items ?? []).map((one) =>
        keyOf(one) === key ? { ...one, cost: answer.cost } : one,
      );
      return {
        ...was,
        came,
        items: merged(items, answer.too_low, came, { onlyOf: item.variant_id }),
      };
    });
  }

  /** What came of raising a kind of goods, on a page of its own. */
  function raised(changed: PricesChanged) {
    const { id, prices, skipped } = changed;
    if (id) {
      const raisedKeys = prices.map(keyOf);
      setShown((was) => {
        const came = { ...was.came };
        for (const key of raisedKeys) delete came[key];
        return { ...was, came, together: { id, count: raisedKeys.length, keys: raisedKeys } };
      });
    }
    setSaid(
      skipped.length > 0
        ? {
            at: TOP,
            kind: "warn",
            words: tr("{count} left alone: somebody else changed the price meanwhile.", {
              count: skipped.length,
            }),
          }
        : null,
    );
    void load(true);
  }

  return { shown, error, busy, said, load, raise, leave, undo, putManyBack, correct, raised };
}

export type Prices = ReturnType<typeof usePrices>;

// --------------------------------------------------------------------------
// The cards
// --------------------------------------------------------------------------

/**
 * What was pressed is gone from the page once `now` is something else:
 * whoever uses the keyboard goes on from here, and not from the top of the
 * page again. Something that `isNew` takes the place of what was pressed.
 */
function useKeepsPlace(here: RefObject<HTMLElement | null>, now: unknown, isNew = false) {
  const was = useRef(isNew ? undefined : now);
  useEffect(() => {
    if (was.current === now) return;
    was.current = now;
    if (document.activeElement === document.body) here.current?.focus({ preventScroll: true });
  }, [here, now]);
}

/** Which box is open over the cards. */
type Asks = { about: "price" | "cost"; item: TooCheap } | { about: "all" } | null;

/** Each of them on a card, and all of them in one go. */
export function PriceCards({
  prices,
  isPurchase = false,
}: {
  prices: Prices;
  isPurchase?: boolean;
}) {
  const { session } = useSession();
  const currency = session?.currency ?? "ETB";
  const { shown, busy, said } = prices;
  const [asks, setAsks] = useState<Asks>(null);
  const items = shown.items ?? [];
  const open = items.filter((item) => !(keyOf(item) in shown.came));
  // A cost that may be wrong is looked at before the price follows it.
  const sure = open.filter((item) => item.proposed !== null && !item.is_doubtful);
  const close = () => setAsks(null);

  return (
    <>
      {said?.at === TOP && <Alert kind={said.kind}>{said.words}</Alert>}
      {shown.together && (
        <Together
          key={shown.together.id}
          count={shown.together.count}
          busy={busy}
          onBack={() =>
            void prices.putManyBack(TOP, shown.together!.id, shown.together!.keys)
          }
        />
      )}
      {open.length > 0 && (
        <p className="muted price-lead">
          {isPurchase
            ? countOf(
                open.length,
                "This price is too low for what you just paid.",
                "These prices are too low for what you just paid.",
              )
            : countOf(
                open.length,
                "This price is too low for what you last paid.",
                "These prices are too low for what you last paid.",
              )}
        </p>
      )}
      {shown.mayChange && sure.length > 1 && (
        <button
          type="button"
          className="secondary price-all"
          disabled={busy}
          onClick={() => setAsks({ about: "all" })}
        >
          {tr("Change them all")}
        </button>
      )}
      {items.length > 0 && (
        <ul className="price-cards">
          {items.map((item) => {
            const key = keyOf(item);
            return (
              <PriceCard
                key={key}
                item={item}
                currency={currency}
                outcome={shown.came[key] ?? null}
                refused={said?.at === key ? said : null}
                heading={isPurchase ? "h3" : "h2"}
                mayChange={shown.mayChange}
                busy={busy}
                onChange={() => void prices.raise(key, [{ item, to: item.proposed! }])}
                onAnother={() => setAsks({ about: "price", item })}
                onLeave={() => void prices.leave(item)}
                onCorrect={() => setAsks({ about: "cost", item })}
                onUndo={() => void prices.undo(item)}
              />
            );
          })}
        </ul>
      )}
      {asks?.about === "all" && (
        <ChangeAll
          items={sure}
          onClose={close}
          onSure={() => {
            close();
            void prices.raise(TOP, sure.map((item) => ({ item, to: item.proposed! })));
          }}
        />
      )}
      {asks?.about === "price" && (
        <OwnPrice
          of={asks.item}
          was={asks.item.price}
          cost={asks.item.cost}
          start={asks.item.is_doubtful ? null : asks.item.proposed}
          currency={currency}
          onClose={close}
          onSave={(to) => {
            close();
            void prices.raise(keyOf(asks.item), [{ item: asks.item, to }]);
          }}
        />
      )}
      {asks?.about === "cost" && (
        <RealCost
          item={asks.item}
          currency={currency}
          onClose={close}
          onSave={(cost) => {
            close();
            void prices.correct(asks.item, cost);
          }}
        />
      )}
    </>
  );
}

/** Several were changed in one go: said once, with one way back. */
function Together({
  count,
  busy,
  onBack,
}: {
  count: number;
  busy: boolean;
  onBack: () => void;
}) {
  const here = useRef<HTMLDivElement>(null);
  useKeepsPlace(here, true, true);
  return (
    <div ref={here} tabIndex={-1} className="alert ok price-together" role="status">
      <NavIcon name="check" />
      <strong>{countOf(count, "1 price changed", "{count} prices changed")}</strong>
      <button type="button" className="link" disabled={busy} onClick={onBack}>
        {tr("Put the old prices back")}
      </button>
    </div>
  );
}

/**
 * One of the goods that sell too cheaply: what it sells for, what it cost the
 * last time, and a better price in one click.
 *
 * What was decided stays on the card, with a way back, until the page is
 * left: a price changed by a slip of the hand is put back where it was.
 */
function PriceCard({
  item,
  currency,
  outcome,
  refused,
  heading: Heading,
  mayChange,
  busy,
  onChange,
  onAnother,
  onLeave,
  onCorrect,
  onUndo,
}: {
  item: TooCheap;
  currency: string;
  outcome: Outcome | null;
  refused: Said | null;
  /** On a page of its own, or below a heading of its own. */
  heading: "h2" | "h3";
  /** Without it there is only something to read. */
  mayChange: boolean;
  busy: boolean;
  onChange: () => void;
  onAnother: () => void;
  onLeave: () => void;
  onCorrect: () => void;
  onUndo: () => void;
}) {
  const here = useRef<HTMLLIElement>(null);
  useKeepsPlace(here, outcome ?? refused);
  return (
    <li ref={here} tabIndex={-1} className="card price-card" data-reason={item.reason}>
      <Heading>{titleOf(item)}</Heading>
      {item.pack_name && (
        <p className="muted price-small">
          {quantity(item.units)} {unitLabel(item.unit_of_measure)}
        </p>
      )}
      {refused && <Alert kind={refused.kind}>{refused.words}</Alert>}
      {outcome ? (
        <Answer
          item={item}
          currency={currency}
          outcome={outcome}
          mayChange={mayChange}
          busy={busy}
          onUndo={onUndo}
          onCorrect={onCorrect}
        />
      ) : (
        <>
          <dl className="price-figures">
            <div>
              <dt>{tr("You sell it for")}</dt>
              <dd>{price(item.price, currency)}</dd>
            </div>
            <div>
              <dt>{tr("It cost you")}</dt>
              <dd className="price-cost">{price(item.cost, currency)}</dd>
            </div>
          </dl>
          <Bought item={item} />
          <p className="price-why">{whyOf(item, currency)}</p>
          {item.is_doubtful && (
            <Alert kind="warn">
              {tr("The cost is at least twice what it was. Is it right?")}{" "}
              {mayChange && (
                <button type="button" className="link" disabled={busy} onClick={onCorrect}>
                  {tr("Correct the cost")}
                </button>
              )}
            </Alert>
          )}
          {mayChange && (
            <div className="price-buttons">
              {item.proposed !== null && (
                <button
                  type="button"
                  className={item.is_doubtful ? "secondary" : undefined}
                  disabled={busy}
                  onClick={onChange}
                >
                  {tr("Change to {price}", { price: price(item.proposed) })}
                </button>
              )}
              <button type="button" className="secondary" disabled={busy} onClick={onAnother}>
                {tr("Another price")}
              </button>
              <button type="button" className="secondary" disabled={busy} onClick={onLeave}>
                {tr("Leave it")}
              </button>
            </div>
          )}
        </>
      )}
    </li>
  );
}

/**
 * Which purchase says so: whoever is asked why the price went up can open it
 * and show what was paid.
 */
function Bought({ item }: { item: TooCheap }) {
  const facts: ReactNode[] = [];
  if (item.bought_at) {
    const isToday = new Date(item.bought_at).toDateString() === new Date().toDateString();
    facts.push(isToday ? tr("today") : shortDate(item.bought_at));
  }
  if (item.purchase) {
    facts.push(
      <Link key="purchase" href={`/purchases/${item.purchase.id}`}>
        {item.purchase.number}
      </Link>,
    );
    if (item.purchase.supplier) facts.push(item.purchase.supplier);
  }
  if (item.with_transport) facts.push(tr("with transport"));
  if (facts.length === 0) return null;
  return (
    <p className="muted price-small">
      {facts.map((fact, at) => (
        <span key={at}>
          {at > 0 && " · "}
          {fact}
        </span>
      ))}
    </p>
  );
}

const ICONS: Record<Outcome["came"], NavIconName> = {
  changed: "check",
  left: "pause",
  corrected: "check",
  taken: "info",
};

/** What was decided, and the way back from it. */
function Answer({
  item,
  currency,
  outcome,
  mayChange,
  busy,
  onUndo,
  onCorrect,
}: {
  item: TooCheap;
  currency: string;
  outcome: Outcome;
  mayChange: boolean;
  busy: boolean;
  onUndo: () => void;
  onCorrect: () => void;
}) {
  let words: string;
  let back: { label: string; go: () => void } | null = null;
  switch (outcome.came) {
    case "changed":
      words = tr("It sells for {price} now.", { price: price(outcome.price, currency) });
      if (outcome.raiseId) back = { label: tr("Put the old price back"), go: onUndo };
      break;
    case "left":
      words = tr("It stays at {price}. You hear of it again when it costs you more.", {
        price: price(item.price, currency),
      });
      back = { label: tr("Undo"), go: onUndo };
      break;
    case "corrected":
      words = tr("The cost is {amount} now. The price is fine.", {
        amount: price(outcome.cost, currency),
      });
      back = { label: tr("Correct the cost"), go: onCorrect };
      break;
    case "taken":
      words =
        outcome.price === null
          ? tr("This is no longer among your goods.")
          : tr("Somebody else changed this price meanwhile. It is {price} now.", {
              price: price(outcome.price, currency),
            });
  }
  return (
    <div className="price-answer" data-came={outcome.came}>
      <p role="status">
        <NavIcon name={ICONS[outcome.came]} />
        <span>{words}</span>
      </p>
      {back && mayChange && (
        <button type="button" className="link" disabled={busy} onClick={back.go}>
          {back.label}
        </button>
      )}
    </div>
  );
}

/** "2,150 → 2,300", the new one standing out. */
export function FromTo({ from, to }: { from: string | number; to: string | number }) {
  return (
    <span className="price-from-to">
      {price(from)} → <strong>{price(to)}</strong>
    </span>
  );
}

// --------------------------------------------------------------------------
// The boxes
// --------------------------------------------------------------------------

/** Each price as it is and as it will be, before all of them change. */
function ChangeAll({
  items,
  onSure,
  onClose,
}: {
  items: TooCheap[];
  onSure: () => void;
  onClose: () => void;
}) {
  return (
    <Box title={tr("Change these prices?")} onClose={onClose}>
      <ul className="price-changes">
        {items.map((item) => (
          <li key={keyOf(item)}>
            <span>{titleOf(item)}</span>
            <FromTo from={item.price} to={item.proposed!} />
          </li>
        ))}
      </ul>
      <button type="button" className="price-go" onClick={onSure}>
        {tr("Change {count} prices", { count: items.length })}
      </button>
    </Box>
  );
}

/** A price of one's own, higher than the one it has. */
export function OwnPrice({
  of,
  was,
  cost,
  start,
  currency,
  onSave,
  onClose,
}: {
  of: Priced;
  was: string;
  cost: string | null;
  start: string | number | null;
  currency: string;
  onSave: (to: number) => void;
  onClose: () => void;
}) {
  const now = price(was, currency);
  return (
    <Amount
      title={titleOf(of)}
      label={tr("Sells for")}
      help={tr("for one {unit} · was {price}", { unit: unitOf(of), price: now })}
      start={start}
      currency={currency}
      problem={(typed) =>
        typed > Number(was) ? null : tr("Higher than {price}", { price: now })
      }
      margin={(typed) => marginOf(of, typed, Number(cost ?? 0), currency)}
      onSave={onSave}
      onClose={onClose}
    />
  );
}

/**
 * What one really cost, where its purchase had a slip of the finger: the
 * number on its card, typed again.
 */
function RealCost({
  item,
  currency,
  onSave,
  onClose,
}: {
  item: TooCheap;
  currency: string;
  onSave: (cost: number) => void;
  onClose: () => void;
}) {
  return (
    <Amount
      title={titleOf(item)}
      label={tr("It cost you")}
      help={[
        tr("for one {unit}", { unit: unitOf(item) }),
        item.with_transport && tr("with transport"),
      ]
        .filter(Boolean)
        .join(" · ")}
      start={item.cost}
      currency={currency}
      margin={(typed) => marginOf(item, Number(item.price), typed, currency)}
      note={
        item.purchase &&
        tr("Purchase {number} itself stays as you wrote it.", { number: item.purchase.number })
      }
      onSave={onSave}
      onClose={onClose}
    />
  );
}

/** "2300", "14.50": a number as it is typed. */
function typedOut(value: string | number | null): string {
  if (value === null) return "";
  const number = Number(value);
  return Number.isInteger(number) ? String(number) : number.toFixed(2);
}

/** One amount, and what is earned with it while it is typed. */
function Amount({
  title,
  label,
  help,
  start,
  currency,
  problem,
  margin,
  note,
  onSave,
  onClose,
}: {
  title: string;
  label: string;
  help: string;
  start: string | number | null;
  currency: string;
  /** What is wrong with a number, if anything is. */
  problem?: (typed: number) => string | null;
  margin: (typed: number) => { words: string; isLoss: boolean } | null;
  note?: string | null;
  onSave: (typed: number) => void;
  onClose: () => void;
}) {
  const [text, setText] = useState(() => typedOut(start));
  const box = useRef<HTMLInputElement>(null);
  // The first key typed replaces what stands there.
  useEffect(() => {
    box.current?.focus();
    box.current?.select();
  }, []);
  const typed = Number(text);
  const wrong = text === "" ? null : (problem?.(typed) ?? null);
  const isRight = typed > 0 && !wrong;
  const earned = margin(typed);

  function save(event: FormEvent) {
    event.preventDefault();
    if (isRight) onSave(typed);
  }

  return (
    <Box title={title} onClose={onClose}>
      <form onSubmit={save} className="price-amount">
        <Field label={label} hint={currencySymbol(currency)} help={help}>
          <input
            ref={box}
            inputMode="decimal"
            autoComplete="off"
            value={text}
            onChange={(event) => {
              const now = event.target.value.replace(/[,\s]/g, "");
              if (/^\d{0,12}(\.\d{0,2})?$/.test(now)) setText(now);
            }}
          />
        </Field>
        <div role="status">
          {wrong && <p className="price-is-loss">{wrong}</p>}
          {earned && (
            <p className={earned.isLoss ? "price-is-loss" : "price-is-gain"}>{earned.words}</p>
          )}
        </div>
        {note && <p className="muted price-small">{note}</p>}
        <button type="submit" className="price-go" disabled={!isRight}>
          {tr("Save")}
        </button>
      </form>
    </Box>
  );
}

// --------------------------------------------------------------------------
// Many at once
// --------------------------------------------------------------------------

/** All goods of a kind in one go: of those on the page first. */
export function RaiseMany({ items }: { items: TooCheap[] }) {
  const kinds = new Map(
    items.flatMap((item) =>
      item.category_id ? [[item.category_id, item.category_name ?? ""] as const] : [],
    ),
  );
  return (
    <section className="card price-many">
      <h2 className="card-title">{tr("Raise many at once")}</h2>
      <ul className="menu-list">
        {[...kinds].slice(0, 3).map(([id, name]) => (
          <li key={id}>
            <Link href={`/products/prices?raise=${id}`}>{tr("All of {kind}", { kind: name })}</Link>
          </li>
        ))}
        <li>
          <Link href="/products/prices?raise=kinds">
            {kinds.size === 0
              ? tr("One kind of goods, or all of them")
              : tr("Another kind of goods, or all of them")}
          </Link>
        </li>
      </ul>
    </section>
  );
}

/** Right after a purchase, in place of its form: what of it sells too cheaply now. */
export function PricesOfPurchase({ bought, onDone }: { bought: TooCheap[]; onDone: () => void }) {
  const prices = usePrices(bought);
  const here = useRef<HTMLElement>(null);
  const { items, came } = prices.shown;
  const isOpen = (items ?? []).some((item) => !(keyOf(item) in came));

  // It took the place of the form that was being typed into.
  useEffect(() => here.current?.focus({ preventScroll: true }), []);

  return (
    <section ref={here} tabIndex={-1} className="prices" aria-labelledby="prices-of-purchase">
      <h2 id="prices-of-purchase">{tr("Prices to look at")}</h2>
      <PriceCards prices={prices} isPurchase />
      {/* What is still open waits on the first page. */}
      <button type="button" className={isOpen ? "secondary price-go" : "price-go"} onClick={onDone}>
        {isOpen ? tr("Later") : tr("Done")}
      </button>
      <RaiseMany items={items ?? []} />
      <p className="price-guide">
        <GuideLink topic="price-warning" />
      </p>
    </section>
  );
}
