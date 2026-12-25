const { chunkText } = require('./chunker');

// Everything between extracted text and embeddings: the chunks, the chapters
// anchored to them, and the real pages. All of it depends on the size and
// shape of a stranger's file, so it runs in the child process that read the
// file (childWorker.js), never in the shared API process.

function prepareText({ text, tocDraft, pagesText }) {
    const chunks = chunkText(text);
    // P2: anchor the TOC to the paragraph indexes of the text THE CLIENT WILL
    // SEE (chunks reconstructed exactly as GET /:id/text serves them):
    // computing on anything else drifts once a long paragraph gets
    // length-split.
    const toc = resolveTocAnchors(chunks, tocDraft);
    // P4: real page anchors in the same canonical-paragraph domain as the
    // TOC. Tiers without per-page text return empty: the client then keeps
    // its proportional mapping (honest absence, never fabrication).
    const { pageMap, chunkPages } = resolvePageAnchors(chunks, pagesText);
    return { chunks, toc, pageMap, chunkPages };
}

// P4 — real page anchors. Each page's raw text is fingerprinted (normalized
// line prefixes: first lines + a mid-page line, since running heads and page
// numbers often die in cleaning) and located in the canonical
// chunk-reconstructed paragraph list via one monotonic indexOf sweep.
// Returns { pageMap: [{page, startParagraph}], chunkPages: page per chunk }.
// Too few locatable pages → empty (a sparse map would jump around worse
// than the client's proportional fallback).
function resolvePageAnchors(chunks, pagesText) {
    const empty = { pageMap: [], chunkPages: chunks.map(() => null) };
    if (!Array.isArray(pagesText) || pagesText.length < 2) return empty;

    // canonical paragraphs + the paragraph index each chunk starts at
    const paragraphs = [];
    const chunkStartPara = [];
    for (const c of chunks) {
        chunkStartPara.push(paragraphs.length);
        const piece = c.overlapChars ? c.text.slice(c.overlapChars) : c.text;
        for (const p of piece.split(/\n{2,}/)) {
            const t = p.trim();
            if (t) paragraphs.push(t);
        }
    }

    const norm = (s) => String(s).toLowerCase().replace(/[^a-z0-9]+/g, '');
    // one normalized haystack + paragraph start offsets → each fingerprint
    // is a single indexOf from a monotonic cursor. Joining without a
    // separator lets a fingerprint that ends in a hyphenated/rejoined word
    // still match as a prefix of the joined form.
    const offsets = [];
    let haystack = '';
    for (const p of paragraphs) {
        offsets.push(haystack.length);
        haystack += norm(p);
    }
    const paraAt = (charIdx) => {
        let lo = 0;
        let hi = offsets.length - 1;
        while (lo < hi) {
            const mid = (lo + hi + 1) >> 1;
            if (offsets[mid] <= charIdx) lo = mid;
            else hi = mid - 1;
        }
        return lo;
    };

    const fingerprints = (raw) => {
        const lines = String(raw || '')
            .split('\n')
            .map((l) => norm(l))
            .filter((l) => l.length >= 24); // shorter is too ambiguous
        const cands = lines.slice(0, 3);
        const mid = lines[Math.floor(lines.length / 2)];
        if (mid && !cands.includes(mid)) cands.push(mid);
        return cands.map((c) => c.slice(0, 64));
    };

    const pageMap = [];
    let cursor = 0;
    let consecutiveMisses = 0;
    for (let i = 0; i < pagesText.length; i++) {
        // every miss scans cursor→end of the whole haystack — on a book
        // whose page text simply doesn't correspond to the canonical text
        // (heavy OCR garble, image-only pages) that's O(pages × text) for
        // nothing; a long dry streak this early means the domains don't
        // match and the 30% threshold below would reject the map anyway
        if (consecutiveMisses >= 60 && pageMap.length < i * 0.05) {
            return empty;
        }
        let best = -1;
        for (const fp of fingerprints(pagesText[i])) {
            const at = haystack.indexOf(fp, cursor);
            if (at !== -1 && (best === -1 || at < best)) best = at;
        }
        if (best === -1) {
            consecutiveMisses += 1;
            continue;
        }
        consecutiveMisses = 0;
        const para = paraAt(best);
        // strictly-advancing anchors only — two pages may share a paragraph
        // (short pages), in which case the later page adds nothing
        if (pageMap.length === 0 || para > pageMap[pageMap.length - 1].startParagraph) {
            pageMap.push({ page: i + 1, startParagraph: para });
        }
        cursor = best;
    }

    if (pageMap.length < Math.max(2, Math.floor(pagesText.length * 0.3))) {
        return empty;
    }

    const pageForPara = (para) => {
        let page = pageMap[0].page;
        for (const e of pageMap) {
            if (e.startParagraph <= para) page = e.page;
            else break;
        }
        return page;
    };
    return { pageMap, chunkPages: chunkStartPara.map(pageForPara) };
}

// Map extractor TOC drafts onto the canonical paragraph list. Title-anchored
// entries are matched (normalized, forward-scanning) against reconstructed
// paragraphs — extractor-precomputed indexes are only a fallback, since
// length-splitting can shift them. Page-only entries pass through for the
// client's proportional mapping. Fewer than 2 survivors → no TOC (the
// client keeps its honest synthetic parts).
function resolveTocAnchors(chunks, draft) {
    if (!Array.isArray(draft) || draft.length === 0) return [];

    const reconstructed = chunks
        .map((c) => (c.overlapChars ? c.text.slice(c.overlapChars) : c.text))
        .join('\n\n');
    const paragraphs = reconstructed
        .split(/\n{2,}/)
        .map((p) => p.trim())
        .filter(Boolean);
    const norm = (str) => String(str).toLowerCase().replace(/[^a-z0-9]+/g, '');
    const paraNorms = paragraphs.map(norm);

    // Title scan from a starting paragraph. The book's own PRINTED contents
    // page is the classic trap: every chapter title appears there first, in
    // a tight consecutive cluster, and a naive first-match scan anchors all
    // chapters to that one page (one-line "chapters"). We scan twice: if the
    // first pass's matches cluster suspiciously (median gap of a real book's
    // chapters is dozens-to-hundreds of paragraphs; a contents block is ~1),
    // rescan starting after that cluster.
    const scan = (fromIdx) => {
        let cursor = fromIdx;
        const matches = new Map(); // draft index → paragraph index
        draft.forEach((entry, di) => {
            const t = entry.title ? norm(entry.title) : '';
            if (t.length < 3) return;
            for (let i = cursor; i < paragraphs.length; i++) {
                if (
                    paraNorms[i] === t ||
                    (paraNorms[i].startsWith(t) && paraNorms[i].length <= t.length + 24)
                ) {
                    matches.set(di, i);
                    cursor = i + 1;
                    break;
                }
            }
        });
        return matches;
    };

    let matches = scan(0);
    if (matches.size >= 3) {
        const idxs = [...matches.values()];
        const span = idxs[idxs.length - 1] - idxs[0];
        if (span < matches.size * 3) {
            // contents-page cluster — rescan after it
            const rescanned = scan(idxs[idxs.length - 1] + 1);
            if (rescanned.size >= Math.min(2, matches.size)) matches = rescanned;
        }
    }

    const out = [];
    let cursor = 0;
    draft.forEach((entry, di) => {
        let startParagraph = matches.has(di) ? matches.get(di) : null;
        if (startParagraph === null && typeof entry.startParagraph === 'number') {
            startParagraph = entry.startParagraph;
        }
        if (startParagraph !== null) cursor = Math.max(cursor, startParagraph + 1);
        if (startParagraph === null && entry.startPage == null) return;
        out.push({
            title: String(entry.title || '').slice(0, 300),
            order: out.length,
            startParagraph,
            startPage: entry.startPage ?? null,
        });
    });

    // paragraph anchors must be strictly increasing
    let last = -1;
    const clean = out.filter((e) => {
        if (e.startParagraph === null) return true;
        if (e.startParagraph > last) {
            last = e.startParagraph;
            return true;
        }
        return false;
    });
    return clean.length >= 2 ? clean : [];
}

module.exports = { prepareText };
