#!/usr/bin/env node
// The web server for the exported site: this file, csp.mjs beside it, Node 22
// and nothing else. It only reads, so a read-only file system is fine.
//   node serve.mjs [site folder]        default: out
//   HOST, PORT                          default: 127.0.0.1, 4321
//   NP_API_ORIGIN                       the API's address, for the content policy
//   NEXT_PUBLIC_BASE_PATH               the sub-path the site was built for
import { createHash } from "node:crypto";
import { existsSync, readFileSync, statSync } from "node:fs";
import { createServer } from "node:http";
import { extname, join, normalize, resolve, sep } from "node:path";
import { brotliCompressSync, constants, gzipSync } from "node:zlib";

import { contentPolicy } from "./csp.mjs";

const root = resolve(process.argv[2] || "out");
const port = Number(process.env.PORT || 4321);
const host = process.env.HOST || "127.0.0.1";
const basePath = (process.env.NEXT_PUBLIC_BASE_PATH || "").replace(/\/+$/, "");

const TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".txt": "text/plain; charset=utf-8",
  ".md": "text/plain; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".ico": "image/x-icon",
  ".webp": "image/webp",
  ".woff2": "font/woff2",
  ".woff": "font/woff",
  ".ttf": "font/ttf",
  ".map": "application/json; charset=utf-8",
  ".webmanifest": "application/manifest+json",
};
const PACKS = /^(?:text\/|application\/(?:json|manifest)|image\/svg)/;

const HEADERS = {
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "no-referrer",
  "Content-Security-Policy": contentPolicy(process.env.NP_API_ORIGIN || "", { header: true }),
};

if (!existsSync(root)) {
  console.error(`Nothing to serve: ${root} does not exist. Run "npm run build" first.`);
  process.exit(1);
}

/** How long a browser may keep a file without asking. */
function cacheFor(path) {
  if (path.startsWith("/_next/static/")) return "public, max-age=31536000, immutable"; // its name changes with its content
  if (/\.(?:html|txt|webmanifest)$/.test(path) || path.endsWith("/sw.js")) return "no-cache";
  return "public, max-age=86400, must-revalidate"; // reader/*, icons
}

// The whole site is a few megabytes: a file is read and packed once.
const files = new Map();
function load(abs) {
  const { mtimeMs, size } = statSync(abs);
  const have = files.get(abs);
  if (have && have.mtimeMs === mtimeMs && have.size === size) return have;
  const body = readFileSync(abs);
  const type = TYPES[extname(abs)] || "application/octet-stream";
  const file = { mtimeMs, size, type, body, etag: `"${createHash("sha256").update(body).digest("base64url").slice(0, 22)}"`, packed: {} };
  files.set(abs, file);
  return file;
}

function pack(file, accepts) {
  if (file.body.length < 1000 || !PACKS.test(file.type)) return null;
  const how = /\bbr\b/.test(accepts) ? "br" : /\bgzip\b/.test(accepts) ? "gzip" : null;
  if (!how) return null;
  file.packed[how] ??= how === "br" ? brotliCompressSync(file.body, { params: { [constants.BROTLI_PARAM_QUALITY]: 6 } }) : gzipSync(file.body);
  return { how, body: file.packed[how] };
}

function send(req, res, status, abs) {
  const file = load(abs);
  const headers = {
    ...HEADERS,
    "Content-Type": file.type,
    "Cache-Control": status === 200 ? cacheFor(abs.slice(root.length).split(sep).join("/")) : "no-cache",
    ETag: file.etag,
    Vary: "Accept-Encoding",
  };
  if (status === 200 && (req.headers["if-none-match"] || "").split(/\s*,\s*/).some((t) => t.replace(/^W\//, "") === file.etag)) {
    res.writeHead(304, headers).end();
    return;
  }
  const packed = pack(file, String(req.headers["accept-encoding"] || ""));
  const body = packed ? packed.body : file.body;
  res.writeHead(status, { ...headers, "Content-Length": body.length, ...(packed ? { "Content-Encoding": packed.how } : {}) });
  res.end(req.method === "HEAD" ? undefined : body);
}

/** @returns {{ file?: string, folder?: true }} */
function look(abs) {
  try {
    const st = statSync(abs);
    return st.isDirectory() ? { folder: true } : st.isFile() ? { file: abs } : {};
  } catch {
    return {};
  }
}

const server = createServer((req, res) => {
  const say = (status, words, headers = {}) => res.writeHead(status, { ...HEADERS, "Content-Type": "text/plain; charset=utf-8", ...headers }).end(words);
  if (req.method !== "GET" && req.method !== "HEAD") return say(405, "Method not allowed", { Allow: "GET, HEAD" });
  let pathname;
  let search;
  try {
    ({ pathname, search } = new URL(req.url || "/", "http://localhost"));
    pathname = decodeURIComponent(pathname);
  } catch {
    return say(400, "Bad request");
  }
  if (pathname.includes("\0")) return say(400, "Bad request");
  if (basePath) {
    if (pathname === basePath) pathname = "/";
    else if (pathname.startsWith(`${basePath}/`)) pathname = pathname.slice(basePath.length);
  }
  const abs = normalize(join(root, pathname));
  if (abs !== root && !abs.startsWith(root + sep)) return say(403, "Forbidden");
  const at = look(abs);
  if (at.folder) {
    // (one leading slash only: "//host" would lead to another site)
    if (!pathname.endsWith("/")) return say(301, "", { Location: `${basePath}/${pathname.replace(/^\/+/, "").split("/").map(encodeURIComponent).join("/")}/${search}` });
    const index = look(join(abs, "index.html"));
    if (index.file) return send(req, res, 200, index.file);
  } else if (at.file) return send(req, res, 200, at.file);
  else if (look(`${abs}.html`).file) return send(req, res, 200, `${abs}.html`);
  const notFound = look(join(root, "404.html"));
  return notFound.file ? send(req, res, 404, notFound.file) : say(404, "Not found");
});
server.listen(port, host, () => console.log(`Serving ${root} at http://${host}:${port}${basePath}/`));
// A container stops with SIGTERM: at once, not after ten seconds.
for (const signal of ["SIGTERM", "SIGINT"]) process.on(signal, () => (server.closeAllConnections(), server.close(() => process.exit(0))));
