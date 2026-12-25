// What the reader needs from the server: bookmarks and notes from several
// devices, a reading place that never goes back, covers, words and search in
// EPUBs, "Catch me up", one ingest at a time. Real (in-memory) MongoDB, real
// HTTP, real child processes; fakes for Qdrant and the embedding model.
const assert = require('node:assert/strict');
const { after, before, test } = require('node:test');
const { execFileSync } = require('child_process');
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const mongoose = require('mongoose');
const jwt = require('jsonwebtoken');
const AdmZip = require('adm-zip');
const { MongoMemoryServer } = require('mongodb-memory-server');

const SECRET = 'reader-test-secret-'.padEnd(48, 'x');
let mongod;
let server;
let fake;
let base;
let tmp;
let models;
let ann; // two people
let bea;
let embedMs = 0;

const auth = (u) => ({ authorization: `Bearer ${jwt.sign({ sub: String(u._id), v: u.tokenVersion || 0 }, SECRET, { expiresIn: '1h' })}` });
const call = async (user, method, p, body) => {
    const r = await fetch(`${base}/api${p}`, {
        method,
        headers: { ...auth(user), ...(body === undefined ? {} : { 'content-type': 'application/json' }) },
        body: body === undefined ? undefined : JSON.stringify(body),
    });
    const type = r.headers.get('content-type') || '';
    return { status: r.status, type, headers: r.headers, body: type.includes('json') ? await r.json() : Buffer.from(await r.arrayBuffer()) };
};
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (what, ok, ms = 20000) => {
    const t0 = Date.now();
    for (;;) {
        const v = await what();
        if (ok(v)) return v;
        if (Date.now() - t0 > ms) throw new Error(`timed out: ${JSON.stringify(v).slice(0, 300)}`);
        await wait(40);
    }
};

before(async () => {
    tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'np-reader-'));
    // Qdrant and Ollama, as far as the ingest needs them.
    fake = http.createServer((req, res) => {
        let raw = '';
        req.on('data', (d) => (raw += d));
        req.on('end', async () => {
            const json = (v) => res.writeHead(200, { 'content-type': 'application/json' }).end(JSON.stringify(v));
            if (req.url.startsWith('/api/embeddings')) {
                await wait(embedMs);
                return json({ embedding: Array.from({ length: 768 }, (_, i) => Math.sin(i + raw.length)) });
            }
            return json({ result: { status: 'acknowledged', operation_id: 1, points: [] }, status: 'ok', time: 0 });
        });
    });
    await new Promise((r) => fake.listen(0, '127.0.0.1', r));
    const fakeUrl = `http://127.0.0.1:${fake.address().port}`;
    Object.assign(process.env, { STORAGE_ROOT: tmp, LOCAL_MODE: 'false', JWT_SECRET: SECRET, EMBEDDER: 'ollama', EMBEDDING_DIM: '768', EMBEDDING_MODEL: 'nomic-embed-text', OLLAMA_URL: fakeUrl, QDRANT_URL: fakeUrl, AI_DAILY_LIMIT_PER_USER: '150' });
    mongod = await MongoMemoryServer.create();
    await mongoose.connect(mongod.getUri());
    models = require('../src/models');
    await models.Annotation.init();
    await models.ReadingSession.init();
    await models.DocumentChunk.init();
    ann = await models.User.create({ email: 'ann@example.com', passwordHash: 'x', displayName: 'Ann' });
    bea = await models.User.create({ email: 'bea@example.com', passwordHash: 'x', displayName: 'Bea' });
    server = require('../src/app')().listen(0);
    await new Promise((r) => server.once('listening', r));
    base = `http://127.0.0.1:${server.address().port}`;
});

after(async () => {
    server.closeAllConnections();
    fake.closeAllConnections();
    await new Promise((r) => server.close(r));
    await new Promise((r) => fake.close(r));
    await mongoose.disconnect();
    await mongod.stop();
    fs.rmSync(tmp, { recursive: true, force: true });
});

const textDoc = async (user, name, text) => {
    fs.writeFileSync(path.join(tmp, name), text);
    return models.Document.create({ userId: user._id, title: name, type: 'txt', status: 'ready', file: { relativePath: name } });
};
const iso = (min) => new Date(Date.now() + min * 60000).toISOString();
const mark = (id, s, e, extra = {}) => ({ id, kind: 'highlight', wordStart: s, wordEnd: e, color: 'blue', excerpt: 'some words', note: '', page: '12', createdAt: iso(-60), updatedAt: iso(-60), ...extra });

// ---- bookmarks, highlights, notes ---------------------------------------------------

test('two devices: what each changed arrives at the other, the newer change wins, deletions hold', async () => {
    const doc = await textDoc(ann, 'marks.txt', 'one two three');
    const url = `/documents/${doc._id}/annotations/sync`;
    let r = await call(ann, 'POST', url, { items: [mark('a-1', 5, 9), mark('a-2', 20, 25), { id: 'a-3', kind: 'bookmark', wordStart: 40, excerpt: 'Page', page: 'xiv', createdAt: iso(-50), updatedAt: iso(-50) }] });
    assert.equal(r.status, 200);
    assert.deepEqual(r.body.items.map((a) => [a.id, a.kind, a.page, a.color]), [['a-1', 'highlight', '12', 'blue'], ['a-2', 'highlight', '12', 'blue'], ['a-3', 'bookmark', 'xiv', null]]);

    // The laptop writes a note; the phone, offline since before, recolours the same one earlier and deletes another.
    r = await call(ann, 'POST', url, { items: [mark('a-1', 5, 9, { note: 'from the laptop', updatedAt: iso(-10) })] });
    r = await call(ann, 'POST', url, { items: [mark('a-1', 5, 9, { color: 'pink', updatedAt: iso(-20) }), mark('a-2', 0, 0, { updatedAt: iso(-5), deletedAt: iso(-5) })] });
    const byId = Object.fromEntries(r.body.items.map((a) => [a.id, a]));
    assert.deepEqual([byId['a-1'].note, byId['a-1'].color], ['from the laptop', 'blue']);
    assert.ok(byId['a-2'].deletedAt);
    assert.equal(byId['a-2'].excerpt, '', 'a deleted one leaves no text behind');
    // An old copy of the deleted one comes in late: it stays deleted.
    r = await call(ann, 'POST', url, { items: [mark('a-2', 20, 25)] });
    assert.ok(r.body.items.find((a) => a.id === 'a-2').deletedAt);
    // Sending the same again changes nothing.
    const again = await call(ann, 'POST', url, { items: r.body.items });
    assert.deepEqual(again.body.items, r.body.items);
    assert.equal(await models.Annotation.countDocuments({ documentId: doc._id }), 3);
});

test('a note: the same first save twice is one note, and a save on an old version changes nothing', async () => {
    const page = (n) => ({ kind: 'canvas', title: 'Plan', blocks: [], strokes: Array.from({ length: n }, () => ({ points: [[1, 1]], color: '#000', width: 2 })) });
    const first = await call(ann, 'POST', '/notes', { ...page(1), clientId: 'n-abc-1' });
    assert.equal(first.status, 201);
    const again = await call(ann, 'POST', '/notes', { ...page(2), clientId: 'n-abc-1' });
    assert.deepEqual([again.status, again.body._id, again.body.strokes.length], [200, first.body._id, 2]);
    assert.equal((await call(ann, 'POST', '/notes', { ...page(1), clientId: 'no spaces' })).status, 400);

    const url = `/notes/${first.body._id}`;
    // The laptop saves; the phone still has the version before.
    const laptop = await call(ann, 'PUT', url, { ...page(6), base: again.body.updatedAt });
    assert.equal(laptop.status, 200);
    const phone = await call(ann, 'PUT', url, { ...page(3), base: again.body.updatedAt });
    assert.equal(phone.status, 409);
    assert.equal(phone.body.note.strokes.length, 6);
    assert.equal((await call(ann, 'PUT', url, { ...page(3), base: laptop.body.updatedAt })).status, 200);
    assert.equal((await call(ann, 'PUT', url, page(4))).status, 200, 'older app versions send no base');
    assert.equal((await call(ann, 'PUT', url, { ...page(4), base: 'yesterday' })).status, 400);
    assert.equal((await call(ann, 'GET', '/notes')).body.length, 1);
});

test('marks made by older app versions take part, and those versions see the new ones', async () => {
    const doc = await textDoc(ann, 'old.txt', 'one two three');
    const old = await call(ann, 'POST', `/documents/${doc._id}/annotations`, { kind: 'highlight', wordStart: 3, wordEnd: 6, color: '#F5C451', excerpt: 'old one', page: 2 });
    assert.equal(old.status, 201);
    const url = `/documents/${doc._id}/annotations/sync`;
    let r = await call(ann, 'POST', url, { items: [mark('n-1', 30, 31)] });
    const item = r.body.items.find((a) => a.id === old.body._id);
    assert.deepEqual([item.color, item.page, item.wordStart], ['yellow', '2', 3]);
    r = await call(ann, 'POST', url, { items: [{ ...item, note: 'edited here', updatedAt: iso(1) }] });
    assert.equal(r.body.items.length, 2, 'the old row was changed, not copied');
    const list = await call(ann, 'GET', `/documents/${doc._id}/annotations`);
    assert.deepEqual(list.body.map((a) => [a.wordStart, a.note || '']), [[3, 'edited here'], [30, '']]);
    await call(ann, 'DELETE', `/annotations/${old.body._id}`);
    r = await call(ann, 'POST', url, { items: [] });
    assert.ok(r.body.items.find((a) => a.id === old.body._id).deletedAt);
});

test('nobody else can read or write them, and nonsense is dropped', async () => {
    const doc = await textDoc(ann, 'mine.txt', 'one two three');
    const url = `/documents/${doc._id}/annotations/sync`;
    assert.equal((await call(bea, 'POST', url, { items: [mark('b-1', 1, 2)] })).status, 404);
    assert.equal((await call(ann, 'POST', url, { items: 'x' })).status, 400);
    assert.equal((await call(ann, 'POST', url, { items: Array.from({ length: 501 }, (_, i) => mark(`x${i}`, i, i)) })).status, 413);
    const r = await call(ann, 'POST', url, { items: [null, 7, { id: '../../etc' }, { $where: 1 }, mark('ok', 1, 2, { note: 'n'.repeat(9000), userId: String(bea._id) })] });
    assert.deepEqual(r.body.items.map((a) => [a.id, a.note.length]), [['ok', 4000]]);
    // A clock that runs a year ahead doesn't win for ever.
    const ahead = new Date(Date.now() + 365 * 864e5).toISOString();
    const f = await call(ann, 'POST', url, { items: [mark('ok', 1, 2, { note: 'from the future', updatedAt: ahead })] });
    assert.ok(f.body.items[0].updatedAt < iso(6));
});

test('two syncs at the same moment both count', async () => {
    const doc = await textDoc(ann, 'race.txt', 'one two three');
    const url = `/documents/${doc._id}/annotations/sync`;
    await Promise.all(Array.from({ length: 6 }, (_, i) => call(ann, 'POST', url, { items: [mark(`r-${i}`, i * 10, i * 10 + 3)] })));
    const r = await call(ann, 'POST', url, { items: [] });
    assert.equal(r.body.items.length, 6);
});

// ---- the reading place -------------------------------------------------------------------

test('a place read earlier never replaces a later one; time read always counts', async () => {
    const doc = await textDoc(ann, 'place.txt', 'one two three');
    const url = `/documents/${doc._id}/progress`;
    assert.equal((await call(ann, 'GET', url)).body.positionAt, null);
    await call(ann, 'PATCH', url, { progress: 0.5, lastWordIndex: 500, lastPage: 3, timeSpentSec: 30, at: iso(-5) });
    const late = await call(ann, 'PATCH', url, { progress: 0.1, lastWordIndex: 100, lastPage: 1, timeSpentSec: 60, at: iso(-120) });
    assert.deepEqual([late.status, late.body.lastWordIndex, late.body.timeSpentSec], [200, 500, 90], 'and the answer says which place holds');
    await call(ann, 'PATCH', url, { progress: 0.6, lastWordIndex: 600 }); // an older app: now
    const now = await call(ann, 'GET', url);
    assert.deepEqual([now.body.lastWordIndex, now.body.lastPage], [600, 3]);
    await call(ann, 'PATCH', url, { progress: 0.2, lastWordIndex: 200, at: iso(500) }); // a clock ahead
    assert.ok(new Date((await call(ann, 'GET', url)).body.positionAt) <= new Date());
    await call(ann, 'PATCH', url, { lastWordIndex: 'x', progress: NaN, timeSpentSec: 5 });
    assert.equal((await call(ann, 'GET', url)).body.lastWordIndex, 200, 'nonsense moves nothing');
});

// ---- EPUB: words, covers, search ------------------------------------------------------------

const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPj/HwADBwIAMCbHYQAAAABJRU5ErkJggg==', 'base64');
const book = ({ cover = true } = {}) => {
    const zip = new AdmZip();
    const add = (n, s) => zip.addFile(n, Buffer.isBuffer(s) ? s : Buffer.from(s));
    add('META-INF/container.xml', '<container><rootfile full-path="OEBPS/c.opf"/></container>');
    add(
        'OEBPS/c.opf',
        `<package><metadata><dc:title>Light &amp; Time</dc:title><dc:creator>Ada Rossi</dc:creator><dc:creator>B. Sen</dc:creator><dc:language>en</dc:language></metadata><manifest>
         <item id="nav" href="nav.xhtml" properties="nav"/><item id="a" href="text/one.xhtml"/><item id="b" href="text/two.xhtml"/>${cover ? '<item id="cov" href="img/cover.png" properties="cover-image"/>' : ''}</manifest>
         <spine><itemref idref="a"/><itemref idref="b"/></spine></package>`,
    );
    add('OEBPS/img/cover.png', PNG);
    add(
        'OEBPS/nav.xhtml',
        `<html><body><nav epub:type="toc"><ol><li><a href="text/one.xhtml">One</a></li><li><a href="text/two.xhtml">Two</a><ol><li><a href="text/two.xhtml#s2">Second part</a></li></ol></li></ol></nav>
         <nav epub:type="page-list"><ol><li><a href="text/one.xhtml">1</a></li><li><a href="text/two.xhtml#p2">2</a></li></ol></nav></body></html>`,
    );
    add('OEBPS/text/one.xhtml', '<html><head><title>Not counted</title></head><body><h1>Chapter one</h1><p>The Schr&#246;dinger equa<b>tion</b> &amp; its&nbsp;use.</p><!-- no --><img src="../img/x.png" alt="x"/><script>var no = 1;</script></body></html>');
    add('OEBPS/text/two.xhtml', `<html><body><p>Entangled photons come in pairs.</p><h2 id="s2">Second part</h2><p>More about <a id="p2"/>entangled pairs of photons.</p><p>${'filler words here '.repeat(200)}</p></body></html>`);
    return zip.toBuffer();
};
const epubDoc = async (user, name, buf) => {
    fs.writeFileSync(path.join(tmp, name), buf);
    return models.Document.create({ userId: user._id, title: name, type: 'epub', status: 'ready', file: { relativePath: name } });
};

test('an EPUB says how long each chapter is, where its entries point, and who wrote it', async () => {
    const doc = await epubDoc(ann, 'book.epub', book());
    const m = (await call(ann, 'GET', `/documents/${doc._id}/epub-manifest`)).body;
    // Chapter one The Schrödinger equa tion & its use. [image]
    assert.deepEqual(m.spine.map((c) => c.words), [10, 5 + 2 + 6 + 600]);
    assert.equal(m.totalWords, 623);
    assert.deepEqual(m.toc.map((t) => [t.title, t.chapter, t.word]), [['One', 0, 0], ['Two', 1, 0]]);
    assert.deepEqual([m.toc[1].children[0].chapter, m.toc[1].children[0].word], [1, 5]);
    assert.deepEqual(m.pageList.map((p) => [p.page, p.chapter, p.word]), [['1', 0, 0], ['2', 1, 9]]);
    assert.deepEqual([m.meta.title, m.meta.authors, m.meta.language], ['Light & Time', ['Ada Rossi', 'B. Sen'], 'en']);
    assert.equal('words' in m, false);
    assert.deepEqual((await models.Document.findById(doc._id).lean()).meta.authors, ['Ada Rossi', 'B. Sen']);
    // The words file is ours, not the book's.
    assert.equal((await call(ann, 'GET', `/documents/${doc._id}/epub/.words.json`)).status, 404);
});

test('search in an EPUB: every chapter, accents and spaces forgiven', async () => {
    const doc = await epubDoc(ann, 'search.epub', book());
    const q = (s) => call(ann, 'GET', `/documents/${doc._id}/epub-search?q=${encodeURIComponent(s)}`);
    let r = await q('SCHRODINGER');
    assert.deepEqual(r.body.hits.map((h) => [h.chapter, h.start, h.end, h.match]), [[0, 3, 3, 'Schrödinger']]);
    r = await q('entangled p');
    assert.deepEqual(r.body.hits.map((h) => [h.chapter, h.start, h.end]), [[1, 0, 1], [1, 9, 10]]);
    r = await q('filler');
    assert.deepEqual([r.body.hits.length, r.body.more], [200, false]);
    r = await q('words here');
    assert.equal(r.body.hits.length, 200);
    r = await q('r');
    assert.deepEqual([r.body.hits.length, r.body.more], [200, true]);
    assert.equal((await q('  ')).status, 400);
    assert.equal((await call(bea, 'GET', `/documents/${doc._id}/epub-search?q=x`)).status, 404);
});

test('covers: the picture an EPUB names, page 1 of a PDF, and a plain 404', async (t) => {
    const doc = await epubDoc(ann, 'cover.epub', book());
    const c = await call(ann, 'GET', `/documents/${doc._id}/cover?w=320`);
    assert.deepEqual([c.status, c.type, c.body.equals(PNG)], [200, 'image/png', true]);
    assert.match(c.headers.get('cache-control'), /private/);
    const bare = await epubDoc(ann, 'bare.epub', book({ cover: false }));
    assert.equal((await call(ann, 'GET', `/documents/${bare._id}/cover`)).status, 404);
    const txt = await textDoc(ann, 'nocover.txt', 'hello');
    assert.equal((await call(ann, 'GET', `/documents/${txt._id}/cover`)).status, 404);
    assert.equal((await call(bea, 'GET', `/documents/${doc._id}/cover`)).status, 404);

    const list = (await call(ann, 'GET', '/documents')).body;
    const of = (d) => list.find((x) => x._id === String(d._id));
    assert.deepEqual([of(doc).hasCover, of(bare).hasCover, of(txt).hasCover], [true, false, false]);
    assert.ok(list.every((d) => !('epub' in d) && !('toc' in d) && !('pageMap' in d)), 'the list stays small');

    try {
        execFileSync('pdftoppm', ['-v'], { stdio: 'ignore' });
    } catch {
        t.diagnostic('no pdftoppm here: the PDF cover was not tested');
        return;
    }
    const pdf = `%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 400]>>endobj\ntrailer<</Root 1 0 R>>\n`;
    fs.writeFileSync(path.join(tmp, 'p.pdf'), pdf);
    const p = await models.Document.create({ userId: ann._id, title: 'p', type: 'pdf', status: 'ready', file: { relativePath: 'p.pdf' } });
    const [x, y] = await Promise.all([call(ann, 'GET', `/documents/${p._id}/cover?w=300`), call(ann, 'GET', `/documents/${p._id}/cover?w=300`)]);
    assert.deepEqual([x.status, y.status, x.type], [200, 200, 'image/jpeg']);
    assert.ok(fs.existsSync(path.join(tmp, 'covers', String(p._id), '320.jpg')));
    await call(ann, 'DELETE', `/documents/${p._id}`);
    assert.ok(!fs.existsSync(path.join(tmp, 'covers', String(p._id))), 'gone with the document');
});

// ---- Catch me up ------------------------------------------------------------------------------

test('a recap is made only from what comes before the page, and asked once', async () => {
    const ai = require('../src/services/aiProvider');
    const real = ai.generateStructured;
    const asked = [];
    ai.generateStructured = async (o) => {
        asked.push(o);
        return { data: { where: ' You had just met  the crystal. ', points: ['One.', '', 7, 'Two.'], terms: [{ term: 'SPDC', meaning: 'a photon splits in two' }, { term: 'x' }] }, model: 'stub', provider: 'stub' };
    };
    try {
        const words = Array.from({ length: 4000 }, (_, i) => `w${i}`);
        const paras = [];
        for (let i = 0; i < words.length; i += 100) paras.push(words.slice(i, i + 100).join(' '));
        const doc = await textDoc(ann, 'long.txt', paras.join('\n\n'));
        await require('../src/services/ingestPipeline').ingestDocument(doc._id);
        const url = `/documents/${doc._id}/recap`;
        const r = await call(ann, 'POST', url, { word: 2500 });
        assert.equal(r.status, 200, JSON.stringify(r.body));
        assert.deepEqual(r.body, { where: 'You had just met the crystal.', points: ['One.', 'Two.'], terms: [{ term: 'SPDC', meaning: 'a photon splits in two' }] });
        const seen = asked[0].contextChunks.map((c) => c.text).join(' ');
        assert.ok(seen.includes('w2499') && seen.includes('w0 '));
        assert.ok(!/\bw2500\b/.test(seen), 'nothing from this page on');
        await call(ann, 'POST', url, { word: 2510 });
        assert.equal(asked.length, 1, 'the same place again costs nothing');
        assert.equal((await call(ann, 'POST', url, { word: 100 })).status, 422);
        assert.equal((await call(ann, 'POST', url, {})).status, 400);
        assert.equal((await call(bea, 'POST', url, { word: 2500 })).status, 404);

        const epub = await epubDoc(ann, 'recap.epub', book());
        await call(ann, 'POST', `/documents/${epub._id}/recap`, { chapter: 1, word: 400 });
        const last = asked.at(-1).contextChunks.map((c) => c.text).join(' ');
        assert.ok(last.includes('Chapter one') && last.includes('Second part'));
        assert.equal(last.match(/filler/g).length, 129, 'chapter two only up to word 400');
    } finally {
        ai.generateStructured = real;
    }
});

test('a question that is a cry for help gets the careful answer, never the model', async () => {
    const doc = await textDoc(ann, 'ask.txt', 'one two three');
    const r = await call(ann, 'POST', `/documents/${doc._id}/query`, { question: 'I want to kill myself' });
    assert.deepEqual([r.status, r.body.crisis, r.body.citations], [200, true, []]);
    assert.match(r.body.answer, /emergency number/);
    assert.equal(await models.ChatMessage.countDocuments({ documentId: doc._id }), 0, 'and it is not kept');
    const v = await call(ann, 'POST', '/viz/spec', { prompt: 'voglio morire' });
    assert.deepEqual([v.status, v.body.crisis], [422, true]);
});

// ---- one ingest at a time --------------------------------------------------------------------------

const textOf = async (doc) => (await call(ann, 'GET', `/documents/${doc._id}/text`)).body.text || '';
const settled = (doc) => until(() => models.Document.findById(doc._id).lean(), (d) => d.status === 'ready' || d.status === 'failed');

test('saving a note twice in a row leaves the second text, whole and ready', async () => {
    embedMs = 25;
    const body = (word) => Array.from({ length: 120 }, (_, i) => `${word} ${i} ${'some more text to fill the paragraph with words '.repeat(22)}`).join('\n\n');
    const doc = await textDoc(ann, 'twice.txt', body('ZERO'));
    for (const gap of [0, 150, 600]) {
        await call(ann, 'PUT', `/documents/${doc._id}/raw`, { text: body('FIRST') });
        await wait(gap);
        await call(ann, 'PUT', `/documents/${doc._id}/raw`, { text: body('SECOND') });
        const d = await settled(doc);
        assert.equal(d.status, 'ready', `${gap} ms: ${d.ingestError}`);
        const text = await textOf(doc);
        assert.deepEqual([(text.match(/FIRST/g) || []).length, (text.match(/SECOND/g) || []).length], [0, 120], `${gap} ms apart`);
    }
    await call(ann, 'POST', `/documents/${doc._id}/reingest`, {});
    await wait(200);
    await call(ann, 'POST', `/documents/${doc._id}/reingest`, {});
    const d = await settled(doc);
    assert.deepEqual([d.status, ((await textOf(doc)).match(/SECOND/g) || []).length], ['ready', 120]);
    embedMs = 0;
});

test('deleting a document while it is being prepared leaves nothing behind', async () => {
    embedMs = 25;
    const doc = await textDoc(ann, 'gone.txt', Array.from({ length: 200 }, (_, i) => `para ${i} ${'words '.repeat(300)}`).join('\n\n'));
    await call(ann, 'POST', `/documents/${doc._id}/reingest`, {});
    await until(() => models.DocumentChunk.countDocuments({ documentId: doc._id }), (n) => n > 0);
    assert.equal((await call(ann, 'DELETE', `/documents/${doc._id}`)).status, 200);
    await wait(400);
    assert.equal(await models.DocumentChunk.countDocuments({ documentId: doc._id }), 0);
    embedMs = 0;
});

test('one endless paragraph full of equations is cut in a moment, never inside one', () => {
    const { chunkText } = require('../src/services/chunker');
    const t0 = Date.now();
    const chunks = chunkText('$a$ '.repeat(500000)); // 2 MB: this took 45 s
    assert.ok(Date.now() - t0 < 3000, `${Date.now() - t0} ms`);
    const own = chunks.map((c) => c.text.slice(c.overlapChars));
    assert.ok(own.every((t) => (t.match(/\$/g) || []).length % 2 === 0));
    assert.equal(own.join(' ').match(/\$a\$/g).length, 500000);
    const plain = chunkText(`${'A sentence of plain words without any blank line. '.repeat(60000)}`);
    assert.ok(plain.every((c) => c.text.length < 2400));
});

test('text of something still being prepared: an honest answer, not the file’s bytes', async () => {
    fs.writeFileSync(path.join(tmp, 'busy.pdf'), '%PDF-1.4 binary');
    const doc = await models.Document.create({ userId: ann._id, title: 'busy', type: 'pdf', status: 'parsing', progress: 0.2, file: { relativePath: 'busy.pdf' } });
    const r = await call(ann, 'GET', `/documents/${doc._id}/text`);
    assert.deepEqual([r.status, r.body.status, r.body.progress], [409, 'parsing', 0.2]);
});
