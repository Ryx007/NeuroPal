// GENERATED from packages/tokens/src — do not edit here.
// Change packages/tokens, then run: node packages/tokens/scripts/sync.js
// Covers for documents that have none (notes, plain text, a book without a
// picture): the title on a coloured jacket under an interference pattern. All
// of it follows from the title, so a document looks the same on every device
// and two documents look different.
//
// Drawn in a box of 200 × 300: circles and lines in the ink colour at 0.55,
// clipped to the upper part (COVER_ART_HEIGHT); the title and the author below
// it in the skin's display and body faces, in the full ink colour.
export const COVER_WIDTH = 200;
export const COVER_HEIGHT = 300;
export const COVER_ART_HEIGHT = 158;

// Background and ink of each jacket; every pair reads at 7:1 or better.
export const COVER_JACKETS = [
  { name: "Ink blue", background: "#17263F", ink: "#F3E9D2" },
  { name: "Brick", background: "#752B20", ink: "#FBEBDD" },
  { name: "Bottle green", background: "#1E3B32", ink: "#EAF3E4" },
  { name: "Ochre", background: "#E0B04A", ink: "#2A1E07" },
  { name: "Bone", background: "#EFE7D6", ink: "#3A2A1A" },
  { name: "Plum", background: "#45243F", ink: "#F8E4EE" },
  { name: "Slate", background: "#38444E", ink: "#F1F4F5" },
  { name: "Sky", background: "#BFD5E2", ink: "#13283A" },
];

/** FNV-1a over the UTF-16 code units of the title, lower case, spaces made single. */
export function titleHash(title) {
  const s = String(title ?? "").replace(/\s+/g, " ").trim().toLowerCase();
  let h = 0x811c9dc5;
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h >>> 0;
}

const r1 = (n) => Math.round(n * 10) / 10;

/**
 * @returns {{ jacket: number, background: string, ink: string,
 *   circles: [cx:number, cy:number, r:number, width:number][],
 *   lines: { width: number, points: number[] }[] }}   points: x, y, x, y, …
 */
export function coverFor(title) {
  const h = titleHash(title);
  const jacket = h % COVER_JACKETS.length;
  const kind = (h >>> 3) % 4;
  const a = ((h >>> 5) & 255) / 255; // three numbers from 0 to 1
  const b = ((h >>> 13) & 255) / 255;
  const c = ((h >>> 21) & 255) / 255;
  const circles = [];
  const lines = [];
  const W = COVER_WIDTH;
  const H = COVER_ART_HEIGHT;
  if (kind === 0) {
    // two sources, side by side
    const step = 8 + 5 * a;
    const y = H * (0.25 + 0.5 * b);
    const apart = 26 + 60 * c;
    for (const x of [W / 2 - apart / 2, W / 2 + apart / 2]) for (let r = step; r < 190; r += step) circles.push([r1(x), r1(y), r1(r), 1.4]);
  } else if (kind === 1) {
    // two slits: bright and dark fringes under the envelope of one slit
    const n = 9 + 2 * Math.floor(5 * a);
    const gap = W / n;
    for (let i = 0; i < n; i++) {
      const u = ((i + 0.5) / n - 0.5) * (2.2 + 1.6 * b) * Math.PI;
      const envelope = Math.abs(u) < 1e-9 ? 1 : (Math.sin(u) / u) ** 2;
      const width = Math.max(0.6, gap * 0.78 * Math.sqrt(envelope));
      const x = r1((i + 0.5) * gap);
      lines.push({ width: r1(width), points: [x, 0, x, H] });
    }
  } else if (kind === 2) {
    // standing waves
    const rows = 7 + Math.floor(5 * a);
    const nodes = 2 + Math.floor(4 * b);
    for (let k = 0; k < rows; k++) {
      const y0 = ((k + 0.5) * H) / rows;
      const height = (H / rows) * (0.3 + 0.6 * c) * Math.cos((k / Math.max(1, rows - 1)) * Math.PI);
      const points = [];
      for (let i = 0; i <= 40; i++) points.push(r1((i * W) / 40), r1(y0 + height * Math.sin((i / 40) * nodes * Math.PI)));
      lines.push({ width: 1.6, points });
    }
  } else {
    // two gratings, turned against each other
    const step = 7 + 5 * a;
    const angle = 0.05 + 0.16 * b;
    for (const turn of [angle, -angle]) {
      const dx = Math.tan(turn) * H;
      for (let x = -40; x < W + 40; x += step) lines.push({ width: 1.3, points: [r1(x - dx / 2), 0, r1(x + dx / 2), H] });
    }
  }
  const { background, ink } = COVER_JACKETS[jacket];
  return { jacket, background, ink, circles, lines };
}
