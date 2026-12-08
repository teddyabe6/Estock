#!/usr/bin/env node
/**
 * The web's Amharic, checked the way the phone's test/l10n_test.dart checks
 * the phone's:
 *
 *   - every English the code hands to tr(), trRich(), countOf() or english()
 *     has an Amharic line in src/lib/am.ts, and am.ts holds nothing the code
 *     no longer asks for;
 *   - each line keeps every {placeholder} of its English, and is not empty;
 *   - every Amharic sentence is at most twelve words, read at a counter by
 *     somebody with grade-10 schooling, and says what to do in everyday
 *     words rather than how the app works inside (no ሰርቨር, no ኦዲት);
 *   - no tr() sits at the top of a module, where it would be worked out
 *     once, before anybody has chosen a language.
 *
 * The operator console (src/app/admin) is for the platform's own staff and
 * stays in English.
 *
 *     node scripts/check-amharic.mjs           check, and fail on a problem
 *     node scripts/check-amharic.mjs --missing  print what still needs Amharic, as JSON
 *     node scripts/check-amharic.mjs --keys     print every English asked for and where, as JSON
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

import ts from "typescript";

const web = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const src = path.join(web, "src");
const ENGLISH_ONLY = [/^app\/admin\//, /^components\/AdminShell\.tsx$/, /^lib\/admin\.ts$/, /^lib\/adminSession\.tsx$/];
const CALLS = new Set(["tr", "trRich", "english", "countOf"]);
const FORMAL = /ሰርቨር|ኦዲት|በመዝገቡ ላይ|ማስፈንጠሪያ|ማጣቀሻ|ምድብ|ያዘምኑ/;

function sourceFiles(dir) {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) return sourceFiles(full);
    return /\.(ts|tsx)$/.test(entry.name) ? [full] : [];
  });
}

const parse = (file) =>
  ts.createSourceFile(file, fs.readFileSync(file, "utf8"), ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);

const isText = (node) => node && (ts.isStringLiteral(node) || ts.isNoSubstitutionTemplateLiteral(node));

function insideFunction(node) {
  for (let parent = node.parent; parent; parent = parent.parent) {
    if (ts.isFunctionLike(parent) || ts.isClassStaticBlockDeclaration?.(parent)) return true;
  }
  return false;
}

/** Every English the code asks to translate, with where it was first asked. */
const asked = new Map();
const problems = [];
for (const file of sourceFiles(src)) {
  const relative = path.relative(src, file).split(path.sep).join("/");
  if (ENGLISH_ONLY.some((pattern) => pattern.test(relative))) continue;
  if (relative === "lib/am.ts") continue;
  const sf = parse(file);
  const where = (node) => `${relative}:${sf.getLineAndCharacterOfPosition(node.getStart(sf)).line + 1}`;
  const visit = (node) => {
    if (ts.isCallExpression(node) && ts.isIdentifier(node.expression) && CALLS.has(node.expression.text)) {
      const name = node.expression.text;
      const texts = name === "countOf" ? node.arguments.slice(1, 3) : node.arguments.slice(0, 1);
      for (const text of texts) {
        if (isText(text) && !asked.has(text.text)) asked.set(text.text, where(text));
      }
      if (name !== "english" && !insideFunction(node)) {
        problems.push(`${where(node)}: ${name}() at the top of a module is worked out before a language is chosen`);
      }
    }
    ts.forEachChild(node, visit);
  };
  visit(sf);
}

/** am.ts, read as the object literal it is. */
const amharic = new Map();
{
  const file = path.join(src, "lib", "am.ts");
  const sf = parse(file);
  const visit = (node) => {
    if (ts.isPropertyAssignment(node) && isText(node.initializer)) {
      const key = ts.isStringLiteral(node.name) ? node.name.text : node.name.getText(sf);
      if (amharic.has(key)) problems.push(`am.ts: "${key}" is there twice`);
      amharic.set(key, node.initializer.text);
    }
    ts.forEachChild(node, visit);
  };
  visit(sf);
}

/** Print and stop, once the output has all gone out: a pipe takes it a piece at a time. */
function printAndStop(value) {
  process.stdout.write(JSON.stringify(value, null, 1) + "\n", () => process.exit(0));
}

if (process.argv.includes("--keys")) {
  printAndStop([...asked]);
} else if (process.argv.includes("--missing")) {
  printAndStop(Object.fromEntries([...asked].filter(([english]) => !amharic.has(english))));
} else {
  check();
}

function check() {
  const placeholders = (text) => [...text.matchAll(/\{(\w+)\}/g)].map((m) => m[1]).sort().join(",");

  for (const [english, where] of asked) {
    if (!amharic.has(english)) problems.push(`${where}: no Amharic for "${english}"`);
  }
  for (const [english, value] of amharic) {
    if (!asked.has(english)) problems.push(`am.ts: "${english}" is not used anywhere`);
    if (!value.trim()) problems.push(`am.ts: "${english}" is empty`);
    if (placeholders(english) !== placeholders(value)) {
      problems.push(`am.ts: "${english}" loses or adds a placeholder: "${value}"`);
    }
    const plain = value.replace(/\{\w+\}/g, "X");
    for (const sentence of plain.split(/[።?!]/)) {
      const words = sentence.trim().split(/\s+/).filter(Boolean);
      if (words.length > 12) problems.push(`am.ts: a sentence of ${words.length} words: "${value}"`);
    }
    if (FORMAL.test(value)) problems.push(`am.ts: how it works, not what to do: "${value}"`);
  }

  if (problems.length) {
    process.stderr.write(problems.join("\n") + `\n\n${problems.length} problem(s) with the Amharic.\n`);
    process.exit(1);
  }
  process.stdout.write(`Amharic: ${asked.size} lines, all translated and checked.\n`);
}
