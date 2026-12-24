const fs = require('fs/promises');
const path = require('path');
const { execFile } = require('child_process');
const { promisify } = require('util');

const { ensureEpub } = require('./epubStore');
const { resolveBin } = require('./ocr');

// Covers for the library: page 1 of a PDF as a small JPEG (made once, kept on
// disk), an EPUB's own cover picture as it is in the book.

const WIDTHS = [160, 320, 480, 640];
const TYPES = { '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.png': 'image/png', '.webp': 'image/webp', '.gif': 'image/gif' };
const MAX_EPUB_COVER = 8 * 1024 * 1024;
const root = () => process.env.STORAGE_ROOT || './storage';
const dirOf = (docId) => path.resolve(root(), 'covers', String(docId));

const making = new Map(); // file → Promise, so one cover is drawn once
let active = 0;
const waiting = [];
async function turn(work) {
    if (active >= 2) await new Promise((go) => waiting.push(go));
    active += 1;
    try {
        return await work();
    } finally {
        active -= 1;
        waiting.shift()?.();
    }
}

const isPdf = (doc) => doc.type === 'pdf' || doc.type === 'arxiv';

/** Is there a cover to ask for? (An EPUB that wasn't opened yet: maybe.) */
function hasCover(doc) {
    if (isPdf(doc)) return true;
    if (doc.type !== 'epub') return false;
    const m = doc.epub && doc.epub.manifest;
    return !m || m.cover === undefined ? true : Boolean(m.cover);
}

async function drawPdf(doc, width) {
    const dir = dirOf(doc._id);
    const file = path.join(dir, `${width}.jpg`);
    try {
        await fs.access(file);
        return file;
    } catch {
        // not made yet
    }
    if (!making.has(file)) {
        making.set(
            file,
            turn(async () => {
                const pdftoppm = await resolveBin('pdftoppm');
                if (!pdftoppm || !doc.file?.relativePath) return null;
                const src = path.resolve(root(), doc.file.relativePath);
                await fs.mkdir(dir, { recursive: true });
                const tmp = path.join(dir, `tmp-${process.pid}-${width}`);
                await promisify(execFile)(
                    pdftoppm,
                    ['-f', '1', '-l', '1', '-singlefile', '-scale-to-x', String(width), '-scale-to-y', '-1', '-jpeg', '-jpegopt', 'quality=82', src, tmp],
                    { timeout: 30000 },
                );
                await fs.rename(`${tmp}.jpg`, file);
                return file;
            })
                .catch(() => null) // a damaged first page: no cover
                .finally(() => making.delete(file)),
        );
    }
    return making.get(file);
}

/** → { file, type } or null. */
async function coverFile(doc, wanted) {
    if (isPdf(doc)) {
        const width = WIDTHS.find((w) => w >= (wanted || 320)) || WIDTHS[WIDTHS.length - 1];
        const file = await drawPdf(doc, width);
        return file ? { file, type: 'image/jpeg' } : null;
    }
    if (doc.type !== 'epub' || !doc.file?.relativePath) return null;
    // The first time, the book is unpacked for it: give that a few seconds,
    // and let it go on without this request if it takes longer.
    const book = await Promise.race([
        ensureEpub(doc).catch(() => null),
        new Promise((ok) => setTimeout(ok, 8000, null).unref()),
    ]);
    if (!book || !book.manifest.cover) return null;
    const type = TYPES[path.extname(book.manifest.cover).toLowerCase()];
    const file = path.resolve(book.dir, book.manifest.cover);
    if (!type || path.relative(book.dir, file).startsWith('..')) return null;
    const st = await fs.lstat(file).catch(() => null);
    return st && st.isFile() && st.size <= MAX_EPUB_COVER ? { file, type } : null;
}

const removeCovers = (docId) => fs.rm(dirOf(docId), { recursive: true, force: true }).catch(() => {});

module.exports = { coverFile, hasCover, removeCovers };
