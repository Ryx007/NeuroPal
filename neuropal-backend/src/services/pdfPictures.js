const fs = require('fs/promises');
const path = require('path');
const { execFile } = require('child_process');
const { promisify } = require('util');

const { resolveBin } = require('./ocr');

// Pages of a PDF as JPEGs (poppler's pdftoppm), drawn when first asked for and
// kept on disk. The box has two cores and other things to do: at most two are
// drawn at a time, the page asked for last comes first (someone scrolling past
// a hundred pages wants the one they stopped at), and one page is never drawn
// twice at once.

const AT_ONCE = 2;
const MAX_WAITING = 60;
let busy = 0;
const waiting = [];
const drawing = new Map(); // file → Promise<file|null>

function next() {
    while (busy < AT_ONCE && waiting.length) {
        const job = waiting.pop();
        busy += 1;
        job.work()
            .then(job.ok, job.fail)
            .finally(() => {
                busy -= 1;
                next();
            });
    }
}
function turn(work) {
    return new Promise((ok, fail) => {
        waiting.push({ work, ok, fail });
        // Whoever waits longest has scrolled away: they can ask again.
        while (waiting.length > MAX_WAITING) {
            const err = new Error('busy drawing other pages, try again');
            err.status = 503;
            err.expose = true;
            waiting.shift().fail(err);
        }
        next();
    });
}

/**
 * → path of the JPEG. size: poppler's own arguments (-r 150, -scale-to-x …).
 * Throws { status: 503 } without poppler or when too many are waiting.
 */
async function pdfPicture({ pdf, page, file, size }) {
    try {
        await fs.access(file);
        return file;
    } catch {
        // not drawn yet
    }
    if (!drawing.has(file)) {
        drawing.set(
            file,
            turn(async () => {
                const pdftoppm = await resolveBin('pdftoppm');
                if (!pdftoppm) {
                    const err = new Error('page pictures need poppler (pdftoppm) on the server');
                    err.status = 503;
                    err.expose = true;
                    throw err;
                }
                await fs.mkdir(path.dirname(file), { recursive: true });
                const tmp = `${file.replace(/\.jpg$/, '')}.tmp-${process.pid}`;
                try {
                    await promisify(execFile)(
                        pdftoppm,
                        ['-f', String(page), '-l', String(page), '-singlefile', ...size, '-jpeg', '-jpegopt', 'quality=82', pdf, tmp],
                        { timeout: 60000 },
                    );
                    await fs.rename(`${tmp}.jpg`, file);
                } finally {
                    await fs.rm(`${tmp}.jpg`, { force: true });
                }
                return file;
            }).finally(() => drawing.delete(file)),
        );
    }
    return drawing.get(file);
}

module.exports = { pdfPicture };
