"use client";

/**
 * How a day went, in one answer: all is good, or where to look; and having it
 * come every evening on Telegram (docs/evening-message.md).
 *
 * The button under a message on Telegram opens this page, on that message's
 * day.
 */

import Link from "next/link";
import { Suspense, useCallback, useEffect, useRef, useState } from "react";

import { AppShell } from "@/components/AppShell";
import { ConnectTelegram } from "@/components/ConnectTelegram";
import { useDayAndBranch } from "@/components/DayAndBranch";
import { GuideLink } from "@/components/LegalPage";
import { NavIcon, type NavIconName } from "@/components/NavIcons";
import { Alert, EthiopianDay, Field, PageHead, Toggle } from "@/components/ui";
import { api, type DayAnswer, type DayLine, type EveningMessage } from "@/lib/api";
import { dayFrom, groupsOf, headline, kindOf, sayDay, sayTime, whereTo } from "@/lib/evening";
import { tr } from "@/lib/i18n";
import { LANGUAGES } from "@/lib/language";
import { describeError, useSession } from "@/lib/session";

export default function EveningPage() {
  return (
    <AppShell>
      <Suspense fallback={<p className="muted">{tr("Loading…")}</p>}>
        <Evening />
      </Suspense>
    </AppShell>
  );
}

function Evening() {
  const { session, can } = useSession();
  const { day, turnTo } = useDayAndBranch();
  const [today, setToday] = useState("");

  if (!can("report:sales")) {
    return <Alert kind="warn">{tr("Only the owner or a manager sees the day's money.")}</Alert>;
  }

  return (
    <>
      <PageHead title={tr("Evening message")} subtitle={tr("All is good, or where to look")} />
      <div className="evening">
        <div>
          <Days
            day={day || today}
            today={today}
            onTurn={(next) => turnTo({ day: next === today ? "" : next })}
          />
          {/* Begun again for another day, so that no answer about one ever
              stands under the date of another. */}
          <Answer key={day} day={day} onToday={setToday} />
        </div>
        {/* It is the reader's own Telegram: support, looking in, has none here. */}
        {!session?.is_support && <OnTelegram today={today} />}
      </div>
    </>
  );
}

/** ‹ Today › */
function Days({
  day,
  today,
  onTurn,
}: {
  day: string;
  today: string;
  onTurn: (day: string) => void;
}) {
  return (
    <div className="day-steps">
      <button
        type="button"
        className="secondary"
        aria-label={tr("The day before")}
        title={tr("The day before")}
        disabled={!day}
        onClick={() => onTurn(dayFrom(day, -1))}
      >
        <NavIcon name="back" />
      </button>
      <div className="day-now">
        <strong>{day && today ? sayDay(day, today) : " "}</strong>
        <span>
          <input
            type="date"
            value={day}
            max={today || undefined}
            aria-label={tr("Day")}
            onChange={(event) => {
              const chosen = event.target.value;
              if (chosen && chosen !== day && chosen <= today) onTurn(chosen);
            }}
          />
          <EthiopianDay value={day} />
        </span>
      </div>
      <button
        type="button"
        className="secondary"
        aria-label={tr("The next day")}
        title={tr("The next day")}
        disabled={!day || !today || day >= today}
        onClick={() => onTurn(dayFrom(day, 1))}
      >
        <NavIcon name="next" />
      </button>
    </div>
  );
}

/** Ask again when somebody comes back to the page: they may have put something right. */
function useOnReturn(ask: () => void) {
  useEffect(() => {
    const back = () => {
      if (document.visibilityState === "visible") ask();
    };
    document.addEventListener("visibilitychange", back);
    return () => document.removeEventListener("visibilitychange", back);
  }, [ask]);
}

function Answer({ day, onToday }: { day: string; onToday: (today: string) => void }) {
  const [data, setData] = useState<DayAnswer | null>(null);
  const [error, setError] = useState<string | null>(null);
  // Only the last question's answer counts.
  const asked = useRef(0);

  const load = useCallback(async () => {
    const mine = ++asked.current;
    try {
      const answer = await api.dayAnswer(day || undefined);
      if (mine !== asked.current) return;
      setData(answer);
      setError(null);
      onToday(answer.today);
    } catch (problem) {
      // An answer from before is not this evening's: it goes.
      if (mine === asked.current) setError(describeError(problem));
    }
  }, [day, onToday]);

  useEffect(() => {
    void load();
  }, [load]);
  useOnReturn(load);

  if (error) return <Alert>{error}</Alert>;
  if (!data) return <p className="muted">{tr("Loading…")}</p>;

  const [icon, tone]: [NavIconName, string] =
    data.state === "look"
      ? ["eye", "warn"]
      : !data.is_over
        ? ["clock", "plain"]
        : data.state === "good" || data.state === "fine"
          ? ["check", "ok"]
          : ["moon", "plain"];
  const { said, shop } = headline(data);
  return (
    <section className="card day-answer" data-tone={tone}>
      <header>
        <NavIcon name={icon} />
        <div>
          <h2>{said}</h2>
          {shop && <p>{shop}</p>}
        </div>
      </header>
      {groupsOf(data).map((group) => (
        <ul key={group[0].kind}>
          {group.map((line, index) => (
            <li key={index}>
              <Line line={line} day={data.day} />
            </li>
          ))}
        </ul>
      ))}
    </section>
  );
}

const MARKS: Partial<Record<DayLine["kind"], NavIconName>> = {
  look: "look",
  good: "right",
  unchecked: "unknown",
  waiting: "waiting",
  note: "info",
};

function Line({ line, day }: { line: DayLine; day: string }) {
  const kind = kindOf(line);
  const mark = MARKS[kind];
  const href = whereTo(line, day);
  const inside = (
    <>
      {mark && <NavIcon name={mark} />}
      <span>{line.text}</span>
      {href && <NavIcon name="next" />}
    </>
  );
  return href ? (
    <Link href={href} className="day-line" data-kind={kind}>
      {inside}
    </Link>
  ) : (
    <div className="day-line" data-kind={kind}>
      {inside}
    </div>
  );
}

/** Having it come every evening: connecting it, its hour, its language, stopping it. */
function OnTelegram({ today }: { today: string }) {
  const { refresh } = useSession();
  const [data, setData] = useState<EveningMessage | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [isConnecting, setIsConnecting] = useState(false);

  const load = useCallback(async () => {
    try {
      setData(await api.eveningMessage());
    } catch {
      // The day's answer says what is wrong, and stands without this.
    }
  }, []);

  useEffect(() => {
    void load();
  }, [load]);
  useOnReturn(load);

  const connected = useCallback(
    (now: EveningMessage) => {
      setData(now);
      // The end of the day offers it to whoever does not have it.
      void refresh();
    },
    [refresh],
  );

  if (!data) return null;

  async function act(work: () => Promise<void>) {
    setBusy(true);
    setError(null);
    try {
      await work();
    } catch (problem) {
      setError(describeError(problem));
    } finally {
      setBusy(false);
    }
  }

  const change = (what: { send_at?: number; language?: "am" | "en"; is_on?: boolean }) =>
    act(async () => {
      setData(await api.changeEveningMessage(what));
      if (what.is_on !== undefined) void refresh();
    });

  function disconnect() {
    const sure = window.confirm(
      `${tr("Disconnect Telegram?")} ${tr("The message no longer comes. You can connect again any time.")}`,
    );
    if (!sure) return;
    void act(async () => {
      await api.disconnectTelegram();
      await load();
      void refresh();
    });
  }

  function stop(other: { id: string; name: string }) {
    const sure = window.confirm(
      `${tr("Stop it for {name}?", { name: other.name })} ${tr("The evening message no longer comes to them. While they see the day's sales, they can connect again.")}`,
    );
    if (!sure) return;
    void act(async () => {
      await api.stopEveningMessageFor(other.id);
      await load();
    });
  }

  const { bot, mine } = data;
  const others = data.others ?? [];
  const quiet = bot && !bot.is_working && (
    <Alert kind="warn">
      {tr("Telegram does not answer just now. Until it does, read it here.")}
    </Alert>
  );
  const connect = (
    <button type="button" className="connect-open" disabled={busy} onClick={() => setIsConnecting(true)}>
      <NavIcon name="send" />
      <span>{tr("Connect Telegram")}</span>
    </button>
  );

  return (
    <div>
      <section className="card">
        <div className="card-title">{tr("On Telegram every evening")}</div>
        <Alert>{error}</Alert>
        {!bot ? (
          <p style={{ margin: 0 }}>
            {tr("This is not turned on yet. Suqe support turns it on, once. Until then, read it here.")}
          </p>
        ) : !mine.is_connected ? (
          <>
            <ul className="evening-points">
              <li>
                <NavIcon name="moon" />
                <span>{tr("One message each evening: all is good, or where to look.")}</span>
              </li>
              <li>
                <NavIcon name="world" />
                <span>{tr("Read it wherever you are. You need not open Suqe.")}</span>
              </li>
              <li>
                <NavIcon name="lock" />
                <span>{tr("It goes through Telegram. It names no customer and no worker.")}</span>
              </li>
            </ul>
            {quiet}
            {connect}
          </>
        ) : (
          <>
            <p className="evening-goes">
              <strong>{mine.chat_name ?? tr("Telegram")}</strong>
              <span className="muted">
                {!mine.is_on
                  ? tr("Stopped. It does not come now.")
                  : mine.next_day && today
                    ? tr("Next: {day}, {time}", {
                        day: sayDay(mine.next_day, today),
                        time: sayTime(mine.send_at),
                      })
                    : sayTime(mine.send_at)}
              </span>
            </p>
            {mine.was_blocked ? (
              <>
                <Alert kind="warn">
                  {tr("You blocked it on Telegram, so it cannot come. Connect it again.")}
                </Alert>
                {connect}
              </>
            ) : (
              <>
                {quiet}
                <Toggle
                  label={tr("Send it every evening")}
                  checked={mine.is_on}
                  disabled={busy}
                  onChange={(on) => void change({ is_on: on })}
                />
              </>
            )}
            <div className="grid evening-choices">
              <Field
                label={tr("When it comes")}
                help={tr("Best after you close, when the drawer is counted.")}
              >
                <select
                  value={mine.send_at}
                  disabled={busy}
                  onChange={(event) => void change({ send_at: Number(event.target.value) })}
                >
                  {data.times.map((time) => (
                    <option key={time} value={time}>
                      {sayTime(time)}
                    </option>
                  ))}
                </select>
              </Field>
              <Field label={tr("Its language")}>
                <select
                  value={mine.language}
                  disabled={busy}
                  onChange={(event) =>
                    void change({ language: event.target.value === "am" ? "am" : "en" })
                  }
                >
                  {LANGUAGES.map((language) => (
                    <option key={language.code} value={language.code} lang={language.code}>
                      {language.name}
                    </option>
                  ))}
                </select>
              </Field>
            </div>
            <button type="button" className="link danger-link" disabled={busy} onClick={disconnect}>
              {tr("Disconnect Telegram")}
            </button>
          </>
        )}
      </section>

      {others.length > 0 && (
        <section className="card">
          <div className="card-title">{tr("Who else gets it")}</div>
          <ul className="evening-others">
            {others.map((other) => (
              <li key={other.id}>
                <span>
                  <strong>{other.name}</strong>
                  <span className="muted">
                    {[
                      other.chat_name && other.chat_name !== other.name ? other.chat_name : null,
                      other.is_on ? sayTime(other.send_at) : tr("Stopped"),
                    ]
                      .filter(Boolean)
                      .join(" · ")}
                  </span>
                </span>
                <button
                  type="button"
                  className="secondary"
                  disabled={busy}
                  onClick={() => stop(other)}
                >
                  {tr("Stop")}
                </button>
              </li>
            ))}
          </ul>
        </section>
      )}

      <p className="evening-guide">
        <GuideLink topic="evening-message" />
      </p>

      {isConnecting && (
        <ConnectTelegram
          before={data}
          onConnected={connected}
          onClose={() => setIsConnecting(false)}
        />
      )}
    </div>
  );
}
