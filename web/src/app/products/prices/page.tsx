"use client";

/**
 * What the shop sells too cheaply since it last bought it, raising the prices
 * of a whole kind of goods, and the last raises, to put back
 * (docs/price-warning.md).
 *
 * One page, and its address says which part of it is shown: what was decided
 * on the list is still there after a kind of goods was raised, and the
 * browser's own way back works.
 */

import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import {
  Suspense,
  memo,
  useCallback,
  useEffect,
  useRef,
  useState,
  type FormEvent,
  type ReactNode,
} from "react";

import { AppShell } from "@/components/AppShell";
import { GuideLink } from "@/components/LegalPage";
import { NavIcon } from "@/components/NavIcons";
import {
  FromTo,
  LATELY,
  OwnPrice,
  PriceCards,
  RaiseMany,
  usePrices,
  type Prices,
} from "@/components/PriceWarning";
import { Alert, Box, Empty, Field, PageHead } from "@/components/ui";
import {
  ApiError,
  api,
  type PriceKind,
  type PriceLine,
  type PriceList,
  type PriceRaise,
  type PricesChanged,
  type RaiseScope,
} from "@/lib/api";
import { dateTime, price, quantity } from "@/lib/format";
import { countOf, tr } from "@/lib/i18n";
import {
  keyOf,
  nameOfKind,
  nameOfRaise,
  newPrice,
  percentUp,
  seesPrices,
  titleOf,
} from "@/lib/prices";
import { describeError, useSession } from "@/lib/session";

const HERE = "/products/prices";

export default function PricesPage() {
  return (
    <AppShell>
      <Suspense fallback={<p className="muted">{tr("Loading…")}</p>}>
        <Page />
      </Suspense>
    </AppShell>
  );
}

function Page() {
  const { can } = useSession();
  if (!seesPrices(can)) {
    return <Alert kind="warn">{tr("This page is for whoever sees what goods cost.")}</Alert>;
  }
  return <PricesToLookAt />;
}

function PricesToLookAt() {
  const router = useRouter();
  const raise = useSearchParams().get("raise");
  const prices = usePrices();
  const { shown, error } = prices;

  if (!shown.items) {
    return (
      <div className="prices">
        <PageHead title={tr("Prices to look at")} />
        {error ? (
          <>
            <Alert>{error}</Alert>
            <button type="button" className="secondary" onClick={() => void prices.load()}>
              {tr("Try again")}
            </button>
          </>
        ) : (
          <p className="muted">{tr("Loading…")}</p>
        )}
      </div>
    );
  }

  if (raise && shown.mayChange) {
    const onRaised = (changed: PricesChanged) => {
      prices.raised(changed);
      router.replace(HERE);
    };
    return raise === "kinds" ? (
      <Kinds onRaised={onRaised} />
    ) : (
      <RaiseKind key={raise} which={raise} onRaised={onRaised} />
    );
  }

  return (
    <div className="prices">
      <PageHead title={tr("Prices to look at")} />
      <Alert>{error}</Alert>
      <PriceCards prices={prices} />
      {shown.items.length === 0 && (
        <div className="card">
          <Empty title={tr("Nothing sells too cheaply")}>
            {tr("When you buy at a higher price, you see here which price to raise.")}
          </Empty>
        </div>
      )}
      {shown.mayChange && <RaiseMany items={shown.items} />}
      <Lately prices={prices} />
      <p className="price-guide">
        <GuideLink topic="price-warning" />
      </p>
    </div>
  );
}

/** The last raises: each can be put back while it is not a week old. */
function Lately({ prices }: { prices: Prices }) {
  const [asks, setAsks] = useState<PriceRaise | null>(null);
  const { raises, together, mayChange } = prices.shown;
  // The one just made here has its own way back, at the top.
  const list = raises.filter((one) => one.id !== together?.id);
  const said = prices.said?.at === LATELY ? prices.said : null;
  if (list.length === 0 && !said) return null;

  return (
    <section className="card price-lately">
      <h2 className="card-title">{tr("Raised lately")}</h2>
      {said && <Alert kind={said.kind}>{said.words}</Alert>}
      <ul>
        {list.map((raise) => (
          <li key={raise.id}>
            <span>
              <strong>{nameOfRaise(raise)}</strong>
              <span className="muted price-small">
                {[
                  raise.only
                    ? `${price(raise.only.from)} → ${price(raise.only.to)}`
                    : raise.rate && percentUp(raise.rate),
                  raise.by,
                  dateTime(raise.made_at),
                ]
                  .filter(Boolean)
                  .join(" · ")}
              </span>
            </span>
            {mayChange && (
              <button
                type="button"
                className="link"
                disabled={prices.busy}
                aria-label={`${tr("Put back")}: ${nameOfRaise(raise)}`}
                onClick={() => setAsks(raise)}
              >
                {tr("Put back")}
              </button>
            )}
          </li>
        ))}
      </ul>
      {asks && (
        <Box title={tr("Put the old prices back?")} onClose={() => setAsks(null)}>
          <p style={{ marginTop: 0 }}>
            <strong>{nameOfRaise(asks)}</strong>
          </p>
          <p>{tr("A price that was changed again since then stays.")}</p>
          <button
            type="button"
            className="price-go"
            onClick={() => {
              setAsks(null);
              void prices.putManyBack(LATELY, asks.id);
            }}
          >
            {tr("Put back|sure")}
          </button>
        </Box>
      )}
    </section>
  );
}

/** A page about raising, with the way back to the list. */
function RaiseFrame({
  title,
  subtitle,
  children,
}: {
  title: string;
  subtitle?: ReactNode;
  children: ReactNode;
}) {
  return (
    <div className="prices">
      <PageHead
        title={title}
        subtitle={subtitle}
        actions={
          <Link href={HERE}>
            <button type="button" className="secondary">
              {tr("Prices to look at")}
            </button>
          </Link>
        }
      />
      {children}
    </div>
  );
}

/** Which goods to raise: a kind of them, or all. Those that became dearer come first. */
function Kinds({ onRaised }: { onRaised: (changed: PricesChanged) => void }) {
  const [kinds, setKinds] = useState<PriceKind[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    api
      .priceKinds()
      .then(setKinds)
      .catch((problem) => setError(describeError(problem)));
  }, []);

  // A shop without kinds of goods has nothing to choose from.
  if (kinds?.length === 1) return <RaiseKind which={wayTo(kinds[0])} onRaised={onRaised} />;
  return (
    <RaiseFrame title={tr("Raise prices")}>
      <Alert>{error}</Alert>
      {!kinds && !error && <p className="muted">{tr("Loading…")}</p>}
      {kinds && (
        <div className="card">
          {kinds.length === 0 ? (
            <Empty title={tr("No goods with a price yet")} />
          ) : (
            <ul className="menu-list">
              {kinds.map((kind) => (
                <li key={wayTo(kind)}>
                  <Link href={`${HERE}?raise=${wayTo(kind)}`}>
                    {nameOfKind(kind)}
                    <span className="sub">
                      {countOf(kind.goods, "1 item", "{count} items")}
                      {kind.dearer > 0 &&
                        ` · ${tr("{count} cost you more now", { count: kind.dearer })}`}
                    </span>
                  </Link>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </RaiseFrame>
  );
}

/** How the address names a kind of goods: by its id, or "all" and "no_kind". */
const wayTo = (kind: PriceKind) => kind.category_id ?? kind.scope;

function fromAddress(which: string): { scope: RaiseScope; category_id?: string } {
  if (which === "all" || which === "no_kind") return { scope: which };
  return { scope: "kind", category_id: which };
}

const USUAL = [0.03, 0.05, 0.1];
/** The server takes no more than five times the price. */
const MOST = 400;
/** So many, and it is quicker to search for the ones to leave out. */
const MANY = 15;

/**
 * The prices of a kind of goods, each as it is and so many percent higher:
 * anything can be left out or given another price, and one click does it.
 */
function RaiseKind({
  which,
  onRaised,
}: {
  which: string;
  onRaised: (changed: PricesChanged) => void;
}) {
  const { session } = useSession();
  const [list, setList] = useState<PriceList | null>(null);
  /** What the server started with: how much dearer these goods became. */
  const [start, setStart] = useState<number | null>(null);
  /** Left out, and given a price by hand, by the key of the price. */
  const [out, setOut] = useState<ReadonlySet<string>>(new Set());
  const [own, setOwn] = useState<ReadonlyMap<string, number>>(new Map());
  const [search, setSearch] = useState("");
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [asks, setAsks] = useState<"rate" | PriceLine | null>(null);
  // Only the last question's answer counts.
  const asked = useRef(0);
  const isFirst = useRef(true);
  /** What was sent and got no answer keeps its key: it is done once. */
  const sent = useRef({ wish: "", key: "" });

  const load = useCallback(
    async (rate?: number) => {
      const mine = ++asked.current;
      setLoading(true);
      try {
        const answer = await api.priceList({ ...fromAddress(which), rate: rate?.toFixed(4) });
        if (mine !== asked.current) return;
        if (isFirst.current) {
          isFirst.current = false;
          setStart(Number(answer.rate));
          // One that was changed today is not raised once more by default.
          setOut(new Set(answer.lines.filter((line) => line.just_changed).map(keyOf)));
        }
        setList(answer);
        setError(null);
      } catch (problem) {
        if (mine === asked.current) setError(describeError(problem));
      } finally {
        if (mine === asked.current) setLoading(false);
      }
    },
    [which],
  );

  useEffect(() => {
    void load();
  }, [load]);

  const tick = useCallback((keys: string[], isIn: boolean) => {
    setOut((was) => {
      const now = new Set(was);
      for (const key of keys) {
        if (isIn) now.delete(key);
        else now.add(key);
      }
      return now;
    });
  }, []);

  if (!list) {
    return (
      <RaiseFrame title={tr("Raise prices")}>
        {error ? (
          <>
            <Alert>{error}</Alert>
            <button type="button" className="secondary" onClick={() => void load()}>
              {tr("Try again")}
            </button>
          </>
        ) : (
          <p className="muted">{tr("Loading…")}</p>
        )}
      </RaiseFrame>
    );
  }

  /** What a line will sell for; null where the percentage is too little. */
  const target = (line: PriceLine) =>
    own.get(keyOf(line)) ?? (line.to === null ? null : Number(line.to));
  const isIn = (line: PriceLine) => target(line) !== null && !out.has(keyOf(line));
  const chosen = list.lines.filter(isIn);
  const wanted = search.trim().toLowerCase();
  const inSight = list.lines.filter(
    (line) =>
      !wanted ||
      // By either of its names, whichever is shown.
      [titleOf(line), line.name, line.local_name].some((name) =>
        name?.toLowerCase().includes(wanted),
      ),
  );
  const able = inSight.filter((line) => target(line) !== null);
  const ticked = able.filter(isIn).length;
  const rate = Number(list.rate);
  const rates = [...new Set([...USUAL, start ?? rate, rate])].sort((a, b) => a - b);

  async function raise() {
    if (!list || busy) return;
    const lines = chosen.map((line) => newPrice(line, target(line)!));
    const wish = JSON.stringify(lines);
    if (sent.current.wish !== wish) sent.current = { wish, key: crypto.randomUUID() };
    setBusy(true);
    setError(null);
    try {
      const changed = await api.raisePrices({
        lines,
        ...fromAddress(which),
        rate: list.rate,
        idempotency_key: sent.current.key,
      });
      onRaised(changed);
    } catch (problem) {
      if (!(problem instanceof ApiError && problem.status === 0)) {
        sent.current = { wish: "", key: "" };
      }
      setError(describeError(problem));
      setBusy(false);
    }
  }

  return (
    <RaiseFrame title={nameOfKind(list)} subtitle={whyRaise(list)}>
      <div className="card">
        <div className="card-title" id="raise-rate">
          {tr("How much higher?")}
        </div>
        <div className="chips raise-rates" role="group" aria-labelledby="raise-rate">
          {rates.map((one) => (
            <button
              key={one}
              type="button"
              className={one === rate ? "chip is-active" : "chip"}
              aria-pressed={one === rate}
              disabled={busy}
              onClick={() => void load(one)}
            >
              {percentUp(one)}
            </button>
          ))}
          <button type="button" className="chip" disabled={busy} onClick={() => setAsks("rate")}>
            {tr("Other")}
          </button>
        </div>
        <p className="raise-careful">
          <NavIcon name="careful" />
          <span>{tr("Leave out goods whose price the government sets.")}</span>
        </p>
      </div>

      {list.lines.length > MANY && (
        <input
          type="search"
          className="raise-search"
          placeholder={tr("Search for goods")}
          aria-label={tr("Search for goods")}
          value={search}
          onChange={(event) => setSearch(event.target.value)}
        />
      )}
      <div className="card raise-goods" aria-busy={loading}>
        {able.length > 1 && (
          <label className="raise-all">
            <input
              type="checkbox"
              checked={ticked === able.length}
              ref={(box) => {
                if (box) box.indeterminate = ticked > 0 && ticked < able.length;
              }}
              disabled={busy}
              onChange={() => tick(able.map(keyOf), ticked < able.length)}
            />
            <span>{tr("{count} of {total} chosen", { count: ticked, total: able.length })}</span>
          </label>
        )}
        <ul>
          {inSight.map((line) => (
            <Line
              key={keyOf(line)}
              line={line}
              to={target(line)}
              isIn={isIn(line)}
              busy={busy}
              onTick={tick}
              onOwn={setAsks}
            />
          ))}
        </ul>
        {inSight.length === 0 && <p className="muted">{tr("Nothing matches")}</p>}
      </div>

      <div className="raise-go">
        <Alert>{error}</Alert>
        <button
          type="button"
          disabled={busy || loading || chosen.length === 0}
          onClick={() => void raise()}
        >
          {busy
            ? tr("Saving…")
            : chosen.length === 0
              ? tr("Choose at least one")
              : countOf(chosen.length, "Raise 1 price", "Raise {count} prices")}
        </button>
      </div>

      {asks === "rate" && (
        <OtherRate
          onClose={() => setAsks(null)}
          onShow={(percent) => {
            setAsks(null);
            void load(percent / 100);
          }}
        />
      )}
      {asks && asks !== "rate" && (
        <OwnPrice
          of={asks}
          was={asks.price}
          cost={asks.cost}
          start={target(asks)}
          currency={session?.currency ?? "ETB"}
          onClose={() => setAsks(null)}
          onSave={(to) => {
            const key = keyOf(asks);
            setAsks(null);
            setOwn((was) => new Map(was).set(key, to));
            tick([key], true);
          }}
        />
      )}
    </RaiseFrame>
  );
}

/** Whether they did become dearer: the reason a customer is given. */
function whyRaise(list: PriceList): string {
  const { dearer, goods } = list;
  if (dearer === 0) return tr("None of these costs you more now.");
  const percent = quantity(Math.round(Number(list.rise) * 1000) / 10);
  if (dearer === 1) return tr("1 of {goods} costs you {percent}% more now.", { goods, percent });
  return [
    tr("{dearer} of {goods} cost you more now.", { dearer, goods }),
    tr("Mostly {percent}% more.", { percent }),
  ].join(" ");
}

/** One price: in or out, as it is and as it will be. */
const Line = memo(function Line({
  line,
  to,
  isIn,
  busy,
  onTick,
  onOwn,
}: {
  line: PriceLine;
  to: number | null;
  isIn: boolean;
  busy: boolean;
  onTick: (keys: string[], isIn: boolean) => void;
  onOwn: (line: PriceLine) => void;
}) {
  const title = titleOf(line);
  return (
    <li>
      <label>
        <input
          type="checkbox"
          checked={isIn}
          disabled={busy || to === null}
          onChange={(event) => onTick([keyOf(line)], event.target.checked)}
        />
        <span>
          <span>{title}</span>
          {to === null ? (
            <span className="muted price-small">
              {tr("Stays at {price}: too little to change it.", { price: price(line.price) })}
            </span>
          ) : (
            <FromTo from={line.price} to={to} />
          )}
          {line.just_changed && (
            <span className="price-small raise-changed">{tr("Its price was just changed")}</span>
          )}
          {line.cost !== null && to !== null && to <= Number(line.cost) && (
            <span className="price-small price-is-loss">
              {tr("It costs you {amount}", { amount: price(line.cost) })}
            </span>
          )}
        </span>
      </label>
      <button
        type="button"
        className="raise-own"
        title={tr("Another price")}
        aria-label={`${tr("Another price")}: ${title}`}
        disabled={busy}
        onClick={() => onOwn(line)}
      >
        <NavIcon name="pencil" />
      </button>
    </li>
  );
});

/** By how much, in percent. */
function OtherRate({
  onShow,
  onClose,
}: {
  onShow: (percent: number) => void;
  onClose: () => void;
}) {
  const [text, setText] = useState("");
  const box = useRef<HTMLInputElement>(null);
  useEffect(() => box.current?.focus(), []);
  const typed = Number(text);
  const isRight = typed > 0 && typed <= MOST;

  function show(event: FormEvent) {
    event.preventDefault();
    if (isRight) onShow(typed);
  }

  return (
    <Box title={tr("How much higher?")} onClose={onClose}>
      <form onSubmit={show} className="price-amount">
        <Field label={tr("Percent")} hint="%">
          <input
            ref={box}
            inputMode="decimal"
            autoComplete="off"
            value={text}
            onChange={(event) => {
              const now = event.target.value.trim();
              if (/^\d{0,3}(\.\d?)?$/.test(now)) setText(now);
            }}
          />
        </Field>
        <div role="status">
          {typed > MOST && (
            <p className="price-is-loss">{tr("At most {percent}%", { percent: MOST })}</p>
          )}
        </div>
        <button type="submit" className="price-go" disabled={!isRight}>
          {tr("Show")}
        </button>
      </form>
    </Box>
  );
}
