// One set equation ($$…$$) as a page of its own, for MathView: drawn by the KaTeX
// that is in the app (the reader's copy), so no server is asked.
//
// The TeX comes from documents and models: it is data in here, never markup. Its
// "<" is written as an escape, so nothing in it can end the script it stands in
// (EXA-6); and the page's policy runs only the two scripts with its own nonce and
// loads nothing at all.

const inScript = (s) => s.replace(/<\/(script)/gi, "<\\/$1").replace(/<!--/g, "<\\!--");
const data = (v) => JSON.stringify(v).replace(/</g, "\\u003c").replace(/\u2028/g, "\\u2028").replace(/\u2029/g, "\\u2029");
const nonceOf = () => Array.from({ length: 4 }, () => Math.random().toString(36).slice(2, 10)).join("");

const HIGHEST = 2000;
/** The height a page reported, or null when it is no measurement (a page nobody shows says 0). */
export function equationHeight(h) {
  const n = Number(h);
  return Number.isFinite(n) && n > 20 ? Math.min(n, HIGHEST) + 8 : null;
}

export function equationPage(latex, color, fontSize) {
  const { MATH_KIT } = require("../reader-core/assets/math");
  const nonce = nonceOf();
  return `<!doctype html><html><head><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'nonce-${nonce}'; style-src 'unsafe-inline'; font-src data:">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>${MATH_KIT.css}</style>
<style>html,body{margin:0;background:transparent;overflow-x:auto;overflow-y:hidden}#eq{color:${color};font-size:${fontSize}px;padding:10px 6px;text-align:center}#eq .katex{font-size:1.15em}</style>
</head><body><div id="eq"></div>
<script nonce="${nonce}">${inScript(MATH_KIT.script)}</script>
<script nonce="${nonce}">
var tex = ${data(String(latex || ""))};
var el = document.getElementById("eq");
var last = 0;
try { katex.render(tex, el, { displayMode: true, throwOnError: false, trust: false, strict: "ignore", maxSize: 20, maxExpand: 300 }); }
catch (e) { el.textContent = tex; }
// The box of the equation, not of the page: that is as high as we were given.
function report() {
  var h = Math.ceil(el.getBoundingClientRect().height);
  if (!h || h === last) return;
  last = h;
  if (window.ReactNativeWebView) window.ReactNativeWebView.postMessage(String(h));
  else parent.postMessage({ npEquationHeight: h }, "*");
}
report();
new ResizeObserver(report).observe(el); // its fonts arrive, or it is shown only now
</script></body></html>`;
}
