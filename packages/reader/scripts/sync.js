#!/usr/bin/env node
// Copies the reader's shared rules into every client.
//
//   node packages/reader/scripts/sync.js          write all outputs
//   node packages/reader/scripts/sync.js --check  exit 1 if any output is stale (CI)
//
// Outputs
//   packages/reader/src/fold-table.js             the accent table
//   neuropal-expo-app/src/reader-core/*.js        verbatim copies
//   neuropal-platform/src/lib/reader-core/*.js    same
//   neuropal-backend/src/vendor/reader/*.js       same (ESM; loaded with import())
//   neuropal-flutter/lib/reader/core/fold_table.g.dart
//   neuropal-ios/Packages/NeuroPalCore/Sources/NPReading/FoldTable.swift
//   packages/reader/page/{frame-source.js,native.html}   the reading page, built
//   neuropal-platform/src/lib/reader-core/page/*.js      …mounted by the web app
//   neuropal-expo-app/src/reader-core/page.js, neuropal-flutter/assets/reader/page.html,
//   neuropal-ios/…/NPReader/Resources/reader/page.html   …loaded by the phone apps
//   …/reader/{math.js,math.css,font-*.css}        KaTeX and the reading fonts
//   packages/reader/fixtures/cases.json           what the ports are checked
//   neuropal-flutter/test/fixtures/reader_cases.json                    against
//   neuropal-ios/Packages/NeuroPalCore/Tests/NPReadingTests/Fixtures/cases.json
//   …text-cases.json (reader_text_cases.json)     the same for src/text.js
//   …place-cases.json (reader_place_cases.json)   for src/place.js
//   …epub-cases.json (reader_epub_cases.json)     and for src/epub-words.js
import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

import { foldGroups, foldTableSource } from "./fold-table.mjs";

const pkg = join(dirname(fileURLToPath(import.meta.url)), "..");
const repo = join(pkg, "..", "..");
const CHECK = process.argv.includes("--check");
const HEADER = "// GENERATED from packages/reader/src: do not edit here.\n// Change packages/reader, then run: node packages/reader/scripts/sync.js\n";
const stale = [];

function out(path, content, root) {
  if (root && !existsSync(join(repo, root))) return;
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

out("packages/reader/src/fold-table.js", foldTableSource());

const src = join(pkg, "src");
for (const [target, root] of [
  ["neuropal-expo-app/src/reader-core", "neuropal-expo-app"],
  ["neuropal-platform/src/lib/reader-core", "neuropal-platform"],
  ["neuropal-backend/src/vendor/reader", "neuropal-backend"],
]) {
  for (const f of readdirSync(src).filter((n) => n.endsWith(".js"))) out(`${target}/${f}`, HEADER + readFileSync(join(src, f), "utf8"), root);
}

// ---- the page (packages/reader/page): one reading surface for every app ----
const page = (f) => readFileSync(join(pkg, "page", f), "utf8");
const runtime = page("frame.js");
if (/<\/script/i.test(runtime)) throw new Error("page/frame.js must not contain a closing script tag");
const frameSource = `// GENERATED from packages/reader/page/frame.js: do not edit.\n// Run: node packages/reader/scripts/sync.js\n\n/** For an app's content policy: script-src 'sha256-…' */\nexport const FRAME_HASH = "sha256-${createHash("sha256").update(runtime).digest("base64")}";\nexport const FRAME_SOURCE = ${JSON.stringify(runtime)};\n`;
out("packages/reader/page/frame-source.js", frameSource);
for (const f of ["host.js", "chapter.js", "frame-source.js"]) {
  const code = f === "frame-source.js" ? frameSource : HEADER + page(f).replaceAll('"../src/index.js"', '"../index.js"');
  out(`neuropal-platform/src/lib/reader-core/page/${f}`, code, "neuropal-platform");
}
// The phone apps load it as a page of its own.
const { nativePage } = await import("./native-page.mjs");
const native = nativePage({ core: readFileSync(join(src, "index.js"), "utf8"), fold: foldTableSource(), chapter: page("chapter.js"), frameSource, host: page("host.js"), bridge: page("native.js") });
out("packages/reader/page/native.html", native);
out("neuropal-expo-app/src/reader-core/page.js", `// GENERATED from packages/reader/page: do not edit here.\n// Run: node packages/reader/scripts/sync.js\nexport const READER_PAGE_HTML = ${JSON.stringify(native).replace(/\u2028/g, "\\u2028").replace(/\u2029/g, "\\u2029")};\n`, "neuropal-expo-app");
out("neuropal-flutter/assets/reader/page.html", native, "neuropal-flutter");
out("neuropal-ios/Packages/NeuroPalUI/Sources/NPReader/Resources/reader/page.html", native, "neuropal-ios");
// KaTeX and the reading fonts, each one self-contained file (scripts/assets.mjs).
const asset = (f) => readFileSync(join(pkg, "assets", f), "utf8");
const assets = readdirSync(join(pkg, "assets"));
for (const f of assets) {
  out(`neuropal-platform/public/reader/${f}`, asset(f), "neuropal-platform");
  if (f.endsWith(".md")) continue;
  out(`neuropal-flutter/assets/reader/${f}`, asset(f), "neuropal-flutter");
  out(`neuropal-ios/Packages/NeuroPalUI/Sources/NPReader/Resources/reader/${f}`, asset(f), "neuropal-ios");
}
// Expo keeps them as modules, so each is only read when it is used.
const note = "// GENERATED from packages/reader/assets: do not edit here.\n// Run: node packages/reader/scripts/sync.js\n";
out("neuropal-expo-app/src/reader-core/assets/math.js", `${note}export const MATH_KIT = ${JSON.stringify({ script: asset("math.js"), css: asset("math.css") })};\n`, "neuropal-expo-app");
for (const f of assets.filter((n) => n.startsWith("font-"))) {
  out(`neuropal-expo-app/src/reader-core/assets/${f.replace(".css", ".js")}`, `${note}export const FONT_CSS = ${JSON.stringify(asset(f))};\n`, "neuropal-expo-app");
}
out(
  "neuropal-backend/src/vendor/reader/package.json",
  `${JSON.stringify({ name: "@neuropal/reader-vendored", private: true, type: "module", main: "index.js" }, null, 2)}\n`,
  "neuropal-backend",
);

const groups = Object.entries(foldGroups());
out(
  "neuropal-flutter/lib/reader/core/fold_table.g.dart",
  `// GENERATED from packages/reader: do not edit.\n// Run: node packages/reader/scripts/sync.js\n\n/// Plain letters → the accented letters and ligatures that read as them.\nconst Map<String, String> kFoldGroups = {\n${groups.map(([k, v]) => `  '${k}': '${v}',`).join("\n")}\n};\n`,
  "neuropal-flutter",
);
out(
  "neuropal-ios/Packages/NeuroPalCore/Sources/NPReading/FoldTable.swift",
  `// GENERATED from packages/reader: do not edit.\n// Run: node packages/reader/scripts/sync.js\n\n/// Plain letters → the accented letters and ligatures that read as them.\nlet foldGroups: [(String, String)] = [\n${groups.map(([k, v]) => `    ("${k}", "${v}"),`).join("\n")}\n]\n`,
  "neuropal-ios",
);

// After the table is on disk: the cases use it.
const { buildCases } = await import("./cases.mjs");
const cases = `${JSON.stringify(buildCases(), null, 1)}\n`;
out("packages/reader/fixtures/cases.json", cases);
out("neuropal-flutter/test/fixtures/reader_cases.json", cases, "neuropal-flutter");
out("neuropal-ios/Packages/NeuroPalCore/Tests/NPReadingTests/Fixtures/cases.json", cases, "neuropal-ios");
const { buildTextCases } = await import("./text-cases.mjs");
const textCases = `${JSON.stringify(buildTextCases())}\n`;
out("packages/reader/fixtures/text-cases.json", textCases);
out("neuropal-flutter/test/fixtures/reader_text_cases.json", textCases, "neuropal-flutter");
out("neuropal-ios/Packages/NeuroPalCore/Tests/NPReadingTests/Fixtures/text-cases.json", textCases, "neuropal-ios");
const { buildPlaceCases } = await import("./place-cases.mjs");
const placeCases = `${JSON.stringify(buildPlaceCases())}\n`;
out("packages/reader/fixtures/place-cases.json", placeCases);
out("neuropal-flutter/test/fixtures/reader_place_cases.json", placeCases, "neuropal-flutter");
out("neuropal-ios/Packages/NeuroPalCore/Tests/NPReadingTests/Fixtures/place-cases.json", placeCases, "neuropal-ios");
const { buildEpubCases } = await import("./epub-cases.mjs");
const epubCases = `${JSON.stringify(buildEpubCases(), null, 1)}\n`;
out("packages/reader/fixtures/epub-cases.json", epubCases);
out("neuropal-flutter/test/fixtures/reader_epub_cases.json", epubCases, "neuropal-flutter");
out("neuropal-ios/Packages/NeuroPalCore/Tests/NPReadingTests/Fixtures/epub-cases.json", epubCases, "neuropal-ios");

if (CHECK && stale.length) {
  console.error(`Stale generated reader files (run node packages/reader/scripts/sync.js):\n  ${stale.join("\n  ")}`);
  process.exit(1);
}
console.log(CHECK ? "reader: all generated files up to date" : "reader: sync done");
