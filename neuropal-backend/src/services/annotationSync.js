const { Annotation } = require('../models');
const { keyedQueue, FULL } = require('../utils/keyedQueue');

// Bookmarks, highlights and notes from several devices (docs/READER-UX.md §6).
// A device sends what it changed since its last sync, deletions included, and
// gets the whole merged list back. The rules are packages/reader's, vendored:
// merge by id, the newest change wins, a deletion wins a tie.

const MAX_ITEMS = 500; // per request; a device with more sends them in parts
const MAX_LIVE = 5000; // per document
const KEEP_DELETED_DAYS = 180;
const SKEW_MS = 5 * 60 * 1000;

let core = null;
const reader = () => (core ||= import('../vendor/reader/index.js'));

// One sync at a time per person and document: it reads, merges and writes.
const queue = keyedQueue({ maxPending: 10 });

const iso = (d) => (d ? new Date(d).toISOString() : null);

function toItem(row) {
    return {
        id: row.clientId || String(row._id),
        kind: row.kind,
        wordStart: row.wordStart,
        wordEnd: row.wordEnd,
        color: row.color,
        excerpt: row.excerpt || '',
        note: row.note || '',
        page: row.pageLabel || (row.page != null ? String(row.page) : null),
        createdAt: iso(row.createdAt),
        updatedAt: iso(row.changedAt || row.updatedAt || row.createdAt),
        deletedAt: iso(row.deletedAt),
    };
}

// A device whose clock runs ahead must not win every later merge.
function notFuture(item, now) {
    const limit = new Date(now.getTime() + SKEW_MS).toISOString();
    const at = now.toISOString();
    const fix = (t) => (t && t > limit ? at : t);
    return { ...item, createdAt: fix(item.createdAt), updatedAt: fix(item.updatedAt), deletedAt: fix(item.deletedAt) };
}

async function syncAnnotations(userId, documentId, incoming) {
    const result = await queue.run(`${userId}:${documentId}`, () => sync(userId, documentId, incoming));
    if (result === FULL) {
        const err = new Error('too many syncs at once, try again in a moment');
        err.status = 429;
        err.expose = true;
        throw err;
    }
    return result;
}

async function sync(userId, documentId, incoming) {
    const { normalizeAnnotation, newerAnnotation, sortAnnotations } = await reader();
    const now = new Date();
    const own = { userId, documentId };
    await Annotation.deleteMany({
        ...own,
        deletedAt: { $lt: new Date(now.getTime() - KEEP_DELETED_DAYS * 24 * 3600 * 1000) },
    });
    const rows = await Annotation.find(own).lean();
    const byId = new Map(); // id → { item, row }
    let live = 0;
    for (const row of rows) {
        const item = normalizeAnnotation(toItem(row));
        if (!item) continue;
        byId.set(item.id, { item, row });
        if (!item.deletedAt) live += 1;
    }

    const writes = [];
    for (const raw of incoming) {
        const clean = normalizeAnnotation(raw);
        if (!clean) continue; // not an annotation: nothing to keep
        const item = normalizeAnnotation(notFuture(clean, now));
        const have = byId.get(item.id);
        if (have && newerAnnotation(have.item, item) === have.item) continue;
        if (!have && !item.deletedAt) {
            if (live >= MAX_LIVE) continue;
            live += 1;
        }
        const set = {
            kind: item.kind,
            wordStart: item.wordStart,
            wordEnd: item.wordEnd,
            color: item.color || undefined,
            excerpt: item.excerpt,
            note: item.note,
            pageLabel: item.page || undefined,
            changedAt: new Date(item.updatedAt),
            deletedAt: item.deletedAt ? new Date(item.deletedAt) : null,
        };
        const unset = {};
        for (const k of ['color', 'pageLabel']) {
            if (set[k] === undefined) {
                delete set[k];
                unset[k] = 1;
            }
        }
        if (item.deletedAt || (have && have.row && have.row.page != null)) unset.page = 1;
        const update = { $set: set, ...(Object.keys(unset).length ? { $unset: unset } : {}) };
        if (have && have.row && !have.row.clientId) {
            writes.push({ updateOne: { filter: { _id: have.row._id, ...own }, update } });
        } else {
            writes.push({
                updateOne: {
                    filter: { ...own, clientId: item.id },
                    update: { ...update, $setOnInsert: { createdAt: new Date(item.createdAt) } },
                    upsert: true,
                },
            });
        }
        byId.set(item.id, { item, row: have ? have.row : null });
    }
    if (writes.length) await Annotation.bulkWrite(writes, { ordered: false });
    return sortAnnotations([...byId.values()].map((x) => x.item));
}

module.exports = { syncAnnotations, MAX_ITEMS };
