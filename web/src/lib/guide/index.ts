/**
 * The guide as a whole: its groups in reading order, a topic by its address,
 * and what a search finds. The words themselves are in the files beside this
 * one; types.ts says how they are written.
 */

import type { Language } from "@/lib/language";

import { account } from "./account";
import { credit } from "./credit";
import { goods } from "./goods";
import { money } from "./money";
import { online } from "./online";
import { questions } from "./questions";
import { selling } from "./selling";
import shots from "./shots.json";
import { start } from "./start";
import { team } from "./team";
import type { Group, Question, Text, Topic, Who } from "./types";

export { questions };
export { ROLE_JOBS, ROLE_NAMES, type Role } from "./team";
export type { Group, Line, Part, Question, Text, Topic, Who } from "./types";

export const groups: Group[] = [
  { title: { en: "Start here", am: "ለመጀመር" }, topics: start },
  { title: { en: "Goods and stock", am: "ዕቃና ክምችት" }, topics: goods },
  { title: { en: "Selling", am: "ሽያጭ" }, topics: selling },
  { title: { en: "Credit", am: "ዱቤ" }, topics: credit },
  { title: { en: "Money", am: "ገንዘብ" }, topics: money },
  { title: { en: "Online shop and proformas", am: "ኦንላይን ሱቅና ፕሮፎርማ" }, topics: online },
  { title: { en: "Workers, branches and your shop", am: "ሰራተኞች፣ ቅርንጫፎችና ሱቅዎ" }, topics: team },
  { title: { en: "Your plan and your account", am: "ጥቅልና መለያ" }, topics: account },
];

/** Every topic, in reading order: "next" on one leads to the one after. */
export const topics: Topic[] = groups.flatMap((group) => group.topics);

/** The address of the page of questions, which is not a topic of its own. */
export const QUESTIONS = "questions";

export function topicAt(slug: string): Topic | undefined {
  return topics.find((topic) => topic.slug === slug);
}

export const WHO: Record<Who, Text> = {
  everyone: { en: "For everyone in the shop", am: "በሱቁ ላሉ ሁሉ" },
  sells: { en: "For the owner, managers and salespeople", am: "ለባለቤት፣ ለስራ አስኪያጅና ለሻጭ" },
  stock: { en: "For the owner, managers and stock keepers", am: "ለባለቤት፣ ለስራ አስኪያጅና ለዕቃ ጠባቂ" },
  manager: { en: "For the owner and managers", am: "ለባለቤትና ለስራ አስኪያጅ" },
  owner: { en: "For the owner", am: "ለባለቤቱ" },
};

type Shot = { src: string; width: number; height: number };

/**
 * A picture in the reader's language. The end of its address changes with
 * what is in it, so a browser may keep it for good and still never show an
 * old one (next.config.mjs says so).
 */
export function shot(name: string, language: Language): Shot | null {
  const sizes = (shots as unknown as Record<string, Partial<Record<Language, [number, number, string]>>>)[name];
  const found = sizes?.[language];
  if (!found) return null;
  const [width, height, mark] = found;
  return { src: `/guide-shots/${language}/${name}.webp?v=${mark}`, width, height };
}

/** Text with its marks taken off: for a search, a title or a preview. */
export function plain(text: string): string {
  return text.replace(/\[\[(.+?)\]\]/g, "$1").replace(/\(\((?:.+?)\|(.+?)\)\)/g, "$1");
}

/**
 * What is typed, made the same however it is spelled. Amharic has letters
 * that sound alike and are swapped freely (ሰ and ሠ, ሀ and ሐ and ኀ, አ and ዐ,
 * ጸ and ፀ), so each family is read as its first.
 */
export function folded(text: string): string {
  const families: Array<[number, number, number]> = [
    // [from, to, how many of its vowels to move]
    [0x1210, 0x1200, 7], // ሐ → ሀ
    [0x1280, 0x1200, 7], // ኀ → ሀ
    [0x1220, 0x1230, 8], // ሠ → ሰ
    [0x12d0, 0x12a0, 7], // ዐ → አ
    [0x1340, 0x1338, 7], // ፀ → ጸ
  ];
  let out = "";
  for (const letter of text.toLowerCase()) {
    const code = letter.codePointAt(0) ?? 0;
    const family = families.find(([from, , count]) => code >= from && code < from + count);
    const moved = family ? family[1] + (code - family[0]) : code;
    // ሃ and ሀ, ኣ and አ are one sound too.
    out += moved === 0x1203 ? "\u1200" : moved === 0x12a3 ? "\u12a0" : String.fromCodePoint(moved);
  }
  return out;
}

/**
 * [text], already folded, by its consonants alone. An Amharic letter is a
 * consonant with its vowel, eight to a consonant, and it is mostly the vowels
 * that change as a word is used: ስልክ, ስልኬ and ስልኩ are one word here.
 */
function consonants(text: string): string {
  return text.replace(/[\u1200-\u1357]/g, (letter) => String.fromCodePoint((letter.codePointAt(0) ?? 0) & ~7));
}

/** Something to look in: its words as they are, and by their consonants. */
type Words = { exact: string; loose: string };

function lookIn(...texts: Array<string | undefined>): Words {
  const exact = folded(texts.filter(Boolean).join(" "));
  return { exact, loose: consonants(exact) };
}

type Match = (word: string, text: Words) => boolean;

const asTyped: Match = (word, text) => text.exact.includes(word);

/** The same word used another way: "my phone" for "phone", "returns" for "return". */
const nearly: Match = (word, text) => {
  if (asTyped(word, text)) return true;
  if (/[a-z]/.test(word)) return word.length > 4 && text.exact.includes(word.slice(0, -1));
  return (
    (word.length > 2 && (text.loose.includes(consonants(word)) || text.exact.includes(word.slice(0, -1)))) ||
    // A letter put on the front ("of", "in", "I"), or a longer ending.
    (word.length > 3 && (text.loose.includes(consonants(word.slice(1))) || text.loose.includes(consonants(word.slice(0, -1)))))
  );
};

function both(text: Text | undefined): string {
  return text ? `${plain(text.en)} ${plain(text.am)}` : "";
}

type Entry<T> = { item: T; title: Words; other: Words; rest: Words };

/** Worked out once, the first time somebody searches. */
let entries: { topics: Entry<Topic>[]; questions: Entry<Question>[] } | null = null;

function index() {
  entries ??= {
    topics: topics.map((topic) => ({
      item: topic,
      title: lookIn(both(topic.title)),
      other: lookIn(topic.words, both(topic.lead)),
      rest: lookIn(
        ...topic.parts.flatMap((part) =>
          [part.title, part.intro, ...(part.steps ?? []), ...(part.points ?? []), part.tip, part.careful].map(both),
        ),
        ...(topic.computer ?? []).map(both),
      ),
    })),
    questions: questions.map((question) => ({
      item: question,
      title: lookIn(both(question.ask)),
      other: lookIn(),
      rest: lookIn(...question.answer.map(both)),
    })),
  };
  return entries;
}

/** Best first: a word in the title counts for most, then one in the lead. */
function ranked<T>(list: Entry<T>[], words: string[], match: Match, every: boolean): T[] {
  return list
    .map((entry) => {
      const scores = words.map((word) =>
        match(word, entry.title) ? 10 : match(word, entry.other) ? 5 : match(word, entry.rest) ? 1 : 0,
      );
      const total = scores.reduce<number>((sum, score) => sum + score, 0);
      return { item: entry.item, score: every && scores.includes(0) ? 0 : total };
    })
    .filter((found) => found.score > 0)
    .sort((a, b) => b.score - a.score)
    .map((found) => found.item);
}

type Found = { topics: Topic[]; questions: Question[] };

/**
 * The topics and questions about what was typed, in either language — a
 * reader of Amharic may well type "telebirr". First those that hold every
 * word of it, or nearly; if nothing does, the few that hold the most of it,
 * since somebody who is stuck is better off with a near answer than with none.
 */
export function search(typed: string): Found {
  const words = folded(typed).split(/[\s,.;:?!፣።፤፦]+/).filter(Boolean);
  const all = index();
  const close = <T>(list: Entry<T>[]) => {
    const found = ranked(list, words, asTyped, true);
    return found.length ? found : ranked(list, words, nearly, true);
  };
  const found = { topics: close(all.topics), questions: close(all.questions) };
  if (found.topics.length + found.questions.length > 0) return found;
  return {
    topics: ranked(all.topics, words, nearly, false).slice(0, 4),
    questions: ranked(all.questions, words, nearly, false).slice(0, 3),
  };
}
