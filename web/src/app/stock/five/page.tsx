"use client";

/**
 * Two minutes a day: the app picks five items, somebody counts them on the
 * shelf, and it says whether any are missing (docs/five-items.md).
 *
 * What the books say is never shown before the goods are counted, because the
 * server does not send it: a first number that does not fit is asked for once
 * more, without a word about how far off it is.
 */

import Link from "next/link";
import {
  Suspense,
  useCallback,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type ReactNode,
} from "react";

import { AppShell } from "@/components/AppShell";
import { DayAndBranch, useDayAndBranch } from "@/components/DayAndBranch";
import { GuideLink } from "@/components/LegalPage";
import { NavIcon, type NavIconName } from "@/components/NavIcons";
import { ProductImage } from "@/components/Storefront";
import { Alert, Field, PageHead } from "@/components/ui";
import { ApiError, api, type BranchCount, type CountedItem, type FiveItems } from "@/lib/api";
import {
  inPacks,
  isOpen,
  isTold,
  isWrong,
  leftOf,
  mayLookBack,
  nextAfter,
  sayRight,
  sayWrong,
  seesFiveItems,
  wrongOf,
} from "@/lib/five-items";
import { dateTime, money, quantity, shortDate, unitLabel } from "@/lib/format";
import { nameOf } from "@/lib/goods";
import { tr } from "@/lib/i18n";
import { describeError, useSession } from "@/lib/session";
import { tillBranchOf } from "@/lib/till-branch";

export default function FiveItemsPage() {
  return (
    <AppShell>
      <Suspense fallback={<p className="muted">{tr("Loading…")}</p>}>
        <Page />
      </Suspense>
    </AppShell>
  );
}

/** Asked for every branch, where the address would otherwise mean this computer's. */
const ALL = "all";

function Page() {
  const { session, can, canWrite } = useSession();
  const { day, branchId, turnTo } = useDayAndBranch();
  const [today, setToday] = useState("");
  const branches = session?.branches ?? [];
  const looksBack = mayLookBack(can);

  if (!seesFiveItems(can, canWrite)) {
    return <Alert kind="warn">{tr("Whoever sells or counts stock counts them.")}</Alert>;
  }

  // Opened by itself it is today, at the branch this computer sells from. On
  // the day of an evening message it is every branch, as the message is.
  const shown =
    branchId === ALL ? "" : branchId || (day ? "" : (tillBranchOf(session)?.id ?? ""));

  return (
    <div className="five">
      <PageHead
        title={tr("Count five items")}
        subtitle={tr("Two minutes a day. The app picks them.")}
      />
      {(looksBack || branches.length > 1) && (
        <DayAndBranch
          day={looksBack ? day || today : undefined}
          today={today}
          branchId={shown}
          branches={branches}
          onTurn={(change) =>
            turnTo({
              day: change.day ?? day,
              branch: (change.branch ?? shown) || ALL,
            })
          }
        />
      )}
      {/* Begun again for another day or branch, so that no count of one ever
          stands under the date of another, however slow the answer. */}
      <Counts key={`${day}:${shown}`} day={day} branchId={shown} onToday={setToday} />
      <p className="five-guide">
        <GuideLink topic="five-items" />
      </p>
    </div>
  );
}

/** Where to look next, once the page is drawn as it is now. */
type Turn = { to: string; into: boolean } | null;

function Counts({
  day,
  branchId,
  onToday,
}: {
  day: string;
  branchId: string;
  onToday: (today: string) => void;
}) {
  const [data, setData] = useState<FiveItems | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [openId, setOpenId] = useState<string | null>(null);
  const [isAgain, setIsAgain] = useState(false);
  const [busy, setBusy] = useState(false);
  /** Why the last thing was not done, and at which item or branch. */
  const [refused, setRefused] = useState<{ at: string; why: string } | null>(null);
  const [turn, setTurn] = useState<Turn>(null);
  const page = useRef<HTMLDivElement>(null);
  // Only the last question's answer counts.
  const asked = useRef(0);

  const load = useCallback(async () => {
    const mine = ++asked.current;
    try {
      const answer = await api.fiveItems(day || undefined, branchId || undefined);
      if (mine !== asked.current) return;
      const items = answer.branches.flatMap((branch) => branch.items);
      setData(answer);
      setError(null);
      setOpenId((was) => {
        if (items.some((item) => item.id === was)) return was;
        const isOnly = answer.may_count && answer.branches.length === 1;
        return (isOnly && items.find(isOpen)?.id) || null;
      });
      onToday(answer.today);
    } catch (problem) {
      if (mine === asked.current) setError(describeError(problem));
    }
  }, [day, branchId, onToday]);

  useEffect(() => {
    void load();
  }, [load]);

  // Once it is drawn: the next item in sight, and on a computer its box ready
  // to type into. On a phone the keyboard would hide what is to be counted.
  useLayoutEffect(() => {
    if (!turn) return;
    const there = page.current?.querySelector<HTMLElement>(`[data-item="${turn.to}"]`);
    there?.scrollIntoView({ block: "nearest" });
    const isDesk = window.matchMedia?.("(hover: hover) and (pointer: fine)").matches ?? false;
    const box = there?.querySelector<HTMLElement>("input");
    if (box && (isDesk || turn.into)) box.focus({ preventScroll: true });
    else there?.querySelector<HTMLElement>("button")?.focus({ preventScroll: true });
    setTurn(null);
  }, [turn]);

  /** Do something to a branch's count, and show it as it is then. */
  async function change(
    at: string,
    ask: () => Promise<BranchCount>,
    /** What to say without a connection, where there is more to say than that. */
    offline?: string,
  ) {
    if (busy) return null;
    setBusy(true);
    setRefused(null);
    try {
      const fresh = await ask();
      // Whatever was asked before knows nothing of this yet.
      asked.current++;
      setData(
        (was) =>
          was && {
            ...was,
            branches: was.branches.map((one) => (one.id === fresh.id ? fresh : one)),
          },
      );
      return fresh;
    } catch (problem) {
      const isOffline = problem instanceof ApiError && problem.status === 0;
      setRefused({ at, why: (isOffline && offline) || describeError(problem) });
      // Somebody else was quicker, or the day is over: show it as it is.
      if (!isOffline) void load();
      return null;
    } finally {
      setBusy(false);
    }
  }

  function open(item: CountedItem | undefined, into = false) {
    setOpenId(item?.id ?? null);
    setIsAgain(false);
    setRefused(null);
    if (item) setTurn({ to: item.id, into });
  }

  async function begin(branch: BranchCount) {
    const fresh = await change(branch.id, () => api.beginFiveItems(branch.id));
    if (fresh) open(fresh.items.find(isOpen));
  }

  async function count(item: CountedItem, counted: number) {
    const fresh = await change(
      item.id,
      () => api.countFiveItem(item.id, counted, item.tries),
      tr("No connection. Your number is still here."),
    );
    const now = fresh?.items.find((one) => one.id === item.id);
    if (!fresh || !now) return;
    setIsAgain(false);
    if (now.state !== "right") {
      // Still at that shelf: straight on to the second number, or to what it says.
      setTurn({ to: now.id, into: now.state === "again" });
      return;
    }
    const next = nextAfter(fresh, item.id);
    if (next) open(next);
    else {
      setOpenId(null);
      setTurn({ to: `all-${fresh.id}`, into: false });
    }
  }

  function putRight(item: CountedItem) {
    const difference = Number(item.difference);
    const howMany = quantity(Math.abs(difference));
    const what =
      difference < 0
        ? [
            tr("{count} are taken off the stock.", { count: howMany }),
            tr("The evening message still says that they were missing."),
          ]
        : [tr("{count} are added to the stock.", { count: howMany })];
    const sure = window.confirm([tr("Put the stock right?"), ...what].join(" "));
    if (sure) void change(item.id, () => api.putFiveItemRight(item.id));
  }

  if (error) return <Alert>{error}</Alert>;
  if (!data) return <p className="muted">{tr("Loading…")}</p>;

  const isOnly = data.branches.length === 1;
  const isToday = data.day === data.today;
  return (
    <div ref={page}>
      {data.branches.map((branch) => (
        <section key={branch.id} className="five-branch" aria-label={branch.name}>
          {!isOnly && <h2>{branch.name}</h2>}
          {refused?.at === branch.id && (
            <Refused why={refused.why} isBegun={branch.is_started} branchId={branch.id} />
          )}
          {branch.is_started ? (
            <>
              <Summary branch={branch} data={data} isToday={isToday} />
              <ul className="five-items">
                {branch.items.map((item) => {
                  const isShown = openId === item.id;
                  const opens = isOpen(item)
                    ? data.may_count || isTold(item)
                    : isWrong(item) || data.may_look_back;
                  const isCounting =
                    isShown &&
                    data.may_count &&
                    !item.put_right_at &&
                    (isAgain || (isOpen(item) && !isTold(item)));
                  return (
                    <Item
                      key={item.id}
                      item={item}
                      currency={data.currency}
                      isShown={isShown && opens}
                      isCounting={isCounting}
                      refused={refused?.at === item.id ? refused.why : null}
                      onOpen={opens ? () => open(isShown ? undefined : item) : null}
                    >
                      {isCounting ? (
                        <Boxes
                          item={item}
                          busy={busy}
                          onCount={(counted) => void count(item, counted)}
                        />
                      ) : (
                        <Details
                          item={item}
                          branch={branch}
                          mayCount={data.may_count}
                          busy={busy}
                          onAgain={() => {
                            setIsAgain(true);
                            setTurn({ to: item.id, into: true });
                          }}
                          onNext={(next) => open(next)}
                          onExplain={async (note) =>
                            Boolean(
                              await change(item.id, () => api.explainFiveItem(item.id, note)),
                            )
                          }
                          onPutRight={() => putRight(item)}
                        />
                      )}
                    </Item>
                  );
                })}
              </ul>
            </>
          ) : data.may_count ? (
            <Offer isOnly={isOnly} busy={busy} onBegin={() => void begin(branch)} />
          ) : (
            <p className="muted">
              {isToday ? tr("Not counted yet") : tr("Nobody counted on this day")}
            </p>
          )}
        </section>
      ))}
    </div>
  );
}

/** Why the last thing was not done; before the first count, with the way on. */
function Refused({
  why,
  isBegun,
  branchId,
}: {
  why: string;
  isBegun: boolean;
  branchId: string;
}) {
  const { can, canWrite } = useSession();
  return (
    <Alert kind="warn">
      {why}{" "}
      {!isBegun && canWrite && can("stock:adjust") && (
        <Link href={`/stock?tab=opening&branch=${branchId}`}>
          {tr("Record what is on the shelves →")}
        </Link>
      )}
    </Alert>
  );
}

/** What it is, for whoever is about to begin. */
function Offer({
  isOnly,
  busy,
  onBegin,
}: {
  isOnly: boolean;
  busy: boolean;
  onBegin: () => void;
}) {
  const points: Array<[NavIconName, string]> = [
    ["five", tr("The app picks five items of this shop.")],
    ["count", tr("Count them on the shelf, and type how many are there.")],
    ["look", tr("Then it says whether any are missing.")],
  ];
  return (
    <div className="card">
      {isOnly ? (
        <ul className="evening-points">
          {points.map(([icon, words]) => (
            <li key={icon}>
              <NavIcon name={icon} />
              <span>{words}</span>
            </li>
          ))}
        </ul>
      ) : (
        <p style={{ marginTop: 0 }}>{tr("Not counted yet")}</p>
      )}
      <button type="button" className="five-begin" disabled={busy} onClick={onBegin}>
        {tr("Begin")}
      </button>
      {isOnly && (
        <p className="muted five-secret">
          {tr("It takes about two minutes. Nobody knows beforehand which ones come.")}
        </p>
      )}
    </div>
  );
}

/** How far it is, and in the end what it came to. */
function Summary({
  branch,
  data,
  isToday,
}: {
  branch: BranchCount;
  data: FiveItems;
  isToday: boolean;
}) {
  const all = branch.items.length;
  const left = leftOf(branch);
  const wrong = wrongOf(branch);
  const isDone = left === 0;
  const [icon, tone, words]: [NavIconName, string, string] = !isDone
    ? ["waiting", "plain", tr("Counted: {done} of {total}", { done: all - left, total: all })]
    : wrong > 0
      ? ["look", "warn", sayWrong(wrong)]
      : ["check", "ok", sayRight(all)];
  return (
    <div className="card five-summary" data-tone={tone} data-item={`all-${branch.id}`} role="status">
      <NavIcon name={icon} />
      <div>
        <strong>{words}</strong>
        {isDone && isToday && data.may_count && (
          <span className="muted">{tr("Done for today. Tomorrow the app picks others.")}</span>
        )}
        {data.may_look_back && branch.counted_by && branch.counted_at && (
          <span className="muted">
            {tr("By {name}, {when}.", {
              name: branch.counted_by,
              when: dateTime(branch.counted_at),
            })}
          </span>
        )}
        {!isDone && (
          <span className="five-bar" aria-hidden="true">
            <span style={{ width: `${((all - left) / all) * 100}%` }} />
          </span>
        )}
      </div>
    </div>
  );
}

/** What came of one item, in one line. */
function came(item: CountedItem, currency: string): string {
  if (item.state === "to_count") return tr("Not counted yet");
  if (item.state === "right") return `${quantity(item.counted)} · ${tr("Right")}`;
  if (item.difference === null) return tr("Count it once more");
  const difference = Number(item.difference);
  const count = Math.abs(difference);
  return [
    difference < 0
      ? tr("{count} missing", { count: quantity(count) })
      : tr("{count} more than the books say", { count: quantity(count) }),
    inPacks(item, count),
    Number(item.worth) > 0 ? tr("worth {amount}", { amount: money(item.worth, currency) }) : null,
  ]
    .filter(Boolean)
    .join(" · ");
}

function Item({
  item,
  currency,
  isShown,
  isCounting,
  refused,
  onOpen,
  children,
}: {
  item: CountedItem;
  currency: string;
  isShown: boolean;
  isCounting: boolean;
  /** Why the last thing asked of it was not done. */
  refused: string | null;
  /** Null for one with nothing more to say. */
  onOpen: (() => void) | null;
  children: ReactNode;
}) {
  const name = nameOf(item);
  const mark: NavIconName | null =
    item.state === "right" ? "right" : isWrong(item) || isTold(item) ? "look" : null;
  const head = (
    <>
      <ProductImage src={item.image_url} name={name} className="thumb small" />
      <span className="five-name">
        <strong>{name}</strong>
        {!isCounting && <span data-came={item.state}>{came(item, currency)}</span>}
      </span>
      {mark && (
        <span className="five-mark" data-came={item.state}>
          <NavIcon name={mark} />
        </span>
      )}
      {onOpen && (
        <span className="five-turn" data-open={isShown || undefined}>
          <NavIcon name="next" />
        </span>
      )}
    </>
  );
  return (
    <li className="card five-item" data-item={item.id}>
      {onOpen ? (
        <button type="button" className="five-head" aria-expanded={isShown} onClick={onOpen}>
          {head}
        </button>
      ) : (
        <div className="five-head">{head}</div>
      )}
      {refused && <Alert kind="warn">{refused}</Alert>}
      {isShown && <div className="five-body">{children}</div>}
    </li>
  );
}

/** Where the number is typed: two boxes for what stands there in cartons. */
function Boxes({
  item,
  busy,
  onCount,
}: {
  item: CountedItem;
  busy: boolean;
  onCount: (counted: number) => void;
}) {
  const [packs, setPacks] = useState("");
  const [loose, setLoose] = useState("");
  const unit = unitLabel(item.unit);
  const typed =
    packs === "" && loose === ""
      ? null
      : Number(packs) * Number(item.pack?.units ?? 1) + Number(loose);

  // Counted once more, in the same boxes.
  useEffect(() => {
    setPacks("");
    setLoose("");
  }, [item.tries]);

  const box = (value: string, set: (value: string) => void, label: string) => (
    <input
      value={value}
      onChange={(event) => set(event.target.value.replace(/\D/g, "").slice(0, 5))}
      inputMode="numeric"
      autoComplete="off"
      aria-label={label}
    />
  );

  return (
    <form
      onSubmit={(event) => {
        event.preventDefault();
        if (typed !== null && !busy) onCount(typed);
      }}
    >
      {item.state === "again" && (
        <Alert kind="warn">
          {tr("That does not fit. Look in other places too, then count once more.")}
        </Alert>
      )}
      {item.pack ? (
        <>
          <div className="five-boxes">
            <Field label={item.pack.name} hint={`${quantity(item.pack.units)} ${unit}`}>
              {box(packs, setPacks, item.pack.name)}
            </Field>
            <Field label={tr("Loose ones")} hint={unit}>
              {box(loose, setLoose, tr("Loose ones"))}
            </Field>
          </div>
          {typed !== null && (
            <p className="five-together">
              {tr("Together {count}", { count: `${quantity(typed)} ${unit}` })}
            </p>
          )}
        </>
      ) : (
        <Field label={tr("How many are there?")} hint={unit}>
          {box(loose, setLoose, tr("How many are there?"))}
        </Field>
      )}
      <button type="submit" disabled={busy || typed === null}>
        {busy ? tr("Saving…") : tr("Save")}
      </button>
    </form>
  );
}

/** All there is to say of an item that was counted, and what to do next. */
function Details({
  item,
  branch,
  mayCount,
  busy,
  onAgain,
  onNext,
  onExplain,
  onPutRight,
}: {
  item: CountedItem;
  branch: BranchCount;
  mayCount: boolean;
  busy: boolean;
  onAgain: () => void;
  onNext: (item: CountedItem) => void;
  onExplain: (note: string) => Promise<boolean>;
  onPutRight: () => void;
}) {
  const [note, setNote] = useState<string | null>(null);
  const said = [
    isTold(item)
      ? tr("Counted {counted} against {expected}.", {
          counted: quantity(item.counted),
          expected: quantity(item.should_be),
        })
      : null,
    item.state === "again" ? tr("It was counted only once.") : null,
    item.first_counted
      ? tr("At first it was {count}.", { count: quantity(item.first_counted) })
      : null,
    item.fits_since_told
      ? tr("It fits only since the app said how many there should be.")
      : null,
    item.explained
      ? tr("{count} were sold before the count, on a phone without a connection.", {
          count: quantity(item.explained),
        })
      : null,
  ].filter(Boolean);
  const before = item.right_before;
  const who = [
    item.counted_by && item.counted_at
      ? tr("By {name}, {when}.", { name: item.counted_by, when: dateTime(item.counted_at) })
      : null,
    before
      ? before.by
        ? tr("Last right on {day}, counted by {name}.", {
            day: shortDate(before.day),
            name: before.by,
          })
        : tr("Last right on {day}.", { day: shortDate(before.day) })
      : null,
    item.put_right_at
      ? item.put_right_by
        ? tr("The stock was put right by {name}.", { name: item.put_right_by })
        : tr("The stock was put right.")
      : null,
  ].filter(Boolean);
  const mayStill = mayCount && isTold(item) && !item.put_right_at;
  const next = mayCount ? nextAfter(branch, item.id) : undefined;

  return (
    <>
      {said.map((sentence) => (
        <p key={sentence}>{sentence}</p>
      ))}
      {who.map((sentence) => (
        <p key={sentence} className="muted five-small">
          {sentence}
        </p>
      ))}
      {item.note && note === null && <p className="five-note">“{item.note}”</p>}
      {mayStill && (
        <>
          <Alert kind="warn">
            {Number(item.difference) < 0
              ? tr("Was it sold, and the sale not written down? Write it down, then count again.")
              : tr(
                  "Did goods come in that are not written down? Write them down, then count again.",
                )}
          </Alert>
          {note !== null && (
            <form
              className="five-why"
              onSubmit={async (event) => {
                event.preventDefault();
                if (await onExplain(note.trim())) setNote(null);
              }}
            >
              <Field label={tr("Do you know why?")}>
                <input
                  value={note}
                  onChange={(event) => setNote(event.target.value)}
                  placeholder={tr("e.g. two broke this morning")}
                  maxLength={300}
                  autoFocus
                />
              </Field>
              <button type="submit" className="secondary" disabled={busy}>
                {busy ? tr("Saving…") : tr("Save")}
              </button>
            </form>
          )}
          <div className="row">
            <button type="button" className="secondary" disabled={busy} onClick={onAgain}>
              {tr("Count again")}
            </button>
            {next && (
              <button type="button" disabled={busy} onClick={() => onNext(next)}>
                {tr("Next item")}
              </button>
            )}
          </div>
        </>
      )}
      <div className="five-more">
        {mayStill && note === null && (
          <button
            type="button"
            className="link"
            disabled={busy}
            onClick={() => setNote(item.note ?? "")}
          >
            {item.note ? tr("Change the note") : tr("Do you know why?")}
          </button>
        )}
        {item.may_put_right && (
          <button type="button" className="link" disabled={busy} onClick={onPutRight}>
            {tr("Put the stock right")}
          </button>
        )}
        <Link href={`/stock?tab=movements&product=${item.product_id}&branch=${branch.id}`}>
          {tr("What happened to it")}
        </Link>
      </div>
    </>
  );
}
