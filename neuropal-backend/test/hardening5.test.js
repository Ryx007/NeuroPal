// Round 5: what the review of the server found. Each test fails on the code
// before it. Real (in-memory) MongoDB, real HTTP, real child processes.
const assert = require('node:assert/strict');
const { after, before, test } = require('node:test');
const fs = require('fs');
const http = require('http');
const net = require('net');
const os = require('os');
const path = require('path');
const zlib = require('zlib');
const mongoose = require('mongoose');
const jwt = require('jsonwebtoken');
const AdmZip = require('adm-zip');
const { MongoMemoryServer } = require('mongodb-memory-server');

const SECRET = 'hardening5-secret-'.padEnd(48, 'x');
let mongod;
let server;
let fake;
let base;
let tmp;
let m;
let ann;
let ai;
let realAnswer;

const token = () => `Bearer ${jwt.sign({ sub: String(ann._id), v: ann.tokenVersion || 0 }, SECRET, { expiresIn: '1h' })}`;
const call = async (method, p, body) => {
    const r = await fetch(`${base}/api${p}`, {
        method,
        headers: { authorization: token(), ...(body === undefined ? {} : { 'content-type': 'application/json' }) },
        body: body === undefined ? undefined : JSON.stringify(body),
    });
    const type = r.headers.get('content-type') || '';
    return { status: r.status, body: type.includes('json') ? await r.json() : Buffer.from(await r.arrayBuffer()) };
};
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const DAY = 24 * 3600 * 1000;

before(async () => {
    tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'np-hard5-'));
    fake = http.createServer((req, res) => {
        req.resume();
        req.on('end', () => {
            res.writeHead(200, { 'content-type': 'application/json' });
            res.end(JSON.stringify(req.url.startsWith('/api/embeddings') ? { embedding: Array(768).fill(0.1) } : { result: [], status: 'ok', time: 0 }));
        });
    });
    await new Promise((r) => fake.listen(0, '127.0.0.1', r));
    const url = `http://127.0.0.1:${fake.address().port}`;
    Object.assign(process.env, { STORAGE_ROOT: tmp, LOCAL_MODE: 'false', JWT_SECRET: SECRET, EMBEDDER: 'ollama', EMBEDDING_DIM: '768', OLLAMA_URL: url, QDRANT_URL: url, AI_DAILY_LIMIT_PER_USER: '500', AI_PROVIDER: 'gemini', GEMINI_API_KEY: 'test' });
    // the model, for the routes that take it apart on import
    ai = require('../src/services/aiProvider');
    realAnswer = ai.generateAnswer;
    ai.generateAnswer = (o) => ai.__stub(o);
    ai.__stub = async () => ({ answer: 'ok', citations: [], model: 'stub', provider: 'stub' });
    mongod = await MongoMemoryServer.create();
    await mongoose.connect(mongod.getUri());
    m = require('../src/models');
    ann = await m.User.create({ email: 'ann5@example.com', passwordHash: 'x' });
    server = require('../src/app')().listen(0);
    await new Promise((r) => server.once('listening', r));
    base = `http://127.0.0.1:${server.address().port}`;
});

after(async () => {
    ai.generateAnswer = realAnswer;
    server.closeAllConnections();
    fake.closeAllConnections();
    await new Promise((r) => server.close(r));
    await new Promise((r) => fake.close(r));
    await mongoose.disconnect();
    await mongod.stop();
    fs.rmSync(tmp, { recursive: true, force: true });
});

const userDir = () => path.join(tmp, 'documents', String(ann._id));
const textDoc = async (name, text, extra = {}) => {
    fs.mkdirSync(userDir(), { recursive: true });
    const relativePath = path.posix.join('documents', String(ann._id), name);
    fs.writeFileSync(path.join(tmp, relativePath), text);
    return m.Document.create({ userId: ann._id, title: name, type: 'txt', status: 'ready', file: { relativePath }, ...extra });
};

test('deleted means gone: after 30 days the file, the questions, the marks; not a day earlier', async () => {
    const { purgeOnce } = require('../src/services/purge');
    const doc = await textDoc('gone.txt', 'text');
    const keep = await textDoc('keep.txt', 'text');
    for (const d of [doc, keep]) {
        await m.ChatMessage.create({ userId: ann._id, documentId: d._id, threadId: 't', role: 'user', content: 'a private question' });
        await m.Annotation.create({ userId: ann._id, documentId: d._id, kind: 'bookmark', wordStart: 1, wordEnd: 1 });
    }
    const note = await m.Note.create({ userId: ann._id, documentId: doc._id, kind: 'typed', title: 'mine', contentMarkdown: 'my own words' });
    const oldNote = await m.Note.create({ userId: ann._id, kind: 'typed', title: 'old', deletedAt: new Date(Date.now() - 31 * DAY) });
    fs.mkdirSync(path.join(tmp, 'pages', String(doc._id)), { recursive: true });

    assert.equal((await call('GET', `/documents/${doc._id}/chat`)).body.length, 1);
    assert.equal((await call('DELETE', `/documents/${doc._id}`)).status, 200);
    assert.equal((await call('GET', `/documents/${doc._id}/chat`)).status, 404, 'its questions are not served any more');
    assert.ok(!fs.existsSync(path.join(tmp, 'pages', String(doc._id))), 'pictures of its pages go at once');

    await purgeOnce(Date.now() + 29 * DAY);
    const file = path.join(tmp, doc.file.relativePath);
    assert.ok(fs.existsSync(file) && (await m.Document.exists({ _id: doc._id })), 'still there on day 29');
    await purgeOnce(Date.now() + 31 * DAY);
    assert.ok(!fs.existsSync(file));
    assert.equal(await m.Document.countDocuments({ _id: doc._id }), 0);
    assert.equal(await m.ChatMessage.countDocuments({ documentId: doc._id }), 0);
    assert.equal(await m.Annotation.countDocuments({ documentId: doc._id }), 0);
    const mine = await m.Note.findById(note._id).lean();
    assert.deepEqual([mine.contentMarkdown, mine.documentId], ['my own words', null], 'the person’s own note stays');
    assert.equal(await m.Note.countDocuments({ _id: oldNote._id }), 0);
    assert.ok(fs.existsSync(path.join(tmp, keep.file.relativePath)));
    assert.equal(await m.ChatMessage.countDocuments({ documentId: keep._id }), 1);
});

test('files that belong to nothing are cleared after a day; nothing else in the folder is touched', async () => {
    const { purgeOnce } = require('../src/services/purge');
    const doc = await textDoc('real.txt', 'text');
    const orphan = path.join(userDir(), 'broken-off.pdf');
    fs.writeFileSync(orphan, 'half');
    const other = path.join(tmp, 'documents', 'README');
    fs.writeFileSync(other, 'not ours');
    const half = path.join(tmp, 'epub', `${doc._id}.tmp-123`);
    fs.mkdirSync(half, { recursive: true });
    await purgeOnce();
    assert.ok(fs.existsSync(orphan) && fs.existsSync(half), 'it may still be arriving');
    await purgeOnce(Date.now() + 2 * DAY);
    assert.ok(!fs.existsSync(orphan) && !fs.existsSync(half));
    assert.ok(fs.existsSync(path.join(tmp, doc.file.relativePath)) && fs.existsSync(other));
});

test('files of someone this database knows nothing of are never touched: it may be the wrong database', async () => {
    const { purgeOnce } = require('../src/services/purge');
    const dir = path.join(tmp, 'documents', 'a'.repeat(24));
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, '1700000000000-thesis.pdf'), 'years of work');
    await purgeOnce(Date.now() + 400 * DAY);
    assert.ok(fs.existsSync(path.join(dir, '1700000000000-thesis.pdf')));
});

test('an upload that breaks off leaves no file, and a damaged one is no server error', async () => {
    const before = fs.existsSync(userDir()) ? fs.readdirSync(userDir()).length : 0;
    await new Promise((done) => {
        const s = net.connect(server.address().port, '127.0.0.1', () => {
            s.write(`POST /api/documents/upload HTTP/1.1\r\nHost: x\r\nAuthorization: ${token()}\r\nContent-Type: multipart/form-data; boundary=B\r\nContent-Length: 900000\r\n\r\n--B\r\nContent-Disposition: form-data; name="file"; filename="a.pdf"\r\nContent-Type: application/pdf\r\n\r\n${'x'.repeat(200000)}`);
            setTimeout(() => { s.destroy(); setTimeout(done, 300); }, 200);
        });
        s.on('error', () => {});
    });
    assert.equal(fs.readdirSync(userDir()).length, before);
    const form = (body) => fetch(`${base}/api/documents/upload`, { method: 'POST', headers: { authorization: token(), 'content-type': 'multipart/form-data; boundary=B' }, body });
    for (const body of ['--B\r\nContent-Disposition form-data\r\n\r\nx\r\n--B--\r\n', '--B\r\nContent-Disposition: form-data; name="file"; filename="a.pdf"\r\n\r\nabc', 'nothing']) {
        const r = await form(body);
        assert.equal(r.status, 400, `${r.status} for ${JSON.stringify(body.slice(0, 40))}`);
    }
    const r = await form('--B\r\nContent-Disposition: form-data; name="title"\r\n\r\none\r\n--B\r\nContent-Disposition: form-data; name="title"\r\n\r\ntwo\r\n--B\r\nContent-Disposition: form-data; name="file"; filename="n.txt"\r\nContent-Type: text/plain\r\n\r\nhello there\r\n--B--\r\n');
    assert.equal(r.status, 201);
    assert.equal((await r.json()).title, 'n', 'a title sent twice is no title');
    await wait(400);
});

test('a long display equation stays whole; nothing is ever dropped from a text', async () => {
    const { ingestDocument } = require('../src/services/ingestPipeline');
    const eq = `$$\\begin{aligned}${Array.from({ length: 700 }, (_, i) => `a_{${i}} &= b_{${i}} \\\\`).join('')}\\end{aligned}$$`;
    assert.ok(eq.length > 12000);
    const huge = `$$ ${'x + '.repeat(15000)} $$`; // 60 000 characters: a $$ that swallowed the text
    const doc = await textDoc('eq.txt', `Before.\n\n${eq}\n\nBetween.\n\n${huge}\n\nAfter.`);
    await ingestDocument(doc._id);
    const { text } = (await call('GET', `/documents/${doc._id}/text`)).body;
    assert.ok(text.includes(eq), 'the equation is there, in one piece');
    assert.equal((text.slice(text.indexOf('Between.')).match(/\bx\b/g) || []).length, 15000);
    assert.ok(text.includes('Between.') && text.includes('After.'));
});

test('markdown loses its markup, never its equations, code or names with an underscore', async () => {
    const { extractTextIsolated } = require('../src/services/extractIsolated');
    const md = path.join(tmp, 'n.md');
    fs.writeFileSync(md, [
        '# Notes', '', 'The state $x_{1} + a^*b$ and `my_var` with **bold _and_ italic** and snake_case_name, 2 * 3 * 4.', '',
        '$$\nE_{n} = \\hbar\\omega_{0} * (n + 1/2)\n$$', '', '```py', 'def f(a_b, *args):', '    return a_b ** 2', '```', '',
        '* one *starred*', '- two', '1. three', '', '| a | b |', '|---|---|', '| 1 | 2 |', '', '[link](https://x.y/a_b) ![pic](p.png) 5 < 6',
    ].join('\n'));
    const { text } = await extractTextIsolated(md, 'md', {});
    for (const want of ['$x_{1} + a^*b$', 'my_var with bold and italic and snake_case_name, 2 * 3 * 4.', 'E_{n} = \\hbar\\omega_{0} * (n + 1/2)', 'def f(a_b, *args):\n    return a_b ** 2', '\none starred\ntwo\nthree', 'link pic 5 < 6']) {
        assert.ok(text.includes(want), `missing ${JSON.stringify(want)} in ${JSON.stringify(text)}`);
    }
    assert.ok(!/[#`|]|\*\*b/.test(text), text);
    fs.writeFileSync(md, `${'*a '.repeat(300000)}\n${'_b '.repeat(300000)}`);
    const t0 = Date.now();
    await extractTextIsolated(md, 'md', {});
    assert.ok(Date.now() - t0 < 15000, `${Date.now() - t0} ms`);
});

test('the newest hundred messages, oldest of them first', async () => {
    const doc = await textDoc('chat.txt', 'text');
    const t0 = Date.now() - 1e6;
    await m.ChatMessage.collection.insertMany(Array.from({ length: 130 }, (_, i) => ({ userId: ann._id, documentId: doc._id, threadId: 't', role: 'user', content: `q${i}`, createdAt: new Date(t0 + i * 1000) })));
    const { body } = await call('GET', `/documents/${doc._id}/chat`);
    assert.deepEqual([body.length, body[0].content, body.at(-1).content], [100, 'q30', 'q129']);
});

test('a very long answer reaches the person; endless input never reaches the model', async () => {
    const doc = await textDoc('ask.txt', 'one two three');
    await require('../src/services/ingestPipeline').ingestDocument(doc._id);
    const asked = [];
    ai.__stub = async (o) => {
        asked.push(o);
        return { answer: 'z'.repeat(18000), citations: [], model: 'stub', provider: 'stub' };
    };
    const { stub } = await answersThrough(doc);
    assert.deepEqual([stub.status, stub.body.answer.length], [200, 18000]);
    const saved = await m.ChatMessage.findOne({ documentId: doc._id, role: 'assistant' }).lean();
    assert.equal(saved.content.length, 16000);
    assert.equal((await call('POST', `/documents/${doc._id}/query`, { question: 'x'.repeat(9000) })).status, 422);
    const big = 'y'.repeat(2_000_000);
    await call('POST', `/documents/${doc._id}/quiz`, { difficulty: big });
    await call('POST', `/documents/${doc._id}/explain`, { passage: big, depth: big });
    assert.ok(asked.length >= 3);
    for (const o of asked) assert.ok(JSON.stringify([o.question, o.systemPrompt]).length < 6000);

    async function answersThrough(d) {
        return { stub: await call('POST', `/documents/${d._id}/query`, { question: 'why?' }) };
    }
});

test('a book that can’t be opened is tried once, leaves nothing on the disk, and says so', async () => {
    const zip = new AdmZip();
    zip.addFile('META-INF/container.xml', Buffer.from('<container><rootfile full-path="c.opf"/></container>'));
    zip.addFile('c.opf', Buffer.from('<package><manifest><item id="a" href="a.xhtml"/></manifest><spine><itemref idref="a"/></spine></package>'));
    zip.addFile('a.xhtml', Buffer.from('<p>a</p>'));
    zip.addFile('zz', Buffer.from('a file'));
    zip.addFile('zz/inside.txt', Buffer.from('and a folder of the same name'));
    fs.writeFileSync(path.join(tmp, 'bad.epub'), zip.toBuffer());
    const doc = await m.Document.create({ userId: ann._id, title: 'bad', type: 'epub', status: 'ready', file: { relativePath: 'bad.epub' } });
    const first = await call('GET', `/documents/${doc._id}/epub-manifest`);
    assert.deepEqual([first.status, /damaged/.test(first.body.error)], [422, true], JSON.stringify(first.body));
    const t0 = Date.now();
    for (let i = 0; i < 5; i += 1) assert.equal((await call('GET', `/documents/${doc._id}/epub-manifest`)).status, 422);
    assert.ok(Date.now() - t0 < 500, 'and it is not unpacked again each time');
    assert.deepEqual(fs.readdirSync(path.join(tmp, 'epub')).filter((n) => n.startsWith(String(doc._id))), []);
});

test('a part of a book that lies about its size is stopped at the size it gave', async () => {
    // One entry: says 10 bytes, holds 200 MB of zeros.
    const data = zlib.deflateRawSync(Buffer.alloc(200 * 1024 * 1024));
    const name = Buffer.from('big.bin');
    const head = Buffer.alloc(30);
    head.writeUInt32LE(0x04034b50, 0); head.writeUInt16LE(20, 4); head.writeUInt16LE(8, 8);
    head.writeUInt32LE(data.length, 18); head.writeUInt32LE(10, 22); head.writeUInt16LE(name.length, 26);
    const dir = Buffer.alloc(46);
    dir.writeUInt32LE(0x02014b50, 0); dir.writeUInt16LE(20, 4); dir.writeUInt16LE(20, 6); dir.writeUInt16LE(8, 10);
    dir.writeUInt32LE(data.length, 20); dir.writeUInt32LE(10, 24); dir.writeUInt16LE(name.length, 28);
    const end = Buffer.alloc(22);
    end.writeUInt32LE(0x06054b50, 0); end.writeUInt16LE(1, 8); end.writeUInt16LE(1, 10);
    end.writeUInt32LE(46 + name.length, 12); end.writeUInt32LE(30 + name.length + data.length, 16);
    const zip = new AdmZip(Buffer.concat([head, name, data, dir, name, end]));
    const rss = process.memoryUsage().rss;
    assert.throws(() => zip.getEntries()[0].getData());
    assert.ok(process.memoryUsage().rss - rss < 100 * 1024 * 1024);
});

test('odd characters in a contents page are no server error', async () => {
    const zip = new AdmZip();
    zip.addFile('META-INF/container.xml', Buffer.from('<container><rootfile full-path="c.opf"/></container>'));
    zip.addFile('c.opf', Buffer.from('<package><metadata><dc:title>T&#99999999;</dc:title></metadata><manifest><item id="n" href="n.xhtml" properties="nav"/><item id="a" href="a.xhtml"/></manifest><spine><itemref idref="a"/></spine></package>'));
    zip.addFile('n.xhtml', Buffer.from('<nav epub:type="toc"><ol><li><a href="a.xhtml">One &#99999999; &#xFFFFFFFF; &#0;</a></li></ol></nav>'));
    zip.addFile('a.xhtml', Buffer.from('<p>a &#99999999; b</p>'));
    fs.writeFileSync(path.join(tmp, 'odd.epub'), zip.toBuffer());
    const doc = await m.Document.create({ userId: ann._id, title: 'odd', type: 'epub', status: 'pending', file: { relativePath: 'odd.epub' } });
    const r = await call('GET', `/documents/${doc._id}/epub-manifest`);
    assert.equal(r.status, 200, JSON.stringify(r.body));
    assert.match(r.body.toc[0].title, /^One/);
    await require('../src/services/ingestPipeline').ingestDocument(doc._id);
    assert.equal((await m.Document.findById(doc._id).lean()).status, 'ready');
});

test('twenty people asking for pages: two are drawn at a time, each one once', async (t) => {
    const { resolveBin } = require('../src/services/ocr');
    if (!(await resolveBin('pdftoppm'))) return t.skip('no pdftoppm here');
    const { pdfPicture } = require('../src/services/pdfPictures');
    const kids = Array.from({ length: 30 }, (_, i) => `${i + 3} 0 R`).join(' ');
    const pdf = `%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[${kids}]/Count 30>>endobj\n${Array.from({ length: 30 }, (_, i) => `${i + 3} 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 400]>>endobj`).join('\n')}\ntrailer<</Root 1 0 R>>\n`;
    fs.writeFileSync(path.join(tmp, 'thirty.pdf'), pdf);
    const doc = await m.Document.create({ userId: ann._id, title: 'p', type: 'pdf', status: 'ready', pageCount: 30, file: { relativePath: 'thirty.pdf' } });
    const all = await Promise.all(Array.from({ length: 60 }, (_, i) => call('GET', `/documents/${doc._id}/page/${(i % 30) + 1}`)));
    assert.ok(all.every((r) => r.status === 200));
    assert.equal(fs.readdirSync(path.join(tmp, 'pages', String(doc._id))).length, 30, 'no half pictures left');
    const many = await Promise.allSettled(Array.from({ length: 90 }, (_, i) => pdfPicture({ pdf: path.join(tmp, 'thirty.pdf'), page: (i % 30) + 1, file: path.join(tmp, 'x', `${i}.jpg`), size: ['-r', '20'] })));
    const refused = many.filter((r) => r.status === 'rejected');
    assert.ok(refused.length >= 20 && refused.every((r) => r.reason.status === 503), `${refused.length} refused`);
});
