const { DocumentChunk } = require('../models');
const { ensureEpub } = require('./epubStore');
const { readWords } = require('./epubSearch');

// What someone has read of a document up to a place, for "Catch me up"
// (POST /documents/:id/recap): never a word after it.
//   place: { chapter, word } for an EPUB (chapter = spine index, word in the
//          chapter), { word } for everything else (docs/READER-UX.md §5).
// → { words, recent, earlier } or null when there is no text
//   recent   the last ~1 500 words before the place, in full
//   earlier  passages evenly spread over what comes before that, in order

const RECENT_WORDS = 1500;
const PASSAGE_WORDS = 160;

function split(words, budgetWords) {
    const recentFrom = Math.max(0, words.length - RECENT_WORDS);
    const recent = words.slice(recentFrom).join(' ');
    const earlier = [];
    if (recentFrom > 0) {
        const fit = Math.max(1, Math.floor(budgetWords / PASSAGE_WORDS));
        if (recentFrom <= fit * PASSAGE_WORDS) earlier.push(words.slice(0, recentFrom).join(' '));
        else {
            const step = recentFrom / fit;
            for (let i = 0; i < fit; i++) {
                const at = Math.floor(i * step);
                earlier.push(words.slice(at, at + PASSAGE_WORDS).join(' '));
            }
        }
    }
    return { words: words.length, recent, earlier };
}

async function textBefore(doc, place, budgetWords = 6000) {
    const word = Math.max(0, Math.floor(Number(place.word) || 0));
    if (doc.type === 'epub') {
        const { dir } = await ensureEpub(doc);
        const chapters = await readWords(dir);
        const chapter = Math.min(chapters.length - 1, Math.max(0, Math.floor(Number(place.chapter) || 0)));
        const read = [];
        for (let i = 0; i < chapter; i++) for (const w of chapters[i]) read.push(w);
        for (const w of (chapters[chapter] || []).slice(0, word)) read.push(w);
        return read.length ? split(read, budgetWords) : null;
    }
    const chunks = await DocumentChunk.find({ documentId: doc._id })
        .sort({ chunkIndex: 1 })
        .select('text overlapChars')
        .lean();
    // The reader counts an equation as one word and this counts its parts, so
    // with equations this stops a little early. Never late.
    const read = [];
    for (const c of chunks) {
        const text = c.overlapChars ? c.text.slice(c.overlapChars) : c.text;
        for (const w of text.match(/\S+/g) || []) {
            if (read.length >= word) return split(read, budgetWords);
            read.push(w);
        }
    }
    return read.length ? split(read, budgetWords) : null;
}

module.exports = { textBefore };
