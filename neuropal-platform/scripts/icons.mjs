#!/usr/bin/env node
// The app's icons for home screens, drawn from src/app/icon.svg:
//   node scripts/icons.mjs        (only after that file changed)
// Maskable: the picture in the middle 80 %, its ground to the very edge.
import { mkdirSync, readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
// (sharp comes with Next)
const sharp = createRequire(createRequire(join(root, "package.json")).resolve("next/package.json"))("sharp");
const svg = readFileSync(join(root, "src/app/icon.svg"), "utf8");
const [, ground] = /<rect[^>]*fill="(#[0-9A-Fa-f]{6})"/.exec(svg);
const out = join(root, "public/icons");
mkdirSync(out, { recursive: true });

const draw = (source, size, name) => sharp(Buffer.from(source), { density: (72 * size) / 64 }).resize(size, size).png().toFile(join(out, name));
const inner = svg.replace(/^[\s\S]*?<svg[^>]*>|<\/svg>\s*$/g, "");
const full = (scale) =>
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><rect width="64" height="64" fill="${ground}"/><g transform="translate(${32 - 32 * scale} ${32 - 32 * scale}) scale(${scale})">${inner}</g></svg>`;

await draw(svg, 192, "icon-192.png");
await draw(svg, 512, "icon-512.png");
await draw(full(0.8), 512, "maskable-512.png");
await draw(full(1), 180, "apple-touch-icon.png"); // iOS rounds the corners itself
console.log(`icons written to ${out}`);
