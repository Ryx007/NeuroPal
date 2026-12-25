import { Platform } from "react-native";

import { boxWidth, colorOn, strokePath } from "./ink";
import { download, shareFile, shareText } from "./shareFile";

// A note as a file to share. The page is drawn anew from its strokes and text as
// an SVG, on white paper whatever the app looks like; on a phone the picture is
// taken from the page on the screen (expo has nothing that turns an SVG into a PNG).
//
// Each takes { title, blocks, strokes, width, height, view }.

const escapeXml = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

// An SVG doesn't wrap text: about as many letters as the box is wide.
function wrapLines(content, most) {
  const out = [];
  for (const typed of String(content).split("\n")) {
    let line = "";
    for (const word of typed.split(/\s+/)) {
      if (line && `${line} ${word}`.length > most) {
        out.push(line);
        line = word;
      } else line = line ? `${line} ${word}` : word;
    }
    out.push(line);
  }
  return out;
}

const FONT = 15;
const LINE = 22;
const PAPER = "#ffffff";
const INK = "#1a1a1a";

export function noteSvg({ strokes, blocks, width, height }) {
  const paths = strokes.map((s) => `<path d="${strokePath(s.points)}" stroke="${escapeXml(colorOn(s.color, PAPER, INK))}" stroke-width="${Number(s.width)}" stroke-linecap="round" stroke-linejoin="round" fill="none"/>`);
  let bottom = height;
  const texts = blocks
    .filter((b) => b.content?.trim())
    .map((b) => {
      const lines = wrapLines(b.content, Math.max(8, Math.floor((boxWidth(b, width) - 16) / (FONT * 0.52))));
      bottom = Math.max(bottom, b.y + lines.length * LINE + 40);
      const spans = lines.map((line, i) => `<tspan x="${b.x + 8}" y="${b.y + 8 + FONT + i * LINE}">${escapeXml(line)}</tspan>`).join("");
      return `<text font-family="Helvetica, Arial, sans-serif" font-size="${FONT}" fill="${INK}">${spans}</text>`;
    });
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${bottom}" viewBox="0 0 ${width} ${bottom}">
<rect width="100%" height="100%" fill="${PAPER}"/>
${[...paths, ...texts].join("\n")}
</svg>`;
}

// The text from top to bottom, with a mark where handwriting stands.
export function noteMarkdown({ blocks, strokes }) {
  const items = blocks
    .filter((b) => b.content?.trim())
    .map((b) => ({ y: b.y, md: b.content.trim() }));

  const tops = strokes
    .map((s) => Math.min(...s.points.map((p) => p[1])))
    .sort((a, b) => a - b);
  let clusterStart = null;
  let prev = null;
  for (const y of tops) {
    if (clusterStart === null) {
      clusterStart = y;
    } else if (y - prev > 140) {
      items.push({ y: clusterStart, md: "[handwriting]" });
      clusterStart = y;
    }
    prev = y;
  }
  if (clusterStart !== null) items.push({ y: clusterStart, md: "[handwriting]" });

  return items
    .sort((a, b) => a.y - b.y)
    .map((i) => i.md)
    .join("\n\n");
}

export const shareAsSvg = (note) => shareText(noteSvg(note), { title: note.title, ext: "svg", mimeType: "image/svg+xml" });

export const shareAsMarkdown = (note) => shareText(`# ${note.title}\n\n${noteMarkdown(note)}\n`, { title: note.title, ext: "md", mimeType: "text/markdown" });

export async function shareAsPdf(note) {
  const Print = require("expo-print");
  const html = `<html><head><meta charset="utf-8"><title>${escapeXml(note.title)}</title></head><body style="margin:0">${noteSvg(note)}</body></html>`;
  if (Platform.OS === "web") {
    await Print.printAsync({ html }); // the browser's own dialog makes the PDF
    return;
  }
  const { uri } = await Print.printToFileAsync({ html });
  await shareFile(uri, { title: note.title, mimeType: "application/pdf" });
}

export async function shareAsPicture(note) {
  if (Platform.OS !== "web") {
    const { captureRef } = require("react-native-view-shot");
    await shareFile(await captureRef(note.view, { format: "png", quality: 1 }), { title: note.title, mimeType: "image/png" });
    return;
  }
  const url = URL.createObjectURL(new Blob([noteSvg(note)], { type: "image/svg+xml" }));
  try {
    const picture = new Image();
    picture.src = url;
    await picture.decode();
    const canvas = document.createElement("canvas");
    canvas.width = picture.width * 2;
    canvas.height = picture.height * 2;
    canvas.getContext("2d").drawImage(picture, 0, 0, canvas.width, canvas.height);
    download(await new Promise((resolve, reject) => canvas.toBlob((b) => (b ? resolve(b) : reject(new Error("too big"))), "image/png")), note.title, "png");
  } finally {
    URL.revokeObjectURL(url);
  }
}
