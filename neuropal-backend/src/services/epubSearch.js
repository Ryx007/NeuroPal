const fs = require('fs/promises');
const path = require('path');

// Search in a whole EPUB, over the words the unpack step wrote down
// (epubUnpack.js, .words.json). The same rules as search inside a text
// document on the device: packages/reader searchWords.

const WORDS_FILE = '.words.json';
const MAX_HITS = 200;

let core = null;
const reader = () => (core ||= import('../vendor/reader/index.js'));

// The last few books' comparable words, so typing on doesn't fold them again.
const cache = new Map(); // dir → { at, chapters: [{ words, index }] }
const CACHE_MAX = 3;

async function readWords(dir) {
    return JSON.parse(await fs.readFile(path.join(dir, WORDS_FILE), 'utf8'));
}

const breathe = () => new Promise((resolve) => setImmediate(resolve));
const AT_ONCE = 50_000; // words made comparable before somebody else gets a turn

async function indexed(dir) {
    const { mtimeMs } = await fs.stat(path.join(dir, WORDS_FILE));
    const hit = cache.get(dir);
    if (hit && hit.mtimeMs === mtimeMs) {
        hit.at = Date.now();
        return hit.chapters;
    }
    const { searchIndex } = await reader();
    const chapters = [];
    for (const words of await readWords(dir)) {
        const index = [];
        for (let i = 0; i < words.length; i += AT_ONCE) {
            for (const w of searchIndex(words.slice(i, i + AT_ONCE))) index.push(w);
            await breathe(); // a long book must not hold up everyone else
        }
        chapters.push({ words, index });
    }
    cache.set(dir, { at: Date.now(), mtimeMs, chapters });
    if (cache.size > CACHE_MAX) {
        const [oldest] = [...cache.entries()].sort((a, b) => a[1].at - b[1].at)[0];
        cache.delete(oldest);
    }
    return chapters;
}

async function searchBook(dir, query) {
    const { searchQuery, searchWords, snippet } = await reader();
    const q = searchQuery(query);
    const hits = [];
    let more = false;
    if (q.length) {
        const chapters = await indexed(dir);
        for (let c = 0; c < chapters.length && !more; c++) {
            const { words, index } = chapters[c];
            for (const h of searchWords(index, q, MAX_HITS + 1 - hits.length)) {
                if (hits.length === MAX_HITS) {
                    more = true;
                    break;
                }
                hits.push({ chapter: c, start: h.start, end: h.end, ...snippet(words, h.start, h.end) });
            }
            await breathe();
        }
    }
    return { hits, more };
}

module.exports = { searchBook, readWords, WORDS_FILE };
