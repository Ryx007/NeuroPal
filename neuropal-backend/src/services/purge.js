const fs = require('fs/promises');
const path = require('path');

const { Document, ReadingSession, ChatMessage, Annotation, Note } = require('../models');
const { deleteDocumentChunks } = require('./ingestPipeline');

// "Deleted" means gone: 30 days after a document or a note was deleted (time
// to change one's mind), everything about it is removed for good: the file,
// its text and vectors, the questions asked about it, its marks and the
// reading place. Runs a minute after the server starts and then once a day.
// It also clears files that belong to nothing: uploads that broke off, EPUBs
// whose unpacking was stopped half way.

const DAY = 24 * 3600 * 1000;
const KEEP_DAYS = 30;
const root = () => path.resolve(process.env.STORAGE_ROOT || './storage');
const ID = /^[a-f0-9]{24}$/;

// Inside the storage folder, or null (paths come from the database).
function inStorage(relativePath) {
    if (!relativePath) return null;
    const abs = path.resolve(root(), relativePath);
    const rel = path.relative(root(), abs);
    return rel && !rel.startsWith('..') && !path.isAbsolute(rel) ? abs : null;
}

const remove = (p) => fs.rm(p, { recursive: true, force: true }).catch(() => {});
const list = (dir) => fs.readdir(dir, { withFileTypes: true }).catch(() => []);

/** What is made from a document and can be made again: unpacked EPUB, page pictures, covers. */
async function removeDerived(docId) {
    const id = String(docId);
    await Promise.all([remove(path.join(root(), 'pages', id)), remove(path.join(root(), 'covers', id))]);
    for (const e of await list(path.join(root(), 'epub'))) {
        if (e.name === id || e.name.startsWith(`${id}.`)) await remove(path.join(root(), 'epub', e.name));
    }
}

async function purgeDocument(doc) {
    const documentId = doc._id;
    await deleteDocumentChunks(documentId);
    await Promise.all([
        ReadingSession.deleteMany({ documentId }),
        ChatMessage.deleteMany({ documentId }),
        Annotation.deleteMany({ documentId }),
        // A note is the person's own writing: it stays, no longer tied to it.
        Note.updateMany({ documentId }, { $set: { documentId: null } }),
    ]);
    await removeDerived(documentId);
    const file = inStorage(doc.file?.relativePath);
    if (file && !(await Document.exists({ _id: { $ne: documentId }, 'file.relativePath': doc.file.relativePath }))) {
        await fs.rm(file, { force: true });
    }
    await Document.deleteOne({ _id: documentId });
}

async function purgeOnce(now = Date.now()) {
    const before = new Date(now - KEEP_DAYS * DAY);
    const done = { documents: 0, notes: 0, files: 0, folders: 0 };

    const docs = await Document.find({ deletedAt: { $ne: null, $lt: before } }).select('file').limit(500).lean();
    for (const doc of docs) {
        try {
            await purgeDocument(doc); // eslint-disable-line no-await-in-loop
            done.documents += 1;
        } catch (err) {
            // Qdrant down, a disk error: the row is still there, tomorrow again
            // eslint-disable-next-line no-console
            console.error('[purge] document kept for the next run:', err.message || err);
        }
    }
    done.notes = (await Note.deleteMany({ deletedAt: { $ne: null, $lt: before } })).deletedCount;

    // Uploads without a document. A day old, so none that is arriving now.
    const uploads = path.join(root(), 'documents');
    for (const user of await list(uploads)) {
        if (!user.isDirectory() || !ID.test(user.name)) continue;
        for (const f of await list(path.join(uploads, user.name))) {
            if (!f.isFile()) continue;
            const abs = path.join(uploads, user.name, f.name);
            const st = await fs.stat(abs).catch(() => null);
            if (!st || now - st.mtimeMs < DAY) continue;
            if (await Document.exists({ 'file.relativePath': path.posix.join('documents', user.name, f.name) })) continue;
            await fs.rm(abs, { force: true });
            done.files += 1;
        }
    }
    // What was made from documents that are gone, and halves of stopped work.
    for (const kind of ['epub', 'pages', 'covers']) {
        for (const e of await list(path.join(root(), kind))) {
            const id = e.name.slice(0, 24);
            if (!ID.test(id)) continue;
            const abs = path.join(root(), kind, e.name);
            const st = await fs.stat(abs).catch(() => null);
            if (!st || now - st.mtimeMs < DAY) continue;
            const half = e.name.length > 24;
            if (!half && (await Document.exists({ _id: id, deletedAt: null }))) continue;
            await remove(abs);
            done.folders += 1;
        }
    }
    return done;
}

function startPurge() {
    const run = () =>
        purgeOnce()
            .then((d) => {
                // eslint-disable-next-line no-console
                if (Object.values(d).some(Boolean)) console.log('[purge]', JSON.stringify(d));
            })
            // eslint-disable-next-line no-console
            .catch((err) => console.error('[purge] failed (next try tomorrow):', err.message || err));
    setTimeout(run, 60 * 1000).unref();
    setInterval(run, DAY).unref();
}

module.exports = { purgeOnce, startPurge, removeDerived };
