const path = require('path');
const { randomUUID } = require('crypto');
const { v5: uuidv5 } = require('uuid');

// Deterministic Qdrant point ids: uuidv5(docId:chunkIndex). Re-running an
// ingest overwrites the same points instead of duplicating them — that's
// what makes crash-resume (Issue 1) safe to retry blindly.
const POINT_NS = uuidv5('neuropal.vectors', uuidv5.DNS);
const pointIdFor = (docId, chunkIndex) => uuidv5(`${docId}:${chunkIndex}`, POINT_NS);

// Issue 1: AggregateError's bare message is useless — the real causes live
// in err.errors[] (undici/axios aggregate ::1 + 127.0.0.1 refusals) and the
// err.cause chain. Flatten them into something a human can act on:
//   "ECONNREFUSED 127.0.0.1:11434; ECONNREFUSED ::1:11434"
function describeIngestError(err) {
    const parts = [];
    const push = (e) => {
        if (!e) return;
        const code = e.code ? `${e.code} ` : '';
        const addr = e.address ? `${e.address}:${e.port ?? ''}` : '';
        const msg =
            e.message && !/^AggregateError/.test(e.message) ? e.message : '';
        const s = `${code}${addr || msg}`.trim();
        if (s && !parts.includes(s)) parts.push(s);
    };
    push(err);
    if (Array.isArray(err?.errors)) err.errors.forEach(push);
    let c = err?.cause;
    for (let i = 0; c && i < 4; i++) {
        push(c);
        if (Array.isArray(c.errors)) c.errors.forEach(push);
        c = c.cause;
    }
    return parts.join('; ') || String(err);
}

const { Document, DocumentChunk } = require('../models');
const { getQdrant } = require('../db/qdrant');
// Extraction runs in a child process (memory cap + timeout): a hostile or
// broken file can then only kill that child, never the shared API.
const { extractAndPrepare, prepareIsolated } = require('./extractIsolated');
const { arxivIdFromPath } = require('./arxivLatex');
const { embedBatch, getModelName, getDim } = require('./embedder');

const STORAGE_ROOT = process.env.STORAGE_ROOT || './storage';
const QDRANT_BATCH = 100;

// One run at a time per document, the newest wins. Saving a note twice in a
// few seconds, or pressing Reingest twice, used to run two ingests side by
// side: both wrote chunks, and the document ended up with a mix of old and
// new text, or "failed". A new run now stops the one before it (its child
// process too), waits until it is really over, and then starts.
const runs = new Map(); // documentId → { controller, done }

function ingestDocument(documentId, opts = {}) {
    const key = String(documentId);
    const before = runs.get(key);
    const controller = new AbortController();
    const run = { controller };
    if (before) before.controller.abort();
    run.done = (async () => {
        if (before) await before.done;
        if (!controller.signal.aborted) await runIngest(documentId, opts, controller.signal);
    })()
        .catch((err) => {
            // eslint-disable-next-line no-console
            console.error('[ingest] run failed:', key, err);
        })
        .finally(() => {
            if (runs.get(key) === run) runs.delete(key);
        });
    runs.set(key, run);
    return run.done;
}

// Stop a document's ingest and wait until it is over (deleting a document).
async function cancelIngest(documentId) {
    const run = runs.get(String(documentId));
    if (!run) return;
    run.controller.abort();
    await run.done;
}

// Drives Document.status through the state machine:
//   pending → parsing → chunking → embedding → ready (or → failed)
//
// Designed to be fire-and-forget from the upload route. Errors are caught
// internally and written back to the Document row — the caller never sees
// a rejection. opts: { wipe: start from scratch, forceMath }
async function runIngest(documentId, ingestOpts, signal) {
    let doc = await Document.findById(documentId);
    if (!doc) {
        // eslint-disable-next-line no-console
        console.warn('[ingest] document not found:', documentId);
        return;
    }

    // Issue 1: track WHERE the pipeline is so a failure names its stage
    // instead of surfacing a bare error class.
    let stage = 'parsing';
    let embedded = 0;
    let totalChunks = 0;
    // After every wait: a newer run may have taken over.
    const check = () => {
        if (signal.aborted) throw new Error('superseded by a newer run');
    };

    try {
        if (ingestOpts.wipe) await deleteDocumentChunks(doc._id);
        check();

        // ---- 1) parsing ----
        doc.ingestRun = randomUUID();
        doc.status = 'parsing';
        doc.progress = 0;
        doc.ingestStartedAt = new Date();
        doc.ingestError = undefined;
        doc.ingestStage = undefined;
        await doc.save();

        if (!doc.file?.relativePath) {
            throw new Error('document.file.relativePath is missing');
        }
        const absPath = path.resolve(STORAGE_ROOT, doc.file.relativePath);

        // Overall ingest progress: parsing/OCR climbs 0→0.4, embedding
        // 0.4→1. Throttled fire-and-forget writes (see embedding stage).
        let lastParseWrite = 0;
        const onOcrProgress = (done, total) => {
            const now = Date.now();
            if (signal.aborted || (now - lastParseWrite < 1500 && done < total)) return;
            lastParseWrite = now;
            Document.updateOne(
                { _id: doc._id },
                { $set: { progress: (done / total) * 0.4 } },
            ).catch(() => {});
        };

        // arXiv id enables the LaTeX-source tier; legacy imports carry it
        // only in the filename, so fall back to parsing it out of the path.
        const arxivId =
            doc.meta?.arxivId ||
            (doc.type === 'arxiv' ? arxivIdFromPath(doc.file.relativePath) : null);

        // Two-pass ingest (Issue 3c, owner-approved): the FIRST pass never
        // waits for Nougat — allowMath:false keeps parsing fast so the book
        // is readable in minutes; math-dense PDFs get a background Nougat
        // upgrade queued after `ready` (see upgradeMathText below).
        const { text, pageCount, wordCount, extractor, authors, prepared } = await extractAndPrepare(
            absPath,
            doc.type,
            {
                allowOcr: true, // scanned books get tesseract'd (services/ocr.js)
                allowMath: false, // math handled by the background upgrade pass
                arxivId,
                onOcrProgress,
            },
            signal,
        );
        check();
        if (!text || !text.trim()) {
            throw new Error('extractor returned empty text');
        }

        doc.pageCount = pageCount;
        doc.wordCount = wordCount;
        doc.extractor = extractor;
        if (Array.isArray(authors) && authors.length && !doc.meta?.authors?.length) {
            doc.set('meta.authors', authors.slice(0, 20).map((a) => String(a).slice(0, 200)));
        }
        await doc.save();

        // Best-effort arxivId backfill for legacy imports — a duplicate-key
        // clash (soft-deleted twin, double legacy import) must never fail an
        // ingest whose extraction already succeeded.
        if (arxivId && !doc.meta?.arxivId) {
            Document.updateOne(
                { _id: doc._id },
                { $set: { 'meta.arxivId': arxivId } },
            ).catch((e) => {
                // eslint-disable-next-line no-console
                console.warn('[ingest] arxivId backfill skipped:', e.message);
            });
        }

        // ---- 2) chunking ----
        stage = 'chunking';
        doc.status = 'chunking';
        await doc.save();

        const { chunks, toc, pageMap, chunkPages } = prepared;
        if (chunks.length === 0) throw new Error('chunker produced 0 chunks');
        totalChunks = chunks.length;
        doc.toc = toc;
        doc.pageMap = pageMap;
        // eslint-disable-next-line no-console
        console.log(`[ingest] ${doc._id}: ${toc.length} chapters, ${pageMap.length} pages anchored`);

        // ---- 3+4) embed → upsert → persist, in WINDOWS (Issue 1) ----
        // A 644-page book is thousands of chunks. Working in windows of 200:
        //   - memory: only one window's vectors are alive at a time (the old
        //     code held every vector for the whole book at once)
        //   - checkpointing: each window commits to Qdrant THEN Mongo, so a
        //     crash mid-book leaves durable progress. Rows are written only
        //     after their vectors, so a Mongo row always implies a vector.
        //   - resume: on retry, windows whose rows already exist are skipped
        //     (guarded by a text-head comparison — stale chunks from an older
        //     extraction wipe and restart instead of mixing).
        stage = 'embedding';
        doc.status = 'embedding';
        doc.progress = 0.4; // parsing/OCR owned 0→0.4
        await doc.save();

        // Throttled progress writes (fire-and-forget updateOne so a slow
        // Mongo write never blocks the embedding workers, and no VersionError
        // against the `doc` instance we save at the end).
        let lastProgressWrite = 0;
        const onProgress = (done, total) => {
            const now = Date.now();
            if (signal.aborted || (now - lastProgressWrite < 1500 && done < total)) return;
            lastProgressWrite = now;
            Document.updateOne(
                { _id: doc._id },
                { $set: { progress: 0.4 + (done / total) * 0.6 } },
            ).catch(() => {});
        };

        const modelName = getModelName();
        const dim = getDim();

        // resume detection
        const existingRows = await DocumentChunk.find({ documentId: doc._id })
            .select('chunkIndex text')
            .lean();
        const existing = new Map(existingRows.map((r) => [r.chunkIndex, r.text]));
        if (existing.size > 0) {
            let compatible = true;
            for (const [idx, rowText] of existing) {
                const c = chunks[idx];
                if (!c || c.text.slice(0, 60) !== String(rowText).slice(0, 60)) {
                    compatible = false;
                    break;
                }
            }
            if (compatible) {
                // eslint-disable-next-line no-console
                console.log(
                    `[ingest] resuming ${doc._id}: ${existing.size}/${chunks.length} chunks already embedded`,
                );
            } else {
                // eslint-disable-next-line no-console
                console.warn('[ingest] stale partial chunks — wiping before re-embed');
                await deleteDocumentChunks(doc._id);
                existing.clear();
            }
        }

        const qdrant = getQdrant();
        const WINDOW = 200;
        embedded = existing.size;
        for (let w = 0; w < chunks.length; w += WINDOW) {
            const windowChunks = chunks
                .slice(w, w + WINDOW)
                .filter((c) => !existing.has(c.chunkIndex));
            if (windowChunks.length === 0) continue;

            stage = 'embedding';
            const base = embedded;
            const vectors = await embedBatch(
                windowChunks.map((c) => c.text),
                (done) => onProgress(base + done, chunks.length),
                signal,
            );
            check();
            if (vectors.length !== windowChunks.length) {
                throw new Error(
                    `embedding count mismatch: ${vectors.length} vs ${windowChunks.length} in window`,
                );
            }

            stage = 'upserting';
            const points = windowChunks.map((c, i) => ({
                id: pointIdFor(doc._id, c.chunkIndex),
                vector: vectors[i],
                payload: {
                    documentId: doc._id.toString(),
                    userId: doc.userId.toString(),
                    chunkIndex: c.chunkIndex,
                    page: chunkPages[c.chunkIndex] ?? null,
                },
            }));
            for (let s = 0; s < points.length; s += QDRANT_BATCH) {
                const batch = points.slice(s, s + QDRANT_BATCH);
                try {
                    await qdrant.upsert(modelName, { wait: true, points: batch });
                } catch (e) {
                    // one retry per batch — Qdrant blips are transient
                    await new Promise((r) => setTimeout(r, 1500));
                    await qdrant.upsert(modelName, { wait: true, points: batch });
                }
            }

            const rows = windowChunks.map((c) => ({
                documentId: doc._id,
                userId: doc.userId,
                chunkIndex: c.chunkIndex,
                text: c.text,
                tokenCount: c.tokenEstimate,
                overlapChars: c.overlapChars || 0,
                anchor: {
                    // real page when the tier knew pages; null otherwise —
                    // citation chips fall back to "source N" on null, which
                    // beats the fabricated chunkIndex/3 numbers of old
                    page: chunkPages[c.chunkIndex] ?? null,
                    paragraphIndex: c.paragraphIndex,
                },
                vectorId: pointIdFor(doc._id, c.chunkIndex),
                vectorCollection: modelName,
                embeddingModel: modelName,
                embeddingDim: dim,
            }));
            // a row that doesn't fit the schema fails the ingest: text must
            // never go missing without a word
            await DocumentChunk.insertMany(rows, { ordered: false, throwOnValidationError: true });
            check();

            embedded += windowChunks.length;
            onProgress(embedded, chunks.length);
        }

        // ---- 5) ready ----
        stage = 'finalizing';
        doc.status = 'ready';
        doc.progress = 1;
        doc.ingestFinishedAt = new Date();
        doc.ingestStage = undefined;

        // Two-pass: queue the background Nougat upgrade for math-dense PDFs
        // (or when the owner forced it — some text layers DROP their math
        // and score near zero on the density probe).
        const { mathDensity } = require('./mathserve');
        const threshold = parseFloat(process.env.MATH_DENSITY_MIN || '1.5');
        const wantsUpgrade =
            doc.type === 'pdf' &&
            extractor === 'pdf-parse' &&
            (ingestOpts.forceMath || mathDensity(text) >= threshold);
        // a fresh ingest always resets upgrade state — the fast-path text
        // just replaced whatever was there, upgraded or not
        doc.mathUpgrade = wantsUpgrade ? 'queued' : null;
        await doc.save();

        // eslint-disable-next-line no-console
        console.log(
            `[ingest] ready: ${doc._id} (${chunks.length} chunks, ${pageCount}pp)` +
                (wantsUpgrade ? ' — math upgrade queued' : ''),
        );
        if (wantsUpgrade) queueMathUpgrade(doc._id);
    } catch (err) {
        if (signal.aborted) {
            // Not a failure: the newer run (or the deletion) owns the
            // document now, its status included.
            // eslint-disable-next-line no-console
            console.log(`[ingest] ${doc._id}: stopped at ${stage}, a newer run took over`);
            return;
        }
        const where =
            stage === 'embedding' || stage === 'upserting'
                ? `${stage} (chunk ${embedded}/${totalChunks || '?'})`
                : stage;
        const detail = describeIngestError(err);
        // full forensic trail to pm2 — the truncated Document field is for
        // the UI, the logs are for us
        // eslint-disable-next-line no-console
        console.error(`[ingest] failed at ${where}:`, doc._id, detail);
        // eslint-disable-next-line no-console
        console.error(err.stack || err);
        if (Array.isArray(err?.errors)) {
            // eslint-disable-next-line no-console
            err.errors.forEach((e) => console.error('  ↳', e.code || '', e.message || e));
        }
        try {
            doc.status = 'failed';
            doc.ingestStage = stage;
            doc.ingestError = `failed at ${where}: ${detail}`.slice(0, 1000);
            doc.ingestFinishedAt = new Date();
            await doc.save();
        } catch (e2) {
            // eslint-disable-next-line no-console
            console.error('[ingest] failed to persist failure state:', e2);
        }
    }
}

// ---------------------------------------------------------------------------
// Two-pass math upgrade (Issue 3c, owner-approved AUTO)
// ---------------------------------------------------------------------------
// The fast pass made the doc readable; this pass reruns extraction through
// Nougat and swaps in math-aware text/chunks. Design constraints:
//   - ONE upgrade at a time (a serial promise chain) — parallel Nougat runs
//     would thrash the M4's GPU.
//   - The document stays `ready` and readable THROUGHOUT: everything
//     (text, chunks, toc, pageMap, vectors) is computed while the old
//     chunks still serve; the swap itself is seconds.
//   - A failed upgrade NEVER degrades the doc — it stays on fast-path text
//     with mathUpgrade='failed' and the reason in the logs.
let upgradeChain = Promise.resolve();
function queueMathUpgrade(documentId) {
    upgradeChain = upgradeChain
        .then(() => upgradeMathText(documentId))
        .catch(() => {}); // upgradeMathText handles its own errors
}

async function upgradeMathText(documentId) {
    const doc = await Document.findById(documentId);
    if (!doc || doc.deletedAt || doc.status !== 'ready') return;
    if (doc.mathUpgrade !== 'queued') return;
    const { ingestRun } = doc;
    doc.mathUpgrade = 'running';
    await doc.save();

    try {
        const { extractWithNougat } = require('./mathserve');
        const absPath = path.resolve(STORAGE_ROOT, doc.file.relativePath);

        // eslint-disable-next-line no-console
        console.log(`[math-upgrade] starting ${doc._id} (${doc.pageCount}pp)`);
        const nougat = await extractWithNougat(absPath, {});
        if (!nougat || !nougat.text?.trim()) {
            throw new Error('nougat unavailable or returned empty text');
        }

        // sanity: never replace a healthy text with a truncated neural one
        const agg = await DocumentChunk.aggregate([
            { $match: { documentId: doc._id } },
            { $group: { _id: null, len: { $sum: { $strLenCP: '$text' } } } },
        ]);
        const oldLen = agg[0]?.len || 0;
        if (oldLen > 0 && nougat.text.length < oldLen * 0.3) {
            throw new Error(
                `nougat output suspiciously short (${nougat.text.length} vs ~${oldLen} chars) — keeping fast-path text`,
            );
        }

        // ---- build everything while the old text still serves ----
        // TOC draft: the PDF's embedded outline beats nougat headings when
        // it exists (same preference as the extractor's inline path)
        let draft = (nougat.headings || []).map((title, i) => ({
            title,
            order: i,
            startParagraph: null,
            startPage: null,
        }));
        try {
            const fsp = require('fs/promises');
            const { extractPdfOutline, outlineToToc } = require('./pdfOutline');
            const buf = await fsp.readFile(absPath);
            const outline = outlineToToc(await extractPdfOutline(buf), null, doc.pageCount);
            if (outline.length > 0) draft = outline;
        } catch (e) {
            // outline is optional — nougat headings remain the draft
        }
        const { chunks, toc: newToc, pageMap, chunkPages } = await prepareIsolated({
            text: nougat.text,
            tocDraft: draft,
            pagesText: nougat.pagesText,
        });
        if (chunks.length === 0) throw new Error('chunker produced 0 chunks');

        const modelName = getModelName();
        const dim = getDim();
        // all vectors up front — a 644-page book is ~25MB of floats, fine,
        // and it keeps the swap window to seconds
        let lastLog = 0;
        const vectors = await embedBatch(chunks.map((c) => c.text), (done, total) => {
            const now = Date.now();
            if (now - lastLog > 15000 || done === total) {
                lastLog = now;
                // eslint-disable-next-line no-console
                console.log(`[math-upgrade] ${doc._id} embedding ${done}/${total}`);
            }
        });
        if (vectors.length !== chunks.length) {
            throw new Error(`embedding count mismatch: ${vectors.length} vs ${chunks.length}`);
        }

        // ---- the swap (seconds) ----
        // The file may have been processed again (or deleted) meanwhile: that
        // run's text is the newer one, and it decides about its own upgrade.
        const now = await Document.findById(documentId).select('ingestRun status deletedAt').lean();
        if (!now || now.deletedAt || now.status !== 'ready' || now.ingestRun !== ingestRun || runs.has(String(documentId))) {
            // eslint-disable-next-line no-console
            console.log(`[math-upgrade] ${doc._id}: dropped, the document changed meanwhile`);
            return;
        }
        await deleteDocumentChunks(doc._id);
        const qdrant = getQdrant();
        for (let w = 0; w < chunks.length; w += 200) {
            const windowChunks = chunks.slice(w, w + 200);
            const points = windowChunks.map((c, i) => ({
                id: pointIdFor(doc._id, c.chunkIndex),
                vector: vectors[w + i],
                payload: {
                    documentId: doc._id.toString(),
                    userId: doc.userId.toString(),
                    chunkIndex: c.chunkIndex,
                    page: chunkPages[c.chunkIndex] ?? null,
                },
            }));
            for (let s = 0; s < points.length; s += QDRANT_BATCH) {
                await qdrant.upsert(modelName, { wait: true, points: points.slice(s, s + QDRANT_BATCH) });
            }
            await DocumentChunk.insertMany(
                windowChunks.map((c) => ({
                    documentId: doc._id,
                    userId: doc.userId,
                    chunkIndex: c.chunkIndex,
                    text: c.text,
                    tokenCount: c.tokenEstimate,
                    overlapChars: c.overlapChars || 0,
                    anchor: {
                        page: chunkPages[c.chunkIndex] ?? null,
                        paragraphIndex: c.paragraphIndex,
                    },
                    vectorId: pointIdFor(doc._id, c.chunkIndex),
                    vectorCollection: modelName,
                    embeddingModel: modelName,
                    embeddingDim: dim,
                })),
                { ordered: false, throwOnValidationError: true },
            );
        }

        doc.toc = newToc;
        doc.pageMap = pageMap;
        doc.extractor = 'nougat';
        doc.wordCount = nougat.text.split(/\s+/).filter(Boolean).length;
        doc.mathUpgrade = 'done';
        await doc.save();
        // eslint-disable-next-line no-console
        console.log(
            `[math-upgrade] done ${doc._id}: ${chunks.length} chunks, toc ${newToc.length}, pageMap ${pageMap.length}`,
        );
    } catch (err) {
        // eslint-disable-next-line no-console
        console.error(`[math-upgrade] failed ${documentId}:`, describeIngestError(err));
        // eslint-disable-next-line no-console
        console.error(err.stack || err);
        await Document.updateOne(
            { _id: documentId },
            { $set: { mathUpgrade: 'failed' } },
        ).catch(() => {});
        // the doc remains ready on its fast-path text — by design
    }
}

// Delete the chunks for a document from both Mongo and Qdrant.
// Used by re-ingest and by document soft-delete.
async function deleteDocumentChunks(documentId) {
    const sample = await DocumentChunk.findOne({ documentId })
        .select('vectorCollection')
        .lean();
    const collectionName = sample?.vectorCollection;

    if (collectionName) {
        try {
            const qdrant = getQdrant();
            await qdrant.delete(collectionName, {
                wait: true,
                filter: {
                    must: [
                        {
                            key: 'documentId',
                            match: { value: documentId.toString() },
                        },
                    ],
                },
            });
        } catch (err) {
            // eslint-disable-next-line no-console
            console.error(
                '[ingest] qdrant delete failed (Mongo cleanup will still proceed):',
                err.message || err,
            );
        }
    }

    await DocumentChunk.deleteMany({ documentId });
}

// Ingest is fire-and-forget, so a server restart kills any in-flight run
// and strands its document in a processing status forever. Called on boot:
// every stuck document gets its partial chunks wiped and ingest re-kicked.
// A document that kills the process (out of memory, say) would otherwise be
// resumed on every boot forever: each resume counts an attempt, and after
// MAX_RESUMES the document is marked failed instead (Reingest resets it).
// Resumes run one at a time, so a restart doesn't start every user's books
// at once.
const MAX_RESUMES = 2;

async function resumeStuckIngests() {
    const stuck = await Document.find({
        status: { $in: ['pending', 'parsing', 'chunking', 'embedding'] },
        deletedAt: null,
    }).select('_id title status ingestAttempts');

    // Math upgrades are re-armed below in parallel with this queue.
    (async () => {
        for (const doc of stuck) {
            if ((doc.ingestAttempts || 0) >= MAX_RESUMES) {
                // eslint-disable-next-line no-console
                console.warn(`[ingest] giving up on "${doc.title}" after ${MAX_RESUMES} interrupted runs`);
                await Document.updateOne(
                    { _id: doc._id },
                    {
                        $set: {
                            status: 'failed',
                            ingestError:
                                'Reading this file was interrupted twice. Use Reingest to try again — if it keeps failing, the file may be damaged.',
                            ingestFinishedAt: new Date(),
                        },
                    },
                ).catch(() => {});
                continue;
            }
            // eslint-disable-next-line no-console
            console.warn(
                `[ingest] resuming "${doc.title}" (stuck in '${doc.status}' from a previous run)`,
            );
            await Document.updateOne({ _id: doc._id }, { $inc: { ingestAttempts: 1 } }).catch(() => {});
            // do NOT wipe chunks here (Issue 1): the pipeline reuses windows a
            // previous run already committed, and self-verifies they still
            // match the fresh extraction before trusting them
            await ingestDocument(doc._id).catch((err) => {
                // eslint-disable-next-line no-console
                console.error('[ingest] resume failed:', doc._id, err.message || err);
            });
        }
    })();

    // Two-pass: re-arm math upgrades interrupted by a restart. 'running'
    // means the process died mid-upgrade — the doc is still ready on its
    // fast-path text, so simply queue it again.
    const pendingUpgrades = await Document.find({
        mathUpgrade: { $in: ['queued', 'running'] },
        deletedAt: null,
    }).select('_id title');
    for (const doc of pendingUpgrades) {
        // eslint-disable-next-line no-console
        console.warn(`[math-upgrade] re-arming "${doc.title}" after restart`);
        // eslint-disable-next-line no-await-in-loop
        await Document.updateOne({ _id: doc._id }, { $set: { mathUpgrade: 'queued' } });
        queueMathUpgrade(doc._id);
    }
}

module.exports = {
    ingestDocument,
    cancelIngest,
    deleteDocumentChunks,
    resumeStuckIngests,
    queueMathUpgrade,
};
