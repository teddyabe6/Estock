#!/usr/bin/env node
/**
 * Does the guide still say what the app says?
 *
 * A guide is only as good as its last mistake: a button renamed in the app
 * and not here sends somebody looking for a word that is on no screen. So
 * this reads the guide (src/lib/guide) beside the app itself, and fails when
 *
 *   - a [[button]] is not one the phone app has — or, in an "on a computer"
 *     note, one the web has — or the Amharic names a different button from
 *     the English;
 *   - a topic a line, a "read next", a question, the phone app or a page of
 *     the website links to is not there;
 *   - a picture is missing in either language, or is there and never shown;
 *   - the table of who may do what no longer matches the server's roles;
 *   - a sentence is missing in one language, or too long to read at a counter.
 *
 *     npm run check:guide
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

import ts from "typescript";

import { phoneWords } from "./phone-words.mjs";

const web = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const root = path.dirname(web);
const guide = path.join(web, "src", "lib", "guide");
const pictures = path.join(web, "public", "guide-shots");
const LANGUAGES = ["en", "am"];

/** The longest an Amharic sentence may be: a button's name counts as one word. */
const LONGEST = 13;
const FORMAL = /ሰርቨር|ኦዲት|በመዝገቡ ላይ|ማስፈንጠሪያ|ማጣቀሻ|ምድብ|ያዘምኑ/;

const problems = [];

/** One of the guide's files, as the plain data it is. */
async function read(name) {
  const source = fs.readFileSync(path.join(guide, `${name}.ts`), "utf8");
  const { outputText } = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 },
  });
  return import(`data:text/javascript;base64,${Buffer.from(outputText).toString("base64")}`);
}

/** The web's own words, from src/lib/am.ts. */
function webWords() {
  const file = path.join(web, "src", "lib", "am.ts");
  const parsed = ts.createSourceFile(file, fs.readFileSync(file, "utf8"), ts.ScriptTarget.Latest, true);
  const words = new Map();
  const visit = (node) => {
    if (ts.isPropertyAssignment(node) && ts.isStringLiteralLike(node.initializer)) {
      words.set(ts.isStringLiteralLike(node.name) ? node.name.text : node.name.getText(parsed), node.initializer.text);
    }
    ts.forEachChild(node, visit);
  };
  visit(parsed);
  return words;
}

/**
 * What each English label can be in Amharic. One word can be two — "Change"
 * is ይቀይሩ on a button and መልስ for money, told apart by what is after a bar —
 * and a button that ends in a figure ("Complete sale · 450.00") is named in
 * the guide by the words before it.
 */
function labels(...dictionaries) {
  const said = new Map();
  const add = (english, amharic) => {
    if (!said.has(english)) said.set(english, new Set());
    said.get(english).add(amharic);
  };
  for (const words of dictionaries) {
    for (const [key, amharic] of words) {
      const english = key.split("|")[0];
      add(english, amharic);
      if (english.includes(" · ")) add(english.split(" · ")[0], amharic.split(" · ")[0]);
    }
  }
  return said;
}

const phone = labels(phoneWords());
const both = labels(phoneWords(), webWords());

const buttons = (text) => [...text.matchAll(/\[\[(.+?)\]\]/g)].map((m) => m[1]);
const links = (text) => [...text.matchAll(/\(\((.+?)\|(.+?)\)\)/g)].map((m) => m[1]);

/** Every English button matched to a different Amharic one, or the first that cannot be. */
function unmatched(english, amharic, said) {
  if (!english.length) return null;
  const [first, ...rest] = english;
  for (const [index, other] of amharic.entries()) {
    if (!said.get(first)?.has(other)) continue;
    if (unmatched(rest, amharic.filter((_, i) => i !== index), said) === null) return null;
  }
  return first;
}

function checkText(text, where, said, slugs) {
  for (const language of LANGUAGES) {
    if (!text[language]?.trim()) problems.push(`${where}: nothing in ${language}`);
  }
  if (!text.en || !text.am) return;
  const english = buttons(text.en);
  const amharic = buttons(text.am);
  for (const label of english) {
    if (!said.has(label)) problems.push(`${where}: no button says "${label}"`);
  }
  if (english.length !== amharic.length) {
    problems.push(`${where}: names ${english.length} button(s) in English and ${amharic.length} in Amharic: ${text.am}`);
  } else {
    const label = unmatched(english, amharic, said);
    if (label !== null && said.has(label)) {
      problems.push(`${where}: "${label}" is ${[...said.get(label)].join(" or ")} in the app, not here: ${text.am}`);
    }
  }
  if (links(text.en).join() !== links(text.am).join()) problems.push(`${where}: the two languages link to different topics`);
  for (const slug of links(text.en)) {
    if (!slugs.has(slug)) problems.push(`${where}: links to "${slug}", which is not a topic`);
  }
  if (text.en.includes("{site}") !== text.am.includes("{site}")) problems.push(`${where}: only one language gives {site}`);
  if (FORMAL.test(text.am)) problems.push(`${where}: how it works, not what to do: ${text.am}`);
  const words = text.am.replace(/\[\[.+?\]\]/g, "X").replace(/\(\(.+?\|(.+?)\)\)/g, "$1");
  for (const sentence of words.split(/[።?!]/)) {
    const count = sentence.trim().split(/\s+/).filter((word) => /[\p{L}\p{N}]/u.test(word)).length;
    if (count > LONGEST) problems.push(`${where}: a sentence of ${count} words: ${sentence.trim()}`);
  }
}

// ---------------------------------------------------------------------------

const files = ["start", "goods", "selling", "credit", "money", "online", "team", "account"];
const modules = Object.fromEntries(await Promise.all(files.map(async (name) => [name, await read(name)])));
const topics = files.flatMap((name) => modules[name][name]);
const { questions } = await read("questions");
const slugs = new Set(topics.map((topic) => topic.slug));
const shown = new Set();

if (slugs.size !== topics.length) problems.push("two topics have one address");
for (const taken of ["all", "questions"]) {
  if (slugs.has(taken)) problems.push(`"${taken}" is a page of its own, not a topic's address`);
}

for (const topic of topics) {
  checkText(topic.title, `${topic.slug} title`, phone, slugs);
  checkText(topic.lead, `${topic.slug} lead`, phone, slugs);
  for (const [n, part] of topic.parts.entries()) {
    const where = `${topic.slug} part ${n + 1}`;
    for (const key of ["title", "intro", "tip", "careful"]) {
      if (part[key]) checkText(part[key], `${where} ${key}`, phone, slugs);
    }
    for (const kind of ["steps", "points"]) {
      for (const [i, line] of (part[kind] ?? []).entries()) {
        checkText(line, `${where}, ${kind} ${i + 1}`, phone, slugs);
        if (line.shot) shown.add(line.shot);
      }
    }
  }
  for (const [n, text] of (topic.computer ?? []).entries()) checkText(text, `${topic.slug} computer ${n + 1}`, both, slugs);
  if (!topic.next.length) problems.push(`${topic.slug}: leads nowhere`);
  for (const next of topic.next) {
    if (!slugs.has(next) || next === topic.slug) problems.push(`${topic.slug}: "${next}" is no topic to read next`);
  }
}
for (const [n, question] of questions.entries()) {
  checkText(question.ask, `question ${n + 1}`, phone, slugs);
  for (const answer of question.answer) checkText(answer, `answer ${n + 1}`, phone, slugs);
  if (question.topic && !slugs.has(question.topic)) problems.push(`question ${n + 1}: "${question.topic}" is no topic`);
}

// The pictures: there in both languages, listed at the size they are, and used.
const listed = JSON.parse(fs.readFileSync(path.join(guide, "shots.json"), "utf8"));
for (const name of shown) {
  for (const language of LANGUAGES) {
    if (!listed[name]?.[language] || !fs.existsSync(path.join(pictures, language, `${name}.webp`))) {
      problems.push(`picture "${name}" is missing in ${language}: run scripts/guide/shots.js`);
    }
  }
}
for (const name of Object.keys(listed)) if (!shown.has(name)) problems.push(`shots.json lists "${name}", which no step shows`);
for (const language of LANGUAGES) {
  const folder = path.join(pictures, language);
  for (const file of fs.existsSync(folder) ? fs.readdirSync(folder) : []) {
    if (!shown.has(file.replace(/\.webp$/, ""))) problems.push(`guide-shots/${language}/${file} is shown nowhere`);
  }
}

// The topics the phone app opens by itself, from its short help.
const dart = fs.readFileSync(path.join(root, "mobile", "lib", "widgets", "common.dart"), "utf8");
const opened = [...(/const guideTopics = [^{]*\{([^}]*)\}/.exec(dart)?.[1] ?? "").matchAll(/HelpTopic\.\w+: '([^']+)'/g)].map((m) => m[1]);
if (!opened.length) problems.push("common.dart: guideTopics was not found");
for (const slug of opened) if (!slugs.has(slug)) problems.push(`the phone's short help opens "${slug}", which is not a topic`);
// And those a screen of it links to: GuideLink(topic: 'payment-check').
const screens = path.join(root, "mobile", "lib", "screens");
for (const file of fs.readdirSync(screens).filter((name) => name.endsWith(".dart"))) {
  const source = fs.readFileSync(path.join(screens, file), "utf8");
  for (const [, slug] of source.matchAll(/GuideLink\([\s\S]{0,160}?topic: '([^']+)'/g)) {
    if (!slugs.has(slug)) problems.push(`${file} opens "${slug}", which is not a topic`);
  }
}

// The website's own pages: <GuideLink topic="evening-message" />.
const pages = path.join(web, "src");
for (const file of fs.readdirSync(pages, { recursive: true }).filter((name) => name.endsWith(".tsx"))) {
  const source = fs.readFileSync(path.join(pages, file), "utf8");
  for (const [, slug] of source.matchAll(/<GuideLink[^>]*? topic="([^"]+)"/g)) {
    if (!slugs.has(slug)) problems.push(`${file} opens "${slug}", which is not a topic`);
  }
}

// Who may do what, against the roles the server gives.
const python = fs.readFileSync(path.join(root, "backend", "app", "core", "permissions.py"), "utf8");
const named = Object.fromEntries([...python.matchAll(/^ {4}([A-Z_]+) = "([a-z_]+:[a-z_]+)"$/gm)].map((m) => [m[1], m[2]]));
const allowed = { owner: new Set(Object.values(named)) };
for (const role of ["manager", "salesperson", "stock_user"]) {
  const block = new RegExp(`_${role.toUpperCase()}_PERMISSIONS: [^{]*\\{([^}]*)\\}`).exec(python)?.[1] ?? "";
  allowed[role] = new Set([...block.matchAll(/^\s*Permission\.([A-Z_]+),/gm)].map((m) => named[m[1]]));
  if (!allowed[role].size) problems.push(`permissions.py: no permissions were found for ${role}`);
}
const { ROLE_JOBS, ROLE_NAMES } = modules.team;
for (const [role, name] of Object.entries(ROLE_NAMES)) checkText(name, `role ${role}`, phone, slugs);
for (const job of ROLE_JOBS) {
  checkText(job, `"${job.en}"`, phone, slugs);
  for (const need of job.needs) if (!allowed.owner.has(need)) problems.push(`"${job.en}": the server knows no "${need}"`);
  for (const role of Object.keys(ROLE_NAMES)) {
    const may = job.needs.every((need) => allowed[role].has(need));
    if (may !== job.roles.includes(role)) {
      problems.push(`"${job.en}": the server ${may ? "lets" : "does not let"} a ${role} do it, and the table says otherwise`);
    }
  }
}

if (problems.length) {
  process.stderr.write(`${problems.join("\n")}\n\n${problems.length} problem(s) with the guide.\n`);
  process.exit(1);
}
process.stdout.write(
  `Guide: ${topics.length} topics, ${questions.length} questions and ${shown.size} pictures in each language, all as the app says.\n`,
);
