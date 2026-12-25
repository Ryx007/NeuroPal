// Text extraction in a child process (see childJobs.js for why). Same
// signature and result as textExtractor.extractText. EXTRACT_ISOLATED=false
// runs it in-process again (local debugging).
//
// EXTRACT_TIMEOUT_MS  default 30 min — OCR of a long scanned book is slow
const { runChildJob } = require('./childJobs');

const inProcess = () => process.env.EXTRACT_ISOLATED === 'false';

function extractTextIsolated(filePath, docType, opts = {}, { prepare = false, signal } = {}) {
    if (inProcess()) return require('./childWork').run({ kind: 'extract', filePath, docType, opts, prepare });
    const { onOcrProgress, ...plainOpts } = opts;
    return runChildJob(
        { kind: 'extract', filePath, docType, opts: plainOpts, prepare },
        {
            timeoutMs: Number(process.env.EXTRACT_TIMEOUT_MS || 30 * 60 * 1000),
            onProgress: onOcrProgress,
            signal,
        },
    );
}

// The ingest's version: the result also has `prepared` (prepareText.js), the
// chunks with their chapters and pages, worked out in the same child.
const extractAndPrepare = (filePath, docType, opts, signal) =>
    extractTextIsolated(filePath, docType, opts, { prepare: true, signal });

// Chunks, chapters and pages for text that came from somewhere else (Nougat).
function prepareIsolated(input) {
    if (inProcess()) return require('./childWork').run({ kind: 'prepare', ...input });
    return runChildJob({ kind: 'prepare', ...input }, { timeoutMs: 5 * 60 * 1000 });
}

module.exports = { extractTextIsolated, extractAndPrepare, prepareIsolated };
