"use client";

/**
 * Leads somebody to press START at Suqe's bot on Telegram, and notices when
 * they have (docs/evening-message.md).
 *
 * The page never talks to Telegram. It shows a link, the same as a scan code
 * and a number, and asks the server until one of them was used.
 */

import { useCallback, useEffect, useRef, useState } from "react";

import { NavIcon } from "@/components/NavIcons";
import { ScanCode } from "@/components/ScanCode";
import { Alert, Box } from "@/components/ui";
import { api, type ConnectCode, type EveningMessage } from "@/lib/api";
import { tr } from "@/lib/i18n";
import { describeError } from "@/lib/session";

/** How often to ask whether START was pressed. Coming back to the page asks at once. */
const EVERY = 3000;

export function ConnectTelegram({
  before,
  onConnected,
  onClose,
}: {
  before: EveningMessage;
  onConnected: (now: EveningMessage) => void;
  onClose: () => void;
}) {
  const [code, setCode] = useState<ConnectCode | null>(null);
  const [isTooOld, setIsTooOld] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [now, setNow] = useState<EveningMessage | null>(null);
  /** At a computer, where most have Telegram on their phone and not here. */
  const [isDesk, setIsDesk] = useState(false);
  const [showsOther, setShowsOther] = useState(false);
  const [isCopied, setIsCopied] = useState(false);
  // Only the last number asked for counts.
  const asked = useRef(0);
  const was = before.mine.linked_at;

  useEffect(() => {
    setIsDesk(window.matchMedia?.("(hover: hover) and (pointer: fine)").matches ?? false);
  }, []);

  const begin = useCallback(async () => {
    const mine = ++asked.current;
    setCode(null);
    setIsTooOld(false);
    setIsCopied(false);
    setError(null);
    try {
      const answer = await api.connectCode();
      if (mine === asked.current) setCode(answer);
    } catch (problem) {
      if (mine === asked.current) setError(describeError(problem));
    }
  }, []);

  // Asked once the box stays: each number makes the one before it useless, so
  // two asked for at once could show the one that no longer works.
  useEffect(() => {
    const timer = setTimeout(begin, 0);
    return () => clearTimeout(timer);
  }, [begin]);

  useEffect(() => {
    if (!code || now) return;
    let gone = false;
    let timer: ReturnType<typeof setTimeout> | undefined;
    async function look() {
      clearTimeout(timer);
      try {
        const answer = await api.eveningMessage();
        if (gone) return;
        if (answer.mine.is_connected && answer.mine.linked_at !== was) {
          setNow(answer);
          onConnected(answer);
          return;
        }
      } catch {
        // Asked again in a moment.
      }
      if (!gone) timer = setTimeout(look, EVERY);
    }
    const back = () => {
      if (document.visibilityState === "visible") void look();
    };
    timer = setTimeout(look, EVERY);
    document.addEventListener("visibilitychange", back);
    const end = setTimeout(() => {
      setCode(null);
      setIsTooOld(true);
    }, code.minutes * 60_000);
    return () => {
      gone = true;
      clearTimeout(timer);
      clearTimeout(end);
      document.removeEventListener("visibilitychange", back);
    };
  }, [code, now, was, onConnected]);

  if (now) {
    return (
      <Box title={tr("Connect Telegram")} onClose={onClose}>
        <div className="money-wait-in">
          <svg viewBox="0 0 24 24" width="64" height="64" aria-hidden="true">
            <circle cx="12" cy="12" r="11" fill="currentColor" opacity="0.14" />
            <path
              d="m7 12.4 3.3 3.3L17 9"
              fill="none"
              stroke="currentColor"
              strokeWidth="2.2"
              strokeLinecap="round"
              strokeLinejoin="round"
            />
          </svg>
          <strong role="status">{tr("Telegram is connected")}</strong>
          <span>
            {[
              now.mine.chat_name ? tr("It goes to {name}.", { name: now.mine.chat_name }) : null,
              tr("The first message is there already."),
            ]
              .filter(Boolean)
              .join(" ")}
          </span>
          <button type="button" onClick={onClose}>
            {tr("Got it")}
          </button>
        </div>
      </Box>
    );
  }

  const here = code && (
    <a className="btn connect-open" href={code.link} target="_blank" rel="noreferrer">
      <NavIcon name="send" />
      <span>{tr("Open Telegram")}</span>
    </a>
  );
  const waiting = (
    <p className="connect-waiting muted" role="status">
      <span className="spinner" aria-hidden="true" />
      {tr("Waiting for you to press START…")}
    </p>
  );
  const byCamera = code && (
    <ScanCode rows={code.scan} label={tr("Connect Telegram")} />
  );
  const byNumber = code && (
    <>
      <p className="connect-says">
        {tr("Or send this number to @{bot} on Telegram:", { bot: code.username })}
      </p>
      <div className="connect-number">
        <strong>{code.code.replace(/(\d{4})(?=\d)/g, "$1 ")}</strong>
        <button
          type="button"
          className="secondary"
          onClick={() => {
            navigator.clipboard?.writeText(code.code).then(
              () => setIsCopied(true),
              () => setIsCopied(false),
            );
          }}
        >
          {isCopied ? tr("Copied") : tr("Copy")}
        </button>
      </div>
    </>
  );

  return (
    <Box title={tr("Connect Telegram")} onClose={onClose}>
      {error && (
        <>
          <Alert>{error}</Alert>
          <button type="button" className="secondary" onClick={() => void begin()}>
            {tr("Try again")}
          </button>
        </>
      )}
      {!error && !code && !isTooOld && <p className="muted">{tr("Loading…")}</p>}
      {isTooOld && (
        <>
          <p>{tr("This took too long, so the number no longer works.")}</p>
          <button type="button" onClick={() => void begin()}>
            {tr("Begin again")}
          </button>
        </>
      )}
      {code && isDesk && (
        <>
          <p className="connect-says" style={{ marginTop: 0 }}>
            {tr("Point your phone's camera at this, then press START there.")}
          </p>
          {byCamera}
          {waiting}
          {byNumber}
          <p className="connect-here">
            {tr("Is Telegram on this computer?")}{" "}
            <a href={code.link} target="_blank" rel="noreferrer">
              {tr("Open Telegram")}
            </a>
          </p>
        </>
      )}
      {code && !isDesk && (
        <>
          <ol className="steps">
            <li>{tr("Tap the button below. Telegram opens.")}</li>
            <li>{tr("Press START there, at the bottom.")}</li>
            <li>{tr("Come back here.")}</li>
          </ol>
          {here}
          {waiting}
          {showsOther ? (
            <>
              <p className="connect-says">
                {tr("Point that phone's camera at this, then press START there.")}
              </p>
              {byCamera}
              {byNumber}
            </>
          ) : (
            <button type="button" className="link connect-other" onClick={() => setShowsOther(true)}>
              {tr("Is Telegram on another phone?")}
            </button>
          )}
        </>
      )}
    </Box>
  );
}
