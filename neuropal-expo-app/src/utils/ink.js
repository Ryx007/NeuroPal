// Handwriting as numbers: a stroke is { points: [[x, y], …], color, width } on a
// page whose left edge is 0. Pure, tested in scripts/notes.test.mjs.

/** The stroke as an SVG path: a smooth line through the middles of its points. */
export function strokePath(points) {
  if (!points.length) return "";
  const [x0, y0] = points[0];
  if (points.length === 1) return `M ${x0} ${y0} L ${x0 + 0.1} ${y0 + 0.1}`; // a dot
  let d = `M ${x0} ${y0}`;
  for (let i = 1; i < points.length - 1; i += 1) {
    const [x1, y1] = points[i];
    const [x2, y2] = points[i + 1];
    d += ` Q ${x1} ${y1} ${(x1 + x2) / 2} ${(y1 + y2) / 2}`;
  }
  const last = points[points.length - 1];
  return `${d} L ${last[0]} ${last[1]}`;
}

// Strokes never change once written, so what is worked out about one stays true.
const remembered = (work) => {
  const known = new WeakMap();
  return (stroke) => {
    if (!known.has(stroke)) known.set(stroke, work(stroke));
    return known.get(stroke);
  };
};

export const pathOf = remembered((stroke) => strokePath(stroke.points));

/** The box around a stroke, its thickness included. */
export const boundsOf = remembered(({ points, width = 1 }) => {
  let [left, top, right, bottom] = [Infinity, Infinity, -Infinity, -Infinity];
  for (const [x, y] of points) {
    left = Math.min(left, x);
    right = Math.max(right, x);
    top = Math.min(top, y);
    bottom = Math.max(bottom, y);
  }
  const half = width / 2;
  return { left: left - half, top: top - half, right: right + half, bottom: bottom + half };
});

/** Does the eraser at (x, y) touch the stroke, also between two far points? */
export function touches(stroke, x, y, reach) {
  const box = boundsOf(stroke);
  if (x < box.left - reach || x > box.right + reach || y < box.top - reach || y > box.bottom + reach) return false;
  const { points } = stroke;
  const far = reach + (stroke.width || 1) / 2;
  if (points.length === 1) return Math.hypot(points[0][0] - x, points[0][1] - y) <= far;
  for (let i = 1; i < points.length; i += 1) {
    const [ax, ay] = points[i - 1];
    const [bx, by] = points[i];
    const [dx, dy] = [bx - ax, by - ay];
    const long = dx * dx + dy * dy;
    const t = long ? Math.max(0, Math.min(1, ((x - ax) * dx + (y - ay) * dy) / long)) : 0;
    if (Math.hypot(ax + t * dx - x, ay + t * dy - y) <= far) return true;
  }
  return false;
}

/** The strokes of each `tile` units of the page, from the top. */
export function tilesOf(strokes, tile) {
  const tiles = new Map();
  for (const stroke of strokes) {
    if (!stroke.points?.length) continue;
    const { top, bottom } = boundsOf(stroke);
    for (let i = Math.max(0, Math.floor(top / tile)); i <= Math.floor(bottom / tile); i += 1) {
      if (!tiles.has(i)) tiles.set(i, []);
      tiles.get(i).push(stroke);
    }
  }
  return tiles;
}

/** The part of the page that a small picture shows: { left, top, side }. */
export function closeUp(strokes) {
  const boxes = strokes.filter((s) => s.points?.length).map(boundsOf);
  if (!boxes.length) return { left: 0, top: 0, side: 240 };
  const left = Math.min(...boxes.map((b) => b.left)) - 12;
  const top = Math.min(...boxes.map((b) => b.top)) - 12;
  const wide = Math.max(...boxes.map((b) => b.right)) + 12 - left;
  return { left, top, side: Math.max(160, wide) };
}

/** A note of any age as one page of text boxes and strokes. */
export function pageOf(note) {
  if (note.kind !== "typed") return { blocks: note.blocks || [], strokes: note.strokes || [] };
  const content = note.contentMarkdown || "";
  return { blocks: content.trim() ? [{ id: "b-migrated", type: "text", x: 16, y: 16, w: -1, content }] : [], strokes: note.strokes || [] };
}

const MARGIN = 16;

/** How far what is on the page reaches: { right, bottom }. `heights`: the measured text boxes. */
export function reachOf({ blocks, strokes }, heights = {}) {
  let right = 0;
  let bottom = 0;
  for (const b of blocks) {
    bottom = Math.max(bottom, b.y + (heights[b.id] || 24));
    right = Math.max(right, b.w === -1 ? b.x + 120 : b.x + b.w);
  }
  for (const s of strokes) {
    if (!s.points?.length) continue;
    const box = boundsOf(s);
    right = Math.max(right, box.right - (s.width || 1) / 2);
    bottom = Math.max(bottom, box.bottom);
  }
  return { right: Math.ceil(right), bottom: Math.ceil(bottom) };
}

/** A box without a width of its own reaches to the margin, at a readable width. */
export const boxWidth = (block, pageWidth) => (block.w === -1 ? Math.max(120, Math.min(640, pageWidth - block.x - MARGIN)) : block.w);

/** What a note without a title is called. */
export function nameOf(note) {
  if (note.title?.trim()) return note.title.trim();
  const lines = [...pageOf(note).blocks].sort((a, b) => a.y - b.y).flatMap((b) => String(b.content || "").split("\n"));
  const first = lines.map((l) => l.replace(/[*_`#>$]+/g, "").replace(/\s+/g, " ").trim()).find(Boolean);
  return first?.slice(0, 80) || "Untitled note";
}

export const isEmpty = (note) => {
  const page = pageOf(note);
  return !note.title?.trim() && !page.strokes.length && !page.blocks.some((b) => b.content?.trim());
};

// ---- colours -------------------------------------------------------------------

function luminance(hex) {
  const n = parseInt(hex.slice(1, 7), 16);
  const [r, g, b] = [n >> 16, n >> 8, n].map((v) => {
    const c = (v & 255) / 255;
    return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

export function contrast(a, b) {
  const [x, y] = [luminance(a), luminance(b)].sort((p, q) => q - p);
  return (x + 0.05) / (y + 0.05);
}

/**
 * A stroke's colour on this page. Written white on dark, it would vanish when
 * the look turns light; what can't be seen is drawn in the page's own ink.
 */
export function colorOn(color, paper, ink) {
  const rgba = /^rgba\((\d+),\s*(\d+),\s*(\d+),\s*([\d.]+)\)$/.exec(color || "");
  const hex = rgba ? `#${rgba.slice(1, 4).map((v) => Number(v).toString(16).padStart(2, "0")).join("")}` : color;
  if (!/^#[0-9a-f]{6}/i.test(hex || "")) return color || ink;
  if (contrast(hex, paper) >= 1.7) return color;
  if (!rgba) return ink;
  const n = parseInt(ink.slice(1, 7), 16);
  return `rgba(${(n >> 16) & 255},${(n >> 8) & 255},${n & 255},${rgba[4]})`;
}
