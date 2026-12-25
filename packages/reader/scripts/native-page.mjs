// Puts the page's modules into one small HTML file for the phone apps' web
// views: each module becomes a function that returns what it exports.
const NAMES = /^export\s+(?:async\s+)?(?:const|let|function|class)\s+([A-Za-z_$][\w$]*)/gm;

function wrap(name, code, imports) {
  const names = [...code.matchAll(NAMES)].map((m) => m[1]);
  let body = code.replace(/^export\s+/gm, "");
  body = body.replace(/^import\s*\{([^}]*)\}\s*from\s*"([^"]+)";\s*$/gm, (_, list, from) => {
    const mod = imports[from];
    if (!mod) throw new Error(`${name} imports ${from}, which native-page.mjs doesn't know`);
    return `const {${list}} = ${mod};`;
  });
  if (/^import\s/m.test(body)) throw new Error(`${name}: an import was left over`);
  return `const ${name} = (() => {\n${body}\nreturn { ${names.join(", ")} };\n})();\n`;
}

export function nativePage({ core, fold, chapter, frameSource, host, bridge }) {
  const js =
    wrap("FOLD", fold, {}) +
    wrap("CORE", core, { "./fold-table.js": "FOLD" }) +
    wrap("CHAPTER", chapter, { "../src/index.js": "CORE" }) +
    wrap("FRAME", frameSource, {}) +
    wrap("HOST", host, { "../src/index.js": "CORE", "./chapter.js": "CHAPTER", "./frame-source.js": "FRAME" }) +
    `(() => {\n${bridge}\n})();\n`;
  // The chapter builder writes tags; none of them may end this page's script.
  const safe = js.replace(/<\/(script)/gi, "<\\/$1").replace(/<!--/g, "<\\!--");
  return `<!doctype html>
<!-- GENERATED from packages/reader/page: do not edit. Run: node packages/reader/scripts/sync.js -->
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline' http: https:; img-src data: blob: http: https:; font-src data: http: https:; media-src data: blob: http: https:; base-uri http: https:; connect-src 'none'; frame-src 'none'; child-src 'none'; worker-src 'none'; object-src 'none'; form-action 'none'">
<meta name="referrer" content="no-referrer">
<title>Reader</title>
<style>html,body{margin:0;height:100%;overflow:hidden;background:transparent;-webkit-user-select:none;user-select:none;-webkit-touch-callout:none;-webkit-tap-highlight-color:transparent}#page{position:fixed;inset:0}</style>
</head><body><div id="page"></div>
<script>
"use strict";
${safe}</script></body></html>
`;
}
