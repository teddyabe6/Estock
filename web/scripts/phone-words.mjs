/**
 * The phone app's words, English to Amharic, read from its own dictionary
 * (mobile/lib/l10n/am.dart).  The guide names the phone's buttons, so its
 * check and the script that takes its pictures both need them.
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..");
export const PHONE_WORDS = path.join(root, "mobile", "lib", "l10n", "am.dart");

const LITERAL = String.raw`(?:'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")`;

/** What a Dart string literal says, its quotes and escapes taken off. */
function said(literal) {
  return literal.slice(1, -1).replace(/\\(.)/g, (_, c) => (c === "n" ? "\n" : c));
}

/** Every entry of the dictionary, as a Map: "Sign in" → "ይግቡ". */
export function phoneWords() {
  const source = fs
    .readFileSync(PHONE_WORDS, "utf8")
    .split("\n")
    .filter((line) => !line.trimStart().startsWith("//"))
    .join("\n");
  const words = new Map();
  const entry = new RegExp(String.raw`(${LITERAL})\s*:\s*((?:${LITERAL}\s*)+)`, "g");
  for (const match of source.matchAll(entry)) {
    // Dart joins strings written side by side: a long line is two of them.
    const value = [...match[2].matchAll(new RegExp(LITERAL, "g"))].map((part) => said(part[0])).join("");
    words.set(said(match[1]), value);
  }
  return words;
}
