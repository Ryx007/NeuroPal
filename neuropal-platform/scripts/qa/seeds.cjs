// Documents that ask something of the reader, for dev-api.cjs:
//   a 700-page book (256 000 words), a 12-page paper with equations and real
//   PDF pages, an Italian text, and an EPUB with a cover without words, a
//   blank page, hidden text, note numbers, links, pictures, printed pages and
//   a chapter that tries to send its frame elsewhere.
const WORDS =
  "the photon pair leaves crystal along two paths whose angles depend on wavelength and temperature so a detector must gate each arrival with care before correlation becomes visible above accidental coincidences light noise measured field quantum state amplitude".split(" ");

function random(seed) {
  let s = seed;
  return (n) => (s = (s * 48271) % 2147483647) % n;
}
function sentence(rnd, n) {
  const w = Array.from({ length: n }, () => WORDS[rnd(WORDS.length)]);
  w[0] = w[0][0].toUpperCase() + w[0].slice(1);
  return `${w.join(" ")}.`;
}

/** pages × words, in chapters: { text, toc, pageMap, pageCount } */
function longText({ pages, chapters, wordsPerPage, seed = 11, numbered = true }) {
  const rnd = random(seed);
  const paras = [];
  const toc = [];
  const pageMap = [];
  const perChapter = Math.ceil(pages / chapters);
  let mark = 0;
  for (let p = 1; p <= pages; p++) {
    pageMap.push({ page: p, startParagraph: paras.length });
    if ((p - 1) % perChapter === 0) {
      const n = (p - 1) / perChapter + 1;
      const title = numbered ? `${n} Chapter about ${WORDS[(n * 7) % WORDS.length]}` : `About ${WORDS[(n * 5) % WORDS.length]} and ${WORDS[(n * 11) % WORDS.length]}`;
      toc.push({ title, order: toc.length, startParagraph: paras.length, startPage: p });
      paras.push(title);
    }
    let words = 0;
    while (words < wordsPerPage) {
      const s = Array.from({ length: 3 + rnd(3) }, () => sentence(rnd, 6 + rnd(18)));
      // A word nobody else has, now and then: something to search for.
      if (paras.length % 40 === 7) s.push(`The marker zephyr${mark++} stands here.`);
      const text = s.join(" ");
      words += text.split(" ").length;
      paras.push(text);
    }
  }
  return { text: paras.join("\n\n"), toc, pageMap, pageCount: pages };
}

function paper() {
  const t = longText({ pages: 12, chapters: 4, wordsPerPage: 420, seed: 5, numbered: true });
  const paras = t.text.split("\n\n");
  // Equations in a sentence, and one that stands alone.
  paras[3] += " The state is $|\\psi\\rangle = \\frac{1}{\\sqrt{2}}(|HV\\rangle + |VH\\rangle)$, and its visibility $V = 0.98$ stays high.";
  paras[5] = "$$g^{(2)}(0) = \\frac{\\langle a^\\dagger a^\\dagger a a \\rangle}{\\langle a^\\dagger a \\rangle^2}$$";
  return { ...t, text: paras.join("\n\n") };
}

const ITALIAN =
  "Un fotone di ogni coppia attraversa l’oggetto e raggiunge il primo rivelatore. Il suo gemello non incontra mai l’oggetto, ma porta con sé la stessa informazione. Quando i due rivelatori contano insieme, l’immagine appare nella correlazione e non nella luce di uno solo dei due.";

/** A plain PDF with a line of text on each page. */
function pdf(pages) {
  const objs = [];
  const kids = Array.from({ length: pages }, (_, i) => 4 + i * 2);
  objs[1] = "<< /Type /Catalog /Pages 2 0 R >>";
  objs[2] = `<< /Type /Pages /Kids [${kids.map((i) => `${i} 0 R`).join(" ")}] /Count ${pages} >>`;
  objs[3] = "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>";
  kids.forEach((id, k) => {
    const lines = [`BT /F1 22 Tf 72 760 Td (Page ${k + 1}) Tj ET`];
    for (let l = 0; l < 26; l++) lines.push(`BT /F1 12 Tf 72 ${720 - l * 22} Td (Line ${l + 1}: a detector clicks when a photon arrives.) Tj ET`);
    const stream = lines.join("\n");
    objs[id] = `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R >> >> /Contents ${id + 1} 0 R >>`;
    objs[id + 1] = `<< /Length ${stream.length} >>\nstream\n${stream}\nendstream`;
  });
  let out = "%PDF-1.4\n";
  const offsets = [];
  for (let i = 1; i < objs.length; i++) {
    offsets[i] = out.length;
    out += `${i} 0 obj\n${objs[i]}\nendobj\n`;
  }
  const xref = out.length;
  out += `xref\n0 ${objs.length}\n0000000000 65535 f \n`;
  for (let i = 1; i < objs.length; i++) out += `${String(offsets[i]).padStart(10, "0")} 00000 n \n`;
  return Buffer.from(`${out}trailer\n<< /Size ${objs.length} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`, "latin1");
}

// ---- the EPUB ------------------------------------------------------------------------
const PNG = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPj/HwADBwIAMCbHYQAAAABJRU5ErkJggg==", "base64");
const svg = (w, h, inner) => `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">${inner}</svg>`;

/** Where the trap in the book leads. Nothing ever answers there. */
const ELSEWHERE = "http://127.0.0.1:4599/elsewhere";

function bookFiles() {
  const evil = ELSEWHERE;
  const rnd = random(23);
  const paras = (n) => Array.from({ length: n }, () => `<p>${Array.from({ length: 3 + rnd(4) }, () => sentence(rnd, 7 + rnd(16))).join(" ")}</p>`).join("\n");
  const page = (title, body, head = "") =>
    `<?xml version="1.0" encoding="utf-8"?><!DOCTYPE html><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en"><head><title>${title}</title>${head}<link rel="stylesheet" href="../style/book.css"/></head><body>${body}</body></html>`;
  const chapters = {
    "text/cover.xhtml": page("Cover", svg(400, 600, '<rect width="400" height="600" fill="#17263F"/><circle cx="200" cy="240" r="120" fill="none" stroke="#F3E9D2" stroke-width="6"/>')),
    "text/one.xhtml": page(
      "One",
      `<h1 id="top">1. The first light</h1><p><span class="drop">T</span>he pair is un<em>likely</em> to part<a href="notes.xhtml#n1" epub:type="noteref"><sup>1</sup></a> before the mirror.</p><p class="gone">This hidden sentence is never spoken.</p><p>As <a href="two.xhtml#later">the second chapter</a> shows, and <a href="https://example.org/paper">another paper</a> too.</p><p><img src="../images/figure.svg" alt="Two beams crossing"/></p>${paras(30)}<h2 id="mirror">The mirror</h2><p><span epub:type="pagebreak" id="p2"/>Behind the mirror the paths meet again.</p>${paras(12)}`,
    ),
    "text/blank.xhtml": page("Blank", "<p></p>"),
    "text/two.xhtml": page(
      "Two",
      `<h1>2. Counting pairs</h1><p>The second chapter starts here with a quiet sentence.</p><p>Energy is <img class="math-inline" src="../images/eq.png" alt="E = h nu"/> for one photon.</p>${paras(25)}<h2 id="later">A later section</h2><p><span epub:type="pagebreak" id="p3"/>This is the later section, word for word.</p>${paras(14)}<aside><p>A boxed remark with <code>code()</code> in it.</p></aside>`,
    ),
    "text/three.xhtml": page("Three", `<h1>3. The last measurement</h1><p>One short chapter before the notes.</p><p>It ends with the word zebrafish.</p>`),
    "text/notes.xhtml": page("Notes", '<h1>Notes</h1><p id="n1">1. A note at the end of the book.</p>'),
    "text/evil.xhtml": page("Trap", `<meta http-equiv="refresh" content="0;url=${evil}"/><h1>4. A trap</h1><p>Nothing here may leave this page.</p><p><a href="${evil}">A plain link</a></p>${svg(200, 60, `<a xlink:href="${evil}" xmlns:xlink="http://www.w3.org/1999/xlink"><text x="10" y="40">Drawn link</text></a>`)}<script>parent.document.title = "broken"</script><p onclick="location='${evil}'">A paragraph with a handler.</p>`),
  };
  const ids = Object.keys(chapters);
  const nav = page(
    "Contents",
    `<nav epub:type="toc"><ol><li><a href="one.xhtml">1. The first light</a><ol><li><a href="one.xhtml#mirror">The mirror</a></li></ol></li><li><a href="two.xhtml">2. Counting pairs</a><ol><li><a href="two.xhtml#later">A later section</a></li></ol></li><li><a href="three.xhtml">3. The last measurement</a></li><li><a href="notes.xhtml">Notes</a></li>${evil ? '<li><a href="evil.xhtml">4. A trap</a></li>' : ""}</ol></nav><nav epub:type="page-list"><ol><li><a href="one.xhtml">1</a></li><li><a href="one.xhtml#p2">2</a></li><li><a href="two.xhtml">3</a></li><li><a href="two.xhtml#p3">4</a></li><li><a href="three.xhtml">5</a></li></ol></nav>`,
  );
  return [
    ["mimetype", "application/epub+zip"],
    ["META-INF/container.xml", '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>'],
    [
      "OEBPS/content.opf",
      `<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">np-qa</dc:identifier><dc:title>The Long Crossing</dc:title><dc:creator>A. Sample</dc:creator><dc:language>en</dc:language></metadata><manifest><item id="nav" href="text/nav.xhtml" media-type="application/xhtml+xml" properties="nav"/><item id="css" href="style/book.css" media-type="text/css"/><item id="fig" href="images/figure.svg" media-type="image/svg+xml"/><item id="eq" href="images/eq.png" media-type="image/png"/>${ids.map((p, i) => `<item id="c${i}" href="${p}" media-type="application/xhtml+xml"/>`).join("")}</manifest><spine>${ids.map((_, i) => `<itemref idref="c${i}"/>`).join("")}</spine></package>`,
    ],
    ["OEBPS/text/nav.xhtml", nav],
    ["OEBPS/style/book.css", "body{margin:6%;font-family:serif}p{text-align:justify;text-indent:1em}h1{text-align:center}.gone{display:none}.drop{font-size:2em}aside{background:#fff}.photo{background:url(../images/figure.svg)}"],
    ["OEBPS/images/figure.svg", svg(320, 180, '<path d="M10 170 310 10M10 10l300 160" stroke="#444" stroke-width="4"/>')],
    ["OEBPS/images/eq.png", PNG],
    ...Object.entries(chapters).map(([p, x]) => [`OEBPS/${p}`, x]),
  ];
}

module.exports = { longText, paper, ITALIAN, pdf, bookFiles };
