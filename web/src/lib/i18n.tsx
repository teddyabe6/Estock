"use client";

/**
 * The web speaks English or Amharic (አማርኛ), as the phone does.
 *
 * The English in the code is the key: tr("Sign in") is ይግቡ in Amharic and
 * "Sign in" in English, and anything not yet translated falls back to the
 * English rather than to a blank or a key.
 *
 * Where one English word is two in Amharic, a "|context" after it tells them
 * apart — tr("Change|money") is መልስ, the money handed back, where
 * tr("Change") is ይቀይሩ, the button — and English shows only the word.
 *
 * tr() reads the language when it is called, so it belongs inside a
 * component or a function, never in a constant at the top of a module: that
 * is worked out once, before anybody has chosen a language.
 * `scripts/check-amharic.mjs` fails on one.
 */

import {
  createContext,
  Fragment,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from "react";

import { amharic } from "./am";
import { LANGUAGE_COOKIE, LANGUAGE_PARAM, isLanguage, type Language } from "./language";

export { LANGUAGES, type Language } from "./language";

const STORAGE_KEY = "estock.language.v1";

let current: Language = "en";

/** The language the web speaks right now. */
export function currentLanguage(): Language {
  return current;
}

type Args = Record<string, string | number | null | undefined>;

/**
 * [english] in the web's language, with each `{name}` filled from [args].
 *
 *     tr("Search stock")
 *     tr("Added {name}.", { name: customer.name })
 */
export function tr(english: string, args?: Args): string {
  const bar = english.indexOf("|");
  const plain = bar === -1 ? english : english.slice(0, bar);
  const text = current === "am" ? (amharic[english] ?? plain) : plain;
  if (!args) return text;
  // In one pass, so a value with braces in it — a customer who typed
  // "{count}" into their name — is never filled in again.
  return text.replace(/\{(\w+)\}/g, (whole, name: string) => {
    if (!(name in args)) return whole;
    const value = args[name];
    return value === null || value === undefined ? "" : String(value);
  });
}

/**
 * tr() for a sentence with more than words in it — a link, a name in bold.
 * Each `{name}` is replaced by what [parts] gives for it, wherever the
 * language puts it: Amharic often puts the verb, and so the link, last.
 *
 *     trRich("{shop} has no stock recorded yet.", { shop: <strong>{name}</strong> })
 */
export function trRich(english: string, parts: Record<string, ReactNode>): ReactNode {
  return tr(english)
    .split(/(\{\w+\})/)
    .filter((piece) => piece !== "")
    .map((piece, index) => {
      const name = /^\{(\w+)\}$/.exec(piece)?.[1];
      return name !== undefined && name in parts ? (
        <Fragment key={index}>{parts[name]}</Fragment>
      ) : (
        piece
      );
    });
}

/**
 * English to be translated where it is shown rather than where it is written:
 * a label in a list set up at the top of a module, which is worked out before
 * anybody has chosen a language. The list keeps the English and the page
 * shows tr(item.label); this marks the words, so the check finds them.
 */
export function english<T extends string>(text: T): T {
  return text;
}

/** A list whose labels were marked with english(), with them in the web's language. */
export function translated<T extends { label: string }>(options: ReadonlyArray<T>): T[] {
  return options.map((option) => ({ ...option, label: tr(option.label) }) as T);
}

/** A count and its noun: "1 item", "3 items". Amharic says them its own way. */
export function countOf(count: number, one: string, many: string): string {
  return count === 1 ? tr(one, { count }) : tr(many, { count });
}

type LanguageState = {
  language: Language;
  setLanguage: (language: Language) => void;
};

const LanguageContext = createContext<LanguageState>({
  language: "en",
  setLanguage: () => undefined,
});

function remember(language: Language) {
  try {
    window.localStorage.setItem(STORAGE_KEY, language);
  } catch {
    // Storage switched off: the cookie still carries the choice.
  }
  document.cookie = `${LANGUAGE_COOKIE}=${language}; path=/; max-age=31536000; samesite=lax`;
}

/** Whether somebody chose a language on this computer, whichever it was. */
export function hasChosenLanguage(): boolean {
  if (document.cookie.split("; ").some((one) => one.startsWith(`${LANGUAGE_COOKIE}=`))) return true;
  try {
    return isLanguage(window.localStorage.getItem(STORAGE_KEY));
  } catch {
    return false;
  }
}

/** The language this page's own address asks for, if it asks for one. */
function askedInAddress(): Language | null {
  const asked = new URLSearchParams(window.location.search).get(LANGUAGE_PARAM);
  return isLanguage(asked) ? asked : null;
}

export function LanguageProvider({
  initial,
  children,
}: {
  /** What the server read from the cookie, or from the browser's own language. */
  initial: Language;
  children: ReactNode;
}) {
  const [language, setState] = useState<Language>(initial);
  // Before anything under it is drawn, so every tr() below answers in it.
  current = language;

  const setLanguage = useCallback((next: Language) => {
    current = next;
    remember(next);
    if (askedInAddress()) {
      // The address says one language and the reader has just chosen the
      // other: it follows, or reading the page again would undo the choice,
      // and whoever they pass it to would get the wrong one.
      const here = new URL(window.location.href);
      here.searchParams.set(LANGUAGE_PARAM, next);
      window.history.replaceState(null, "", here);
    }
    setState(next);
  }, []);

  // A choice made on this computer that the cookie no longer carries.
  useEffect(() => {
    // A link that names a language wins over what was chosen before.
    const asked = askedInAddress();
    if (asked) {
      if (asked === initial) remember(asked);
      else setLanguage(asked);
      return;
    }
    let saved: string | null = null;
    try {
      saved = window.localStorage.getItem(STORAGE_KEY);
    } catch {
      saved = null;
    }
    if (isLanguage(saved) && saved !== initial) setLanguage(saved);
  }, [initial, setLanguage]);

  useEffect(() => {
    document.documentElement.lang = language;
  }, [language]);

  const value = useMemo(() => ({ language, setLanguage }), [language, setLanguage]);
  return (
    <LanguageContext.Provider value={value}>
      {/* A new language draws everything again, as the phone does, so
          nothing on the screen is left in the one before. */}
      <Fragment key={language}>{children}</Fragment>
    </LanguageContext.Provider>
  );
}

export function useLanguage(): LanguageState {
  return useContext(LanguageContext);
}
