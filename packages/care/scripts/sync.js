#!/usr/bin/env node
// Writes every app's copy of the crisis check from src/index.js.
//   node packages/care/scripts/sync.js [--check]
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

import { HELP_LINES, HERE, OWN, QUOTE_AFTER, QUOTE_BEFORE, REPLY, SCRIPTS, SENTENCES, TOPIC } from "../src/index.js";

const repo = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "..");
const CHECK = process.argv.includes("--check");
const stale = [];
function out(path, content, root) {
  if (!existsSync(join(repo, root))) return;
  const abs = join(repo, path);
  const prev = existsSync(abs) ? readFileSync(abs, "utf8") : null;
  if (prev === content) return;
  if (CHECK) {
    stale.push(path);
    return;
  }
  mkdirSync(dirname(abs), { recursive: true });
  writeFileSync(abs, content);
  console.log(`wrote ${path}`);
}

const about = (c) => `${c} GENERATED from packages/care: do not edit here.
${c} Run: node packages/care/scripts/sync.js
${c}
${c} Pal's safety net, run BEFORE anything a person wrote is sent anywhere. A
${c} match is answered on the spot with the reply, the help lines and the calming
${c} steps; it never reaches a model. A safety net, not a clinical test.
${c}   looksLikeCrisis     Talk, Break it down: anything about it
${c}   looksLikeOwnCrisis  Ask, search, Visualizer: only when it is about the
${c}                       person, so a question about a paper is still answered
`;
const reply = (how) => REPLY.replace("{here}", HERE[how]);
const re = (s, flags = "i") => `/${s.replace(/\//g, "\\/")}/${flags}`;
const lines = (indent) => HELP_LINES.map((h) => `${indent}${JSON.stringify(h)},`).join("\n");

const js = ({ how, ts = false }) => `const OWN =
  ${re(OWN)};
const TOPIC = ${re(TOPIC)};
const SCRIPTS =
  ${re(SCRIPTS)};

// Any run of white space is one space, and curly apostrophes are straight, so
// "kill  myself" or a pasted non-breaking space can't slip past.
const normalize = (text${ts ? ": string" : ""}) => String(text || "").replace(/\\s+/g, " ").trim().replace(/[’‘ʼ]/g, "'");

// A question about a passage carries the passage: somebody else's words.
const ownWords = (text${ts ? ": string" : ""}) => String(text || "").replace(${re(QUOTE_BEFORE, "")}, "").replace(${re(QUOTE_AFTER, "")}, "");
`;
const body = ({ how, ts = false }) => {
  const t = ts ? ": string" : "";
  const b = ts ? ": boolean" : "";
  return `
export function looksLikeCrisis(text${t})${b} {
  const t = normalize(text);
  return OWN.test(t) || TOPIC.test(t) || SCRIPTS.test(t);
}

export function looksLikeOwnCrisis(text${t})${b} {
  const t = normalize(ownWords(text));
  return OWN.test(t) || SCRIPTS.test(t);
}

export const CRISIS_REPLY =
  ${JSON.stringify(reply(how))};

${
    ts
      ? ""
      : `/** Shown with the reply and on the calming steps, each with a button that calls. */
export const HELP_LINES = [
${lines("  ")}
];
`
  }`;
};

out("neuropal-expo-app/src/services/crisis.js", `${about("//")}${js({ how: "tap" })}${body({ how: "tap" })}`, "neuropal-expo-app");
out("neuropal-platform/src/lib/neuropal/crisis.ts", `${about("//")}${js({ how: "click", ts: true })}${body({ how: "click", ts: true })}`, "neuropal-platform");
out(
  "neuropal-backend/src/services/crisis.js",
  `${about("//")}${js({ how: "tap" })}${body({ how: "tap" }).replace(/\n\/\*\* Shown with[\s\S]*$/, "").replace(/^export /gm, "")}
module.exports = { looksLikeCrisis, looksLikeOwnCrisis, CRISIS_REPLY };
`,
  "neuropal-backend",
);

// ---- Dart ----
const raw = (s) => {
  if (/["\n]/.test(s)) throw new Error('a pattern contains " : pick another way to quote it in Dart');
  return `r"${s}"`;
};
const dq = (s) => `'${s.replace(/\\/g, "\\\\").replace(/'/g, "\\'").replace(/\$/g, "\\$")}'`;
out(
  "neuropal-flutter/lib/pal/crisis.dart",
  `${about("//").replace("looksLikeOwnCrisis  Ask, search, Visualizer:", "looksLikeOwnCrisis  Ask, search:")}
/// First-person wishes and plans (Latin script).
const String kCrisisOwnPattern =
    ${raw(OWN)};

/// The words themselves.
const String kCrisisTopicPattern =
    ${raw(TOPIC)};

/// The same in scripts where \`\\b\` can't work.
const String kCrisisScriptsPattern =
    ${raw(SCRIPTS)};

final RegExp _own = RegExp(kCrisisOwnPattern, caseSensitive: false);
final RegExp _topic = RegExp(kCrisisTopicPattern, caseSensitive: false);
final RegExp _scripts = RegExp(kCrisisScriptsPattern, caseSensitive: false);
final RegExp _quoteBefore = RegExp(${raw(QUOTE_BEFORE)});
final RegExp _quoteAfter = RegExp(${raw(QUOTE_AFTER)});
final RegExp _whitespace = RegExp(r'\\s+');
final RegExp _curlyApostrophes = RegExp('[\\u2019\\u2018\\u02bc]');

/// The text every check sees: runs of white space become one space, the ends
/// are trimmed (by hand: Dart's trim() also removes U+0085, JavaScript's
/// doesn't), curly apostrophes become straight ones.
String normalizeForCrisis(String text) {
  var s = text.replaceAll(_whitespace, ' ');
  if (s.startsWith(' ')) s = s.substring(1);
  if (s.endsWith(' ')) s = s.substring(0, s.length - 1);
  return s.replaceAll(_curlyApostrophes, "'");
}

/// True when [text] sounds like a crisis: don't send it anywhere.
bool looksLikeCrisis(String text) {
  final t = normalizeForCrisis(text);
  return _own.hasMatch(t) || _topic.hasMatch(t) || _scripts.hasMatch(t);
}

/// True when [text] is about the person's own life. A question about a passage
/// carries the passage: somebody else's words, which don't count.
bool looksLikeOwnCrisis(String text) {
  final t = normalizeForCrisis(
    text.replaceFirst(_quoteBefore, '').replaceFirst(_quoteAfter, ''),
  );
  return _own.hasMatch(t) || _scripts.hasMatch(t);
}

const String kCrisisReply =
    ${dq(reply("tap"))};
`,
  "neuropal-flutter",
);

// ---- Swift ----
const hash = (s) => {
  if (s.includes('"#')) throw new Error("a pattern contains \"# : use more hashes in Swift");
  return `#"${s}"#`;
};
out(
  "neuropal-ios/Packages/NeuroPalCore/Sources/NPDay/CrisisPattern.swift",
  `${about("//")}
// JavaScript source, case-insensitive. JSRegex.icuPattern turns it into ICU
// with the same meaning (\\b, \\w, \\d and \\s keep their JavaScript sets).
extension PalLogic {
    /// Talk, Break it down: anything about it.
    public static let crisisPatternSource = ${hash(`${OWN}|${TOPIC}|${SCRIPTS}`)}
    /// Ask, search: only when it is about the person.
    public static let crisisOwnPatternSource = ${hash(`${OWN}|${SCRIPTS}`)}
    /// A question about a passage carries the passage, before it or after it.
    static let quoteBeforePattern = ${hash(QUOTE_BEFORE)}
    static let quoteAfterPattern = ${hash(QUOTE_AFTER)}
}
`,
  "neuropal-ios",
);

// ---- the sentences every port is tested with ----
const sentences = `${JSON.stringify({ generatedFrom: "packages/care", ...SENTENCES }, null, 1)}\n`;
out("neuropal-flutter/test/fixtures/crisis_sentences.json", sentences, "neuropal-flutter");
out("neuropal-ios/Packages/NeuroPalCore/Tests/NPDayTests/Fixtures/crisis-sentences.json", sentences, "neuropal-ios");
out("neuropal-backend/test/fixtures/crisis-sentences.json", sentences, "neuropal-backend");

if (CHECK && stale.length) {
  console.error(`Stale copies of the crisis check (run node packages/care/scripts/sync.js):\n  ${stale.join("\n  ")}`);
  process.exit(1);
}
console.log(CHECK ? "care: all copies up to date" : "care: sync done");
