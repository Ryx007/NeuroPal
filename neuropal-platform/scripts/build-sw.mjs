#!/usr/bin/env node
// After `next build`: writes out/app/sw.js, the service worker with the list
// of this build's files. The version is a hash of their contents, so a build
// that changes nothing is no new version.
import { createHash } from "node:crypto";
import { readdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const out = resolve(process.argv[2] || join(here, "..", "out"));
const base = (process.env.NEXT_PUBLIC_BASE_PATH || "").replace(/\/+$/, "");

const all = readdirSync(out, { recursive: true, withFileTypes: true })
  .filter((f) => f.isFile())
  .map((f) => relative(out, join(f.parentPath, f.name)).split(sep).join("/"))
  .sort();

const page = (f) => /^app\/(?:.*\/)?index\.html$/.test(f);
const isShell = (f) =>
  page(f) ||
  /^app\/.*\.txt$/.test(f) || // what the router fetches to change page
  /^_next\/static\/.*\.(?:js|css)$/.test(f) ||
  /^icons\/.*\.png$|^icon\.svg$|^manifest\.webmanifest$/.test(f);
const isLater = (f) => /^_next\/static\/.*\.(?:woff2?|svg)$|^reader\/.*\.(?:js|css)$/.test(f);
const address = (f) => `${base}/${page(f) ? f.replace(/index\.html$/, "") : f}`;

const shell = all.filter(isShell);
const later = all.filter(isLater);
const missing = ["app/index.html", "app/calm/index.html", "app/read/index.html"].filter((f) => !shell.includes(f));
if (missing.length) {
  console.error(`build-sw: ${missing.join(", ")} not in ${out}`);
  process.exit(1);
}

const source = readFileSync(join(here, "sw.js"), "utf8");
const hash = createHash("sha256").update(source);
for (const f of [...shell, ...later]) hash.update(f).update(readFileSync(join(out, f)));
const version = hash.digest("hex").slice(0, 16);

const build = { base, version, shell: shell.map(address), later: later.map(address) };
writeFileSync(join(out, "app", "sw.js"), `const BUILD = ${JSON.stringify(build)};\n${source}`);
console.log(`service worker ${version}: ${shell.length} files at once, ${later.length} later`);
