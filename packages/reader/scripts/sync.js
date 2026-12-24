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
//   packages/reader/fixtures/cases.json           what the ports are checked
//   neuropal-flutter/test/fixtures/reader_cases.json                    against
//   neuropal-ios/Packages/NeuroPalCore/Tests/NPReadingTests/Fixtures/cases.json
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

if (CHECK && stale.length) {
  console.error(`Stale generated reader files (run node packages/reader/scripts/sync.js):\n  ${stale.join("\n  ")}`);
  process.exit(1);
}
console.log(CHECK ? "reader: all generated files up to date" : "reader: sync done");
