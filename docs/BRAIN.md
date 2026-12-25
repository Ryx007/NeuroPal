# NeuroPal — Project Brain

> **Purpose:** the single continuation document for this project. Any fresh
> session — human, Claude, or another model entirely — should be able to read
> this file and be productive in minutes, with zero chat history. It indexes
> the other docs, records everything that is NOT obvious from the code, and
> lists the exact runbooks for every recurring operation.
>
> **Maintenance rule:** whenever a session changes architecture, contracts,
> environment, or phase state, update this file and `PROJECT-STATUS.md` in
> the same commit. `git pull` is the only sync mechanism between machines.

_Last updated: 2026-07-08._

---

## 1. What this is

Single-user, local-first study tool. The owner (physics PhD student, oral
exam preparation) uploads papers/books → hears them read aloud with
word-by-word "karaoke" highlighting → asks questions answered strictly from
the document (RAG with citations) → generates summaries / quizzes /
cheatsheets. Everything runs on his own hardware except one optional cloud
call (Gemini free tier) for reasoning.

**Document authority chain** (on conflict, the earlier wins):
1. `docs/BUILD-BRIEF.md` — the spec: architecture decisions (locked, §2), phases (§4), AI provider interface (§6), TTS spec (§7), preserved patterns (§9), scope guards (§10).
2. `docs/PROJECT-STATUS.md` — current phase state + next actions.
3. This file — everything else: contracts, runbooks, gotchas, environment truth.
4. `neuropal-backend/docs/MAC-MINI-SETUP.md` — first-time backend host bring-up.

## 2. Topology & stack

```
 S24 Ultra (standalone APK — PRIMARY) ─┐
 iPhone 12 (Expo Go)                   ├─ HTTP ─► Mac Mini M4 (always-on host)
 MacBooks (web browser)                ┘           ├─ Node/Express  :8081   (pm2: neuropal-web — web build + proxy)
                                                   ├─ Node/Express  :4000   (pm2: neuropal-api — API only)
                                                   ├─ Docker  MongoDB :27017 (neuropal-mongo)
                                                   ├─ Docker  Qdrant  :6333  (neuropal-qdrant)
                                                   ├─ Ollama          :11434 (nomic-embed-text, qwen2.5:7b)
                                                   ├─ mathserve       :8077  (pm2: neuropal-mathserve — nougat PDF→Markdown)
                                                   └─ ~/NeuroPal-Inbox       (watched drop-folder)
                                       Gemini API (cloud, free) — default reasoning only
```

- Backend: Node 20 / Express, Mongoose (14 schemas), Qdrant JS client, provider-agnostic `aiProvider` (gemini | ollama | anthropic).
- Frontend: one Expo SDK 55 codebase (React Native 0.83, Redux Toolkit, NativeWind), three targets: Android (release APK), iOS (Expo Go), web (`expo start --web`).
- Since v2/v3 (branches `v2-platform`, `v3-apple-web`) three more clients use the same API and sign-in: the Flutter app (`neuropal-flutter/`), the native SwiftUI app for iPhone + iPad (`neuropal-ios/`, Keychain session bound to the server address) and the web app at `/app/` of the Next.js platform (`neuropal-platform/`, static, calls the API with CORS — the API's `CORS_ORIGINS` must list its origin). The public cloud server is https://api.ryx007.work (`deploy/vps/`, not yet deployed). See `docs/PLATFORM-PLAN.md` §4 for what each client has.
- Embeddings always local (Ollama `nomic-embed-text`, 768-dim). Storage always local. TTS always on-device. Only reasoning may touch the cloud.

## 3. Machine truth (Mac Mini, verified 2026-07-08)

| Fact | Value |
|---|---|
| Repo path | `/Users/ryx/Documents/Gitkraken/NeuroPal` (older MacBook path `…/App Dev/NeuroPal` is DEAD) |
| LAN IP | **WiFi = `en1`**, currently `192.168.3.169` (`ipconfig getifaddr en1`). en0 is unplugged Ethernet. The `.213` seen in older notes is stale DHCP. Since P3 clients prefer the MagicDNS name; the LAN IP is a baked fallback. A router DHCP reservation (MAC below) is still worth doing. |
| Tailscale | **MagicDNS `ryx-mac-mini.<tailnet>.ts.net`** (the tailnet's name is in the Tailscale app; this repo is public), brought up 2026-07-11 — THE client-facing hostname (P3). GUI app at `/Applications/Tailscale.app` (CLI: `…/Contents/MacOS/Tailscale status`). The S24 (`samsung-sm-s928b`) is already enrolled in the tailnet. **Confirm "Start on login" in the menu-bar app** so it survives reboots. |
| Backend service | pm2 app `neuropal-api` (`pm2 logs neuropal-api`). `pm2 startup` RUN by owner 2026-07-12 (`com.PM2` launchd daemon enabled) + `pm2 save` — the API now survives reboots. |
| neuropal2-api (DISABLED 2026-07-12) | A second API from a foreign checkout (`~/Documents/Codex/NeuroPal-2/neuropal-backend`, PORT=4100, same Mongo) — stopped + removed from pm2 on owner instruction (two code versions writing one DB caused confusion during the Jul-12 triage). **Re-enable if needed:** `cd ~/Documents/Codex/NeuroPal-2/neuropal-backend && pm2 start src/server.js --name neuropal2-api && pm2 save`. It reads its own `.env` (port 4100); make sure its schema expectations match the main checkout before letting it write. |
| Boot persistence (Issue 1, 2026-07-12) | The Jul-11 reboot killed ingest silently (Ollama never came back → every upload failed at embedding with a bare AggregateError). Now: **Ollama runs as a LaunchAgent** (`~/Library/LaunchAgents/com.neuropal.ollama.plist`, RunAtLoad+KeepAlive — restarts on crash too), **Docker Desktop AutoStart=true + Login Item**, compose services `restart: unless-stopped`. Check everything at a glance: `curl 'localhost:4000/healthz?deps=1'` or Settings → Backend connection. |
| Databases | `docker compose up -d` in `neuropal-backend/` (data in named volumes; only `down -v` wipes) |
| Java | Oracle JDK 21 in `/Library/Java/…` **plus Temurin JDK 17 at `~/Library/Java/JavaVirtualMachines/jdk-17.0.19+10`** — RN's Gradle toolchain requires 17; it is registered via `~/.gradle/gradle.properties` (`org.gradle.java.installations.paths=…`). Do not delete either. |
| Android SDK | `~/Library/Android/sdk` (platform 36.1, build-tools 36.1/37, NDK 30, licenses accepted). Not on PATH — builds only need `ANDROID_HOME`. |
| GitHub | `gh` CLI authenticated as Ryx007; **git pushes over HTTPS via `gh auth setup-git`** (the SSH key exists but is passphrase-locked, useless non-interactively). |
| Inbox folder | `/Users/ryx/NeuroPal-Inbox` (env `INBOX_DIR`) |
| Router | Gateway `192.168.3.1`; the Mini's Wi-Fi MAC is in System Settings → Wi-Fi (for the DHCP reservation) |
| Serving | TWO pm2 processes since 2026-07-27. `http://<mini>:8081/` = the web app (`neuropal-web`, src/webServer.js, serves WEB_DIST) which PROXIES `/api`, `/healthz`, `/katex`, `/apk` → `http://<mini>:4000` (`neuropal-api`, API only — `GET /` there is now a 404 envelope). The proxy is what lets the web bundle hold ZERO URLs (see §5 Frontend data flow). `SERVE_WEB_FROM_API=true` restores the old one-process setup. |

## 4. Backend API contract (all under `/api`, port 4000)

Auth: `LOCAL_MODE=true` → every request is the fixed local user
(`local@neuropal.app`); no token needed. `LOCAL_MODE=false` (the public
VPS, `deploy/vps/`, 2026-10-24) → `Authorization: Bearer <jwt>` (or
`x-session`) on every route. Session JWT claims `{sub, v, at}`: `v` =
User.tokenVersion (bumped by logout-all / password change → every older
token 401s), `at` = the original sign-in (refreshes stop 90 days after it).
Tokens last 30 days and `/auth/me` swaps a day-old one for a fresh one. A
JWT with any `scope` claim is never accepted as a session (that's a
document ticket). The server refuses to start with
`PUBLIC_DEPLOYMENT=true` + `LOCAL_MODE=true`, or a weak `JWT_SECRET`.
Passwords: scrypt (Node built-in, thread pool, concurrency-gated —
`services/passwords.js`); old bcrypt hashes still verify and are upgraded
on login. Login/register: rate-limited per network (/64 for IPv6, behind
Cloudflare `CF-Connecting-IP`), 8 attempts per account per 15 min counted
BEFORE the check. AI routes spend a per-user daily budget
(`services/aiBudget.js`, `AI_DAILY_LIMIT_PER_USER`, optional
`AI_DAILY_LIMIT_TOTAL`); a public server ignores a request's `provider`
(allowlist in `aiProvider.activeProvider`).

| Endpoint | In | Out (essentials) |
|---|---|---|
| `GET /healthz` (no /api) | — | `{status:'ok', uptime}` |
| `GET /api/auth/me` | — | public user `{id, email, name, tweaks…, appearance}` (added 2026-07-07; client boot probe; `appearance` since v2) |
| `GET /api/me/appearance` | — | v2 (2026-10-23): `{appearance}` — the shared look object (skin, Classic theme/accent, Signal settings, Pal, Home layout; shape in `docs/PLATFORM-PLAN.md` §3.2); `null` when never saved |
| `PUT /api/me/appearance` | `{appearance}` | v2: normalised by `packages/tokens` (vendored at `src/vendor/tokens/`, ESM, loaded by dynamic import) → `{appearance}`. **Last write wins by `updatedAt`:** an incoming copy OLDER than the stored one gets **409 `{error:'stale appearance', appearance:<stored>}`** and the client adopts it. Non-object body → 422. Tests: `test/me.appearance.test.js` (in-memory Mongo) |
| `POST /api/me/day/sync` | `{v:1, gen?, anchors?, tasks?, todos?, dump?, checkins?}` | 2026-11-19, day sync (**contract: `docs/DAY-SYNC.md`**): the server merges item by item (whole-definition last-write-wins, separate ticks, content-free tombstones; check-ins = union by time + the 60-second rule) and answers the whole merged day `{v, gen, rev, serverTime, erased, anchors, tasks, todos, dump, checkins (newest 200)}`; the client replaces its copy. A lower `gen` = erased elsewhere → nothing merged, `erased:true`. 400 bad JSON (fixed message, never quotes the body), 422 not an object / `v`≠1, 413 over 10 MB (this route's own body limit, read after the session check: a day at every cap fits), 503 + `Retry-After` when racing syncs kept winning or more than 32 of one person's syncs are queued (one at a time per person per process, `utils/keyedQueue.js`; a stuck turn ends after 30 s). Caps: 3000 tombstones and 5000 items per section per request. Pure merge: `services/dayMerge.js`; models `DayState` (one per user, compare-and-set on `rev`) + `DayCheckin` (one row per check-in, with its `gen`). Tests: `test/day.merge.test.js` (generated property cases), `test/day.sync.test.js` (HTTP, races, isolation, privacy) |
| `GET /api/me/day` | — | the same body as a sync answer, sending nothing |
| `DELETE /api/me/day` | — | `{deleted:true, gen}` — erases every section and the whole check-in history, `gen`+1 so every device adopts the empty day on its next sync (no client button yet) |
| `GET /api/auth/config` | — (public) | `{localMode, signup:'invite'\|'open'\|'closed'}` — the sign-in screen asks before showing fields |
| `POST /api/auth/register` | `{email,password[,name,inviteCode]}` | 201 `{token, user}`; 403 wrong/missing invite (`SIGNUP_MODE=invite` + `SIGNUP_INVITE_CODE`, the default; `open` is refused on a PUBLIC_DEPLOYMENT); 409 taken; 429 rate-limited |
| `POST /api/auth/login` | `{email,password}` | `{token, user}`; 401 wrong; 429 `{error, retryAfterSec}` + Retry-After |
| `POST /api/auth/logout-all` | — | ends every session of the account (tokenVersion++) |
| `POST /api/auth/password` | `{currentPassword,newPassword}` | `{token}` — and every other session ends |
| `POST /api/auth/delete-account` | `{password}` | 2026-12-24: `{deleted:true}` — every session ends at once, then documents, files, vectors, questions, notes, the day and the account go for good (`purgeAccount`; what fails is tried again daily). 403 wrong password (never 401: the apps read that as signed out), 400 in LOCAL_MODE |
| `POST /api/documents/upload` | multipart field `file` (+`title`,`subtitle`) | 201 Document (status `pending`; ingest is fire-and-forget) |
| `GET /api/documents` | `?type=&status=&q=` all optional (P4; `status=processing` = the 4 in-flight states; `q` = escaped title/subtitle substring; bad values → 400) | Document[] (newest first, soft-deleted excluded) — each doc carries `readingProgress` 0..1 + `lastReadAt` joined from ReadingSession (real reading state; `progress` remains INGEST progress) |
| `GET /api/documents/:id` | — | Document — poll this or the list for `status`/`progress` |
| `GET /api/documents/:id/text` | — | `{id,title,text,pageCount,wordCount,toc,pageMap,source:'chunks'\|'raw-file'}` — reader/TTS source. `toc` = real chapters (P2): `[{title,order,startParagraph,startPage}]`, startParagraph indexes THIS text's paragraph list. `pageMap` (P4) = `[{page,startParagraph}]` real page anchors in the same paragraph domain (empty when the tier knew no pages). `raw-file` = ingest not finished; for binary types that's mojibake, so the client only fetches when status is `ready`. |
| `POST /api/documents/:id/query` | `{question[,threadId][,provider]}` | `{answer, citations:[{chunkId,page,excerpt}], verbatim[], threadId, mode:'rag'\|'fallback', model, provider, chunksUsed}` |
| `GET /api/documents/:id/chat` | `?threadId=` | the newest 100 ChatMessages, oldest of them first; 404 once the document is deleted |
| `GET /api/documents/:id/progress` | — | `{progress,lastWordIndex,lastPage,timeSpentSec,positionAt,lastOpenedAt,completedAt}` — where the person is; nulls when never opened. How clients use it: `packages/reader/src/place.js`, `docs/READER-UX.md` §6 |
| `PATCH /api/documents/:id/progress` | `{progress,lastWordIndex,lastPage,timeSpentSec,at}` | the stored ReadingSession. `at` (ISO) = when the person was there: an older place never replaces a newer one, the time spent always counts, a clock that runs ahead is taken as now (2026-12-24) |
| `GET /api/documents/:id/cover` | `?w=160…640`, `?t=<ticket>` optional | 2026-12-24: page 1 of a PDF as JPEG (made once, `storage/covers/<id>/`), an EPUB's own cover picture; 404 = none (the apps draw `coverFor(title)`). The list says `hasCover` |
| `GET /api/documents/:id/epub-search` | `?q=` | 2026-12-24: `{q, hits:[{chapter,start,end,before,match,after}], more}` over the whole book (its words are kept in `.words.json` beside the unpacked files). Text documents are searched on the device |
| `POST /api/documents/:id/recap` | `{word, chapter?}` | 2026-12-24, "Catch me up": `{where, points[], terms[{term,meaning}]}` made ONLY from the text before that place; 422 when there is under 300 words; the same place asked again within 12 h costs no AI call |
| `POST /api/documents/:id/reingest` | — | wipes chunks (Mongo+Qdrant), re-runs ingest |
| `DELETE /api/documents/:id` | — | soft-delete; chunks, session and made pictures go at once. 30 days later `services/purge.js` removes the file, questions, marks and the row for good (notes stay, unattached) |
| `POST /api/documents/:id/summarize` | `{depth: quick\|intuitive\|comprehensive[,provider]}` | `{answer:<Markdown>, citations, threadId, model, provider, depth, chunksUsed}` — 409 if doc not `ready` |
| `POST /api/documents/:id/quiz` | `{count≤25, difficulty[,provider]}` | same envelope; answer = numbered Markdown questions with `**Answer:**` lines |
| `POST /api/documents/:id/cheatsheet` | `{[provider]}` | same envelope |
| `POST /api/documents/:id/explain` | `{passage, depth[,provider]}` | same envelope; retrieval-grounded on the passage |
| `POST /api/documents/:id/flashcards` | `{count≤40[,provider]}` | `{cards:[{front,back}], …}` — schema-enforced structured output (`aiProvider.generateStructured`), NOT marker parsing (models won't hold a text format) |
| `PATCH /api/documents/:id` | `{title?,subtitle?}` | rename (library long-press UI) |
| `GET /api/documents/:id/ticket` | — | `{ticket, expiresAt}` — 12 h read pass for ONE document (JWT `{sub,v,doc,scope:'doc'}`), for requests that can't send a header; `{ticket:null}` in LOCAL_MODE |
| `GET /api/documents/:id/page/:n` | `?t=<ticket>` optional | rendered PDF page JPEG (reader "Original pages" view), disk-cached, `Cache-Control: private`; works for `pdf` and `arxiv` types. pdftoppm found via PATH (Linux + Homebrew) |
| `GET /api/documents/:id/file` | `?t=<ticket>` optional | 2026-10-29: the ORIGINAL PDF for native viewers (iOS PDFKit); `pdf`/`arxiv` only (400 otherwise); always `Content-Disposition: attachment`, `Cache-Control: private, no-store`, `CSP: sandbox`; stored paths outside STORAGE_ROOT are never served |
| `GET /api/documents/:id/annotations` | — | Annotation[] (highlights + bookmarks, word-index anchored) |
| `POST /api/documents/:id/annotations` | `{kind:'highlight'\|'bookmark', wordStart, wordEnd[,color,excerpt,note,page]}` | 201 Annotation |
| `PATCH /api/annotations/:id` | `{color?,note?}` | updated Annotation |
| `DELETE /api/annotations/:id` | — | soft-delete |
| `POST /api/documents/:id/annotations/sync` | `{items:[{id,kind,wordStart,wordEnd,color,excerpt,note,page,createdAt,updatedAt,deletedAt}]}` (≤ 500) | 2026-12-24: `{items, now}` — the merged list, deletions as tombstones (kept 180 days). By id, the newest change wins (`mergeAnnotations` in `packages/reader`). New clients use this; the four routes above stay for old ones and take part |
| `GET /api/documents/:id/epub-manifest` | — | Issue 1 (2026-07-19): `{id,title,spine:[{index,href}],toc,pageList}` — spine in reading order (linear=no skipped), `toc` = NESTED tree `[{title,href,anchor,children[]}]` from the EPUB3 nav doc (`epub:type="toc"`) with toc.ncx fallback, `pageList` = REAL print pages `[{page,href,anchor}]` from `epub:type="page-list"` (empty when the book ships none — never fabricated). EPUB docs only (400 otherwise); works the moment the file is on disk (reading never waits for ingest) |
| `GET /api/documents/:id/epub/<path>` and `…/epub/t/<ticket>/<path>` | — | one file of the book (chapter XHTML, css, images, fonts), correct content-type, 24 h private cache, `CSP: sandbox`, `ACAO: *`. Since 2026-10-24 the EPUB is unpacked ONCE in a child process (`services/epubStore.js` → `epubUnpack.js`, zip budget: ≤ 10 000 entries, ≤ 64 MB each, ≤ 1 GB total) into `STORAGE_ROOT/epub/<docId>/` and served with sendFile — the API process never opens the zip. The ticket sits in the PATH so the reader's `<base>` makes every relative href inherit it |
| `GET /api/documents/:id/raw` | — | `{id,title,type,text}` — verbatim on-disk source; **md/txt only** (400 otherwise) |
| `PUT /api/documents/:id/raw` | `{text}` | overwrites the file, wipes chunks, reingests ("edit on the fly") |
| `GET /api/search/papers` | `?q=…&source=arxiv\|scholar\|all` | `{query, results:[{source,id,title,authors,year,venue,abstract,pdfUrl,url,citationCount}], warnings}` — arXiv Atom API + Semantic Scholar (OpenAlex auto-fallback when S2 rate-limits; optional `SEMANTIC_SCHOLAR_API_KEY` in .env) |
| `POST /api/search/papers/import` | `{title, pdfUrl(https)[,source,authors,year,id]}` | 201 Document — downloads through `services/safeFetch.js` (public addresses only, DNS-pinned, every redirect re-checked, streamed to disk ≤ 150 MB, generic errors), rejects non-PDF bodies, ingests |
| `POST /api/viz/spec` | `{prompt[,provider,force]}` | P5: `{template:'<id>'}` when the prompt matches a VERIFIED client template (the LLM is never allowed to re-derive physics we ship correct: HOM, double-slit, wells/tunnelling, Mach–Zehnder, hydrogen (2D+3D), Bloch, pendulum, standing waves, Lissajous — `force:true` bypasses); else `{title,blurb,sliders,drawJs,model,provider}` — LLM-written canvas sim, hard-validated via `utils/vizSpec.js` (bad spec → 502), ALWAYS labelled "AI-generated — unverified physics" in the UI |
| `GET/POST /api/simulations`, `DELETE /:id` | POST: `{title, kind:'template'\|'ai', templateId?/spec?}` | P5 saved sims (model `SavedSimulation`, soft-delete). The SPEC is persisted, never a render — saved sims re-open live and sync across devices; 'ai' specs re-run the same validator before persisting |
| `GET/POST /api/notes`, `PUT/DELETE /:id` | GET: `?documentId=` optional. POST/PUT: `{kind:'typed'\|'ink'\|'canvas', title, contentMarkdown?, strokes?, blocks?, documentId?, anchor?{wordStart,wordEnd,page}}` | P6 notes + Issue 2 (2026-07-19) unified canvas. `'canvas'` = ONE surface: `blocks` (positioned text boxes `[{id,type:'text',x,y,w,content:<Markdown>}]`, `w:-1` = stretch to right margin, numeric x/y/w validated server-side) + `strokes` (`[{points:[[x,y]…],color,width}]`) together. Legacy typed/ink open losslessly in the unified editor and upgrade on first save — the ONLY kind change the PUT permits is `→ 'canvas'` (typed's `contentMarkdown` field is kept alongside the migrated block). `anchor` pins a note to a reader position. 2026-12-25: POST takes `clientId` (the app's own id): the same one again updates and returns that note, so a first save sent twice is one note. PUT takes `base` (the `updatedAt` it was written on): when the server's note is newer it answers 409 `{error, note}` and changes nothing; without `base` it is as before |
| `GET /api/ai/provider` | — | active provider + models + localMode |
| `POST /api/pal/breakdown` | `{task ≤ 500 chars}` | 2026-10-24, Pal assistant: `{steps:[3–7 strings], provider, model}`; 400 missing, 422 too long, 502 model failure/unusable steps, 503 exposed quota error. The app falls back to offline template steps and says so. Since 2026-10-29 a crisis-sounding task (same pattern and whitespace normalising as `/chat`) gets `{steps:[], crisis:true, reply}` without the model, the cap or the budget — every app checks first and shows the calming steps instead |
| `POST /api/pal/chat` | `{message ≤ 1000, context?}` | `{reply, crisis, provider?, model?}`. `context` = `{state, localTime "HH:MM", nextAnchor{title,at,inMinutes}, minimumDay[], palName, talkStyle, people}`. Both turns stored in `CompanionMessage` (thread `"pal"`). A crisis-sounding message gets a fixed careful reply and skips the model, the caps and the budget (the app checks first and never sends those) |
| `DELETE /api/pal/chat` | — | `{deleted}` — "Clear chat" removes the server copy too |

Pal limits: per user 30 chats and 30 breakdowns per hour (`PAL_CHAT_PER_HOUR`,
`PAL_BREAKDOWN_PER_HOUR`) → 429 `{error, retryAfterSec}`; every model call also
spends the daily AI budget (`AI_DAILY_LIMIT_PER_USER`, default 150).

Non-`/api` static mounts: `/katex` serves the katex dist from backend
node_modules (offline LaTeX rendering on LAN devices), `/` = web app,
`/apk` = Android build.

`GET /:id/text` strips each chunk's `overlapChars` (RAG overlap prefix,
recorded by the chunker since 2026-07-08) so the reader gets duplicate-free
text. Chunks ingested BEFORE that have `overlapChars:0` and still show
boundary duplicates until the doc is reingested — all library docs were
reingested on 2026-07-08.

**One ingest per document at a time** (2026-12-24): starting another run (saving a note
again, Reingest) stops the older one (`runs` in `ingestPipeline.js`, `Document.ingestRun`).
Cutting text and anchoring happen in the child process with extraction (`childWork.js`),
so no upload can hold up the API. PDF pages and covers are drawn two at a time, the one
asked for last first (`pdfPictures.js`; 503 = ask again).

**Words** mean the same everywhere: text documents `packages/reader/src/text.js`, EPUB chapters
`services/epubWords.js` (server) = `packages/reader/page/frame.js` (page), compared in
`packages/reader/e2e/books.test.mjs`. An equation, a picture or a drawing is one word.

Upload formats: pdf, epub, docx (mammoth), pptx (zip+XML slide text), md
(syntax stripped for ingest; raw kept for the editor), txt, djvu (djvutxt —
needs `brew install djvulibre`). Type detection is extension-first (Android
sends octet-stream for md/djvu).

Error envelope everywhere: `{error: "<message>"}`. Mapping: validation→422,
duplicate→409, bad ObjectId→400, file too large→413, unknown→500.

**Ingest state machine** (`Document.status`): `pending → parsing → chunking →
embedding → ready | failed` (+`ingestError`). `Document.progress` (0→1) is
**ingest** progress, written throttled during embedding — big books take
minutes. Reading progress is `ReadingSession.progress` (not yet wired into
the phone UI).

**AI provider fallback (added 2026-07-08):** Gemini free tier is 20 req/day
per model. On a daily-quota 429 the provider now **falls back to local
Ollama** (`generateAnswer` + `generateStructured`) instead of surfacing a
500 — the response's `provider` field reports who actually answered. Ollama
prose calls get a plain-text retry when qwen collapses JSON mode; structured
calls run at `num_ctx: 8192` (default 2048 truncated the ~8k study context →
broken JSON) and flashcards pass through a tolerant card normalizer (qwen
emits `{"Card 1":{Front,Back}}` shapes under long context). Robotic-voice
fix: the reader passes a user-selected system voice identifier
(`ui.voiceId`, from `Speech.getAvailableVoicesAsync`) to expo-speech;
Settings surfaces Enhanced/Neural voices first.

**Study-endpoint context strategy:** whole-doc features can't ship a 500-page
book to a model. Chunks are sampled EVENLY across the document within a
provider budget (`gemini`/`anthropic` 120k chars, `ollama` 8k). `/explain`
retrieves top-8 by passage embedding first, falls back to the sample.

## 5. The pipelines (what happens where)

**Ingest:** upload/inbox → `services/ingestPipeline.js`: extractText
(`textExtractor.js` — **extraction tiers (P1, 2026-07-09)**: ① `arxiv-latex` —
docs with `meta.arxivId` (search-import persists it; legacy ids parsed from
the filename) fetch the author's LaTeX from arxiv.org/e-print, resolve
\input/\include, and convert to text with math preserved as `$…$/$$…$$`
(`services/arxivLatex.js`); ② `nougat` — born-digital PDFs whose pdf-parse
text trips the math-glyph density probe (`MATH_DENSITY_MIN`/1000 chars) go
through the local **neuropal-mathserve** microservice (FastAPI +
facebook/nougat-small on MPS, job submit + poll, `MATHSERVE_URL`) — service
down/short output ⇒ graceful fallback; ③ pdf-parse for plain PDFs; **scanned
PDFs (<100 chars/page) auto-OCR via `services/ocr.js`**: poppler `pdftoppm` rasterizes 200dpi
grayscale → `tesseract --psm 1` per page, concurrency 3, ~1-2s/page on the
M4, progress 0→0.4 of the bar; needs `brew install tesseract poppler`,
installed 2026-07-08; OCR runs ONLY in ingest, never in the query
fallback; real EPUB extraction via adm-zip → OPF spine walk → XHTML→text;
TXT raw; DOCX still raw-fallback w/ warning) →
`chunker.js` (paragraph-aware ~2000 chars, 200 overlap, never mid-sentence,
**math-atomic**: cuts and overlap tails never land inside `$…$/$$…$$`;
oversized display blocks stay whole). `Document.extractor` records which
tier ran ('arxiv-latex'|'nougat'|'pdf-parse'|'ocr'|format name).
**Real TOC (P2, 2026-07-10):** each tier emits chapter structure — LaTeX
\section titles, nougat #/## headings, EPUB spine + nav.xhtml/toc.ncx
titles, PDF embedded outline via pdfjs-dist (`services/pdfOutline.js`;
junk stitched-download bookmarks get titles re-derived from destination
pages, else honest "pp. X–Y"; no outline → strict running-head detection
with dedupe). `resolveTocAnchors` (ingestPipeline) matches titles against
the CHUNK-RECONSTRUCTED text so `Document.toc[].startParagraph` can never
drift from the client's paragraph indexes; <2 survivors → no toc and the
reader keeps its synthetic Parts.
**Real page anchors (P4, 2026-07-11):** tiers that KNOW pages return
`pagesText[]` (pdf-parse/arXiv pdf text layer, mathserve `markdown_pages`,
OCR, djvu, pptx slides; index i = page i+1, empty slots kept) and
`resolvePageAnchors` fingerprints each page (normalized line prefixes ≥24
chars: first lines + a mid-page line) against the same chunk-reconstructed
paragraph list → `Document.pageMap [{page,startParagraph}]` + a REAL
`anchor.page` per chunk (null when unknown — citation chips then fall back
to "source N" instead of the old fabricated chunkIndex/3 numbers). <30% of
pages locatable (or a 60-page dry streak) → no map; the reader keeps
proportional page math. Docs ingested before P4 need a reingest to gain
pageMap/real citation pages
→ `embedder.js` embedBatch (Ollama, concurrency 4, onProgress,
**`num_ctx: 8192` on every embed call** — Ollama's default 2048 500s on
dense-LaTeX chunks ("input length exceeds the context length"); a chunk
that still overflows embeds its truncated head instead of failing the book) → Mongo
`DocumentChunk` rows first, then Qdrant points (batch 100, shared UUID
`vectorId`) → `ready`. Qdrant collection name == embedding model name
(`nomic-embed-text-v1.5`).

**Query (two-stage RAG):** embed question → Qdrant filter-search (userId +
documentId, top-8) → hydrate chunks from Mongo → `aiProvider.generateAnswer`
→ tolerant parse → citations bound `{chunk N → chunkId/page/excerpt}`. If
retrieval fails: raw-file fallback through the SAME extractor, capped 150k
chars, `mode:'fallback'`.

**aiProvider JSON reliability** (hard-won, don't regress):
- Gemini: `responseSchema`-constrained (`GEMINI_RESPONSE_SCHEMA`) — without it, long answers eventually contain an unescaped quote and the whole reply collapses to tier-4 raw text.
- Ollama: `format:'json'` (grammar-constrained).
- tolerantParse tiers: strict → first `{…}` block → **escape-repair** (`\phi` → `\\phi`; LaTeX kills naive parsing) → **answer-salvage** (regex the answer value out even from invalid JSON) → raw-text-as-answer.

**Inbox watcher** (`services/inboxWatcher.js`, LOCAL_MODE only): chokidar on
`INBOX_DIR` (`awaitWriteFinish` 2s so half-copied books wait; boot-time scan
catches files dropped while the server was down). Drop a
`.pdf/.epub/.txt/.docx` → file is MOVED into
`storage/documents/<userId>/<unique>-<name>` → Document created → normal
ingest. The library's poll shows it appear on its own.

**Uploads from the app** go through `services/network.js#uploadDocument`,
NOT axios: on native, RN's FormData/XHR multipart dies with an opaque
"Network Error" before anything hits the wire — `expo-file-system`(/legacy)
`uploadAsync` streams the picked file through the OS uploader instead. Web
uses the picker's real `File` in a real FormData. Do not resurrect an
axios-based upload path.

**Frontend data flow:** `store/ApiLink.js` resolves the backend from a
CANDIDATE LIST (P3, revised 2026-07-26): on a PRODUCTION web build (`!__DEV__`)
the first candidate is `''` — a bare RELATIVE path, no domain/port/protocol
at all. This works at any deploy origin because the web server (:8081)
PROXIES `/api`, `/healthz`, `/katex` and `/apk` to the API (:4000), so
everything the page asks for is on the page's own origin (§"Publish the web
app"): a relative fetch always lands on the right backend, so moving the
whole app to a new domain needs ZERO env changes on web, and moving the API
means editing `API_PROXY_TARGET` on the web server — never the bundle. `''` is a
legitimate host value here, not "unconfigured" — every check in ApiLink.js
is gated on `candidates.length`/array position, never on a host string's
truthiness (an empty-string same-origin candidate is still real and must
never be mistaken for "no backend known", which is what `apiConfigured`
signals instead). `labelForCandidate()` renders it as "this server" in the
Settings UI and the offline banner. On `expo start --web` (`__DEV__` true)
this candidate is instead the page's own hostname on `:4000` — Metro serves
the dev bundle on its own port (8081) while the API listens on 4000, so a
relative path would 404 against Metro; this branch is a same-machine dev
convenience only, irrelevant once you export + deploy for real. Both web
branches fall through to `EXPO_PUBLIC_API_BASE_URL` (Tailscale MagicDNS
`http://ryx-mac-mini.<tailnet>.ts.net:4000` — on-LAN + off-LAN, survives
DHCP drift) then `EXPO_PUBLIC_API_FALLBACK_URLS` (comma-sep; the LAN IP =
"home WiFi, Tailscale off") as before — NATIVE (the APK) has no page origin
to be relative to, so it always needs one of these baked absolute addresses
(or the Issue-0 runtime override) and is untouched by this change. A
`/healthz` probe (startup, manual "Check now", and after any no-response
error) switches to the first REACHABLE candidate in preference order — never
fastest-wins, or devices would pin to an address that dies off-LAN. Exports
are live bindings; the two axios instances re-point via `subscribeApi`.
Settings → "Backend connection" shows active host + per-candidate
reachability. All EXPO_PUBLIC_* are bundle-time inlined: restart the bundler
/ rebuild the APK to CHANGE the list — the probe only picks among baked
candidates.
**2026-12-25, two rules on top (`store/ApiLink.js`):** an address typed in
Settings is the ONLY candidate — out of reach means the app works on the phone
alone, never that it turns to the baked public server (it used to: leaving the
house signed the person out and wiped the documents kept on the phone). And
while someone is signed in, another address of the list takes over only when
`auth/me` there names the same person (`keepLibrary`, `sameLibrary`): one home
server under two names, not two servers.
`services/network.js` is the reader/study client (opt-in mock via
`EXPO_PUBLIC_USE_MOCK=true`, NEVER silent fallback — unreachable backend must
be a visible error: Library banner + Retry, reader error notes, boot toast).
Sign-in: `services/session.js` decides at the start (a stored session, or a
home server that asks for none) and shows `screens/LoginScreen.jsx` only when
the server itself says 401. (Until 0.3 there was no login screen at all.)
`store/ApiRequest.js` is the screens' hook (toasts, 401 logout, `rethrow`
opt-in). Reader: backend docs carry no `sections` → `fetchReaderDocument`
pulls `/text` **only once status is `ready`** (mojibake guard). With a
`toc` (P2) the reader builds REAL chapters at the server anchors (page-only
anchors resolve EXACTLY through `pageMap` when present, else map
proportionally; oversized chapters become "(cont. N)" parts; leading
material = a front-matter section) — synthetic Parts of 40 paragraphs
remain only for structureless docs. Long paragraphs split ≤180 words AFTER
toc slicing (anchors index the unsplit list); TOC-path sections carry
`startParagraph` + `paraOrigin` (display→canonical map) so ReaderScreen's
`pageSync` can hop word↔page in BOTH directions (P4 §5.1: toggling views
resolves position from one shared anchor; goToPage/bookmarks use it too;
synthetic-path docs keep proportional math). One Part rendered at a time
(a 216k-word book = 112 parts, ~250 text nodes instead of ~216k); view
auto-follows the voice across parts.
**Reader nav + player (P4):** `selectDocumentById` has NO docs[0] fallback
(missing/unknown id → "No document selected" — the old fallback silently
opened the newest doc when the drawer wiped route params, then corrupted
its ReadingSession via heartbeats); the Reader resolves
`route.params?.id ?? reader.docId` and the drawer's Reader item forwards
the live docId. Losing focus NO LONGER stops playback — a "Now playing"
pill (per-screen `screenLayout` overlay in AppNavigator) jumps back to the
session from any screen, and a "Player" re-summon pill (bottom-right)
returns the chrome while immersive. Play on an ended session restarts from
the top. `playerExpanded` lives in readerSlice (the nav FAB hides under
the full-screen player). Nav: ≥44px labelled FAB (bottom-left, all drawer
screens incl. Reader — lifted above the docked player band) opens the
drawer; edge-swipe stays native-only (web = FAB/hamburger primary).
Library (P4 §5.4): chips filter for real (type/read-state via the
ReadingSession join), local title search, empty-state with Clear filters;
filtering is render-derived (the 2.5s ingest poll wholesale-replaces the
slice).

**TTS (`services/tts.js`):** expo-speech on ALL platforms. **Equations are
never vocalised as raw LaTeX (P1):** the reader builds parallel
`words`/`speechWords` arrays — an equation ($$ block, unicode-math card, or
inline $…$) is ONE karaoke unit whose spoken form follows
`ui.speakEquations`: 'off' (silent skip) / 'placeholder' ("equation",
default) / 'aloud' (rule-based LaTeX→speech, `utils/mathSpeech.js` — kets,
fractions, Greek, operators). Toggle lives in the reader's Aa sheet +
Settings. Inline math renders as unicode-prettified gold serif Text
(`utils/math.js#latexToUnicode`); display math stays KaTeX. Words are spoken
in ~3000-char chunked utterances (Android hard-caps ~4k/utterance — a book
as one string would silently fail) chained by `onDone`. Highlight driver:
`onBoundary` charIndex → per-chunk offset table → global word index (exact
sync where the engine emits boundaries: iOS/web/most Android); a WPM timer
estimator paces platforms without boundaries and is permanently disabled on
the first real boundary event; every chunk start resyncs the estimator.

**Ingest failure semantics (Issue 1, 2026-07-12):** every failure names its
stage — `Document.ingestStage` + `ingestError` like
`failed at embedding (chunk 812/3400): ECONNREFUSED 127.0.0.1:11434`
(`describeIngestError` flattens AggregateError.errors[] + the cause chain;
full stack to pm2). Embedding runs in WINDOWS of 200 chunks — each window
embeds (bounded concurrency 4, retries 1s/4s/10s on transient network
errors) → upserts Qdrant (deterministic uuidv5 point ids = idempotent) →
inserts Mongo rows, so a crash leaves durable progress and **a failed
ingest RESUMES from the last committed window** (`/reingest` keeps chunks
on failed docs; the pipeline text-head-verifies them and wipes if stale).
`POST /:id/reingest {forceMath:true}` queues a Nougat upgrade regardless of
the math-density probe — some text layers DROP equations entirely
(Griffiths 3rd ed.: 0.37 glyphs/1000, 13 '=' signs in 850k chars —
invisible to any text heuristic).
`POST /documents/reingest-all` re-runs the whole library sequentially.
**Two-pass ingest (owner-approved AUTO, 2026-07-12):** the first pass NEVER
waits for Nougat (`allowMath:false`) — a math PDF reaches `ready` on
pdf-parse in seconds/minutes and is immediately readable; if its density ≥
threshold (or forceMath), `Document.mathUpgrade='queued'` and a SERIAL
background worker (`queueMathUpgrade`/`upgradeMathText`) reruns Nougat,
builds text+chunks+toc+pageMap+VECTORS while the old chunks still serve,
then swaps in seconds. Failure never degrades: `mathUpgrade='failed'`,
fast-path text stays. Interrupted upgrades re-arm on boot
(`resumeStuckIngests`). Library cards show "· math upgrade running…" and
the extractor chip flips PDF-PARSE→NOUGAT when done.

**EPUB dual-representation reader (Issue 1, 2026-07-19):** EPUBs never go
through text extraction for DISPLAY — `ReaderScreen` branches
`type==='epub'` → `components/reader/EpubReader.jsx`, which renders ONE
spine chapter at a time as the publisher shipped it: raw XHTML from
`/epub/<href>` in a WebView (native) / srcdoc-iframe (web, same-origin so
the parent scripts it), `<base>` pointing at the epub mount so publisher
css/images/fonts resolve, and app CSS layered ON TOP (4 themes, fonts —
incl. "Publisher" = no override — size/spacing/margins live-injected, no
reload). Equations render exactly (Griffiths ships them as
`<img class="math_">` JPEGs with useless `alt="image"` — the class is the
signal, not the alt). AUDIO shares ONE tokenization by construction: the
injected runtime (`epubRuntime.js`) TreeWalks the live chapter DOM once,
exports `{words,kinds,pids,pageAnchors}` to RN, TTS speaks that exact
stream, and every `onBoundary` maps back through
`epubHighlight(i)` → CSS Custom Highlight API (Chromium ≥105; span-wrap of
the ACTIVE paragraph as fallback). Tap word = seek (caretRangeFromPoint →
token index); equations are ONE token honoring Speak-equations. Progress =
`(spineIndex, wordIndex)` in the existing ReadingSession
(`lastPage` carries spineIndex). Annotations pack `(spine, token)` as
`spine*1e6+token` into the existing word-index fields. Nested TOC + real
page-list pages come from `/epub-manifest` (never fabricated — Griffiths
has no page-list → chapter titles shown instead). Books are readable
THE MOMENT the upload lands; ingest (fixed `htmlToText`: inline tags strip
WITHOUT space injection — "un likely" bug dead; `<img>`/`<math>` become
`[equation]`/`[alt]` placeholder tokens) only powers Ask/RAG, gated with
"Ask available when processing completes". PDFs keep the old path
entirely.

**Notifications (P8, `services/notify.js`):** Android CHANNEL PER CATEGORY
(medication = MAX importance/heavy vibration, anchor, reminder, pomodoro =
soft) — schedule with `scheduleAt(date, title, body, {category, data})` or
`scheduleDaily(hour, minute, …)`; every schedule is tagged
`data.{kind, refId}`. **Reboot survival:** Android drops OS schedules on
restart; `rearmSchedules()` runs in the AppProviders bootstrap on every
launch — cancels+rebuilds anchor DAILYs and reschedules dropped one-shots
(idempotent, permission-checked without prompting). Anchors schedule a
daily OS notification each (med-shaped titles auto-ride the medication
channel; edits resync via a debounced store subscription). §12-approved
scopes: `expo-calendar` (device-calendar button per reminder) and
`expo-location` (anchor pinned to current position fires on foreground
in-radius, 45-min cooldown).

## 6. Runbooks

### Backend day-2
```bash
pm2 logs neuropal-api            # backend logs (inbox watcher logs here too)
pm2 restart neuropal-api --update-env   # after code OR .env changes
docker compose ps                # in neuropal-backend/
git pull && npm install && pm2 restart neuropal-api   # deploy update
```

### Add books
1. **Drop-folder (Mini):** drag PDFs/EPUBs into `~/NeuroPal-Inbox`. Folder empties as they're taken in; watch the Library.
2. **Phone:** Library → + → pick file (works in APK/Expo Go).
3. **Web:** same + button in the browser (real File upload path).
4. **curl:** `curl -X POST localhost:4000/api/documents/upload -F "file=@book.pdf"`.

### Build the Android APK (local, no accounts)
```bash
cd neuropal-expo-app
npx expo prebuild --platform android --clean       # regenerates android/ (gitignored)
cd android && export JAVA_HOME=$(/usr/libexec/java_home) ANDROID_HOME=~/Library/Android/sdk
./gradlew assembleRelease
# → app/build/outputs/apk/release/app-release.apk
# Publish to the phone: just replace the file the backend serves —
cp app/build/outputs/apk/release/app-release.apk ~/NeuroPal-APK/neuropal.apk
# On the phone's browser:  http://ryx-mac-mini.<tailnet>.ts.net:4000/apk
# (or http://192.168.3.169:4000/apk on home WiFi)  → install
# (the backend's GET /apk sets the Android package MIME type — a generic
#  static server labels APKs as zip and the phone saves "neuropal.apk.zip")
```

### Publish the web app (any browser on the LAN)
```bash
cd neuropal-expo-app && npx expo export -p web        # → dist/
pm2 restart neuropal-web                               # picks up the new dist
# App URL from ANY device (Tailscale on): http://ryx-mac-mini.<tailnet>.ts.net:8081/
# or on home WiFi:                        http://192.168.3.169:8081/
```
`neuropal-web` (src/webServer.js) serves `WEB_DIST` on `WEB_PORT` (8081) with
an SPA fallback, and proxies `/api`, `/healthz`, `/katex` and `/apk` to
`API_PROXY_TARGET` (default `http://127.0.0.1:4000`). Re-export + restart
`neuropal-web` for frontend changes; the API only needs restarting for
backend changes. Rebuild the APK for the phone separately.

First-time / after a machine rebuild, register the process with pm2:
```bash
pm2 start neuropal-backend/src/webServer.js --name neuropal-web && pm2 save
```

**Why it proxies instead of the browser calling :4000 cross-origin.** The
web bundle contains NO backend URL — production web resolves the API with a
bare relative path (§5 Frontend data flow), so it works at any domain with
zero rebuilds. That only holds if everything the page requests is on the
page's own origin. Three things REQUIRE the proxy rather than plain CORS,
because they resolve relative URLs against the page origin and never see an
axios baseURL: **KaTeX** (`mathViewHtml.js` injects `${apiHost}/katex/…`
into a sandboxed srcdoc iframe → `/katex/…` → :8081), the **EPUB reader**
(`EpubReader.jsx` injects `<base href="/api/documents/:id/epub/<dir>/">`, and
every publisher-relative css/img/font resolves against it), and **/healthz**
(`ConnectionStatus.jsx` fetches it directly, and ApiLink probes it).
Registering the proxy BEFORE the static/SPA fallback also matters: an SPA
server that answered `/healthz` with `index.html` would make the probe
report a *falsely* healthy backend — with the proxy, a dead API returns a
real 502 in ~6ms and the offline banner fires correctly.

To point the same bundle at an API elsewhere, set `API_PROXY_TARGET` on the
web server — nothing in the bundle changes.
Hard-won build facts:
- RN Gradle wants a **JDK 17 toolchain**; JDK 21 alone makes Gradle try to download one via a broken foojay resolver (`IBM_SEMERU` crash). Fixed by the user-level Temurin 17 + `~/.gradle/gradle.properties` (see §3).
- `usesCleartextTraffic` MUST come from the `expo-build-properties` plugin in `app.json` (a bare `android.usesCleartextTraffic` key is silently ignored) — without it the release APK cannot talk to `http://…` at all and every screen shows network errors.
- `babel-preset-expo` must be a direct devDependency for release bundling.
- The APK inlines `EXPO_PUBLIC_API_BASE_URL` **and** `EXPO_PUBLIC_API_FALLBACK_URLS` at build time. Since P3 the primary is the Tailscale MagicDNS name (IP drift no longer breaks it); the LAN IP rides along as a baked fallback, so rebuild only when EITHER address genuinely changes.
- Release signs with the debug keystore (fine for personal sideloading; EAS or a real keystore only if ever distributing).

### Web / development
```bash
cd neuropal-expo-app && npx expo start --web --port 8082   # dev server on :8082
npx expo start                                              # + QR for Expo Go phones
```
Metro's default port IS 8081, which now belongs to the production
`neuropal-web` process — so the dev server runs on **8082**
(`.claude/launch.json` does this). In dev the page is on :8082 and Metro
does not proxy, so ApiLink deliberately falls back to guessing
`<hostname>:4000` instead of a relative path (see ApiLink.js candidate 1b).

### Acceptance loops (re-run after risky changes)
- Backend: MAC-MINI-SETUP §6–§7 (curl: infra checks; upload→ready→text→query on both providers).
- Big-book: drop an EPUB in the inbox → ready → open in Reader → parts navigate → play → ask.
- Study: summary/quiz/cheatsheet buttons on a ready doc.

## 7. Known limitations / deliberate cuts (as of 2026-07-08)

- **DOCX** parsing is still raw-fallback (mammoth integration pending). PDF (incl. scanned via OCR)/EPUB/TXT are real.
- **OCR is English-only for now** (`-l eng`); other languages need `brew install tesseract-lang` + a language option. Equations OCR imperfectly (φ→¢ etc.) — prose is what TTS/Q&A consume.
- **EPUB page numbers** are estimates (chars/3000) — citations on EPUBs cite estimated "pages".
- ~~DocCard "% completed" shows ingest progress~~ FIXED in P4: `GET /documents` joins ReadingSession, cards show real "% read", Home's resume card uses lastReadAt.
- **Location anchors are foreground-only** (P8): a place-pinned anchor fires when the app opens/focuses in-radius. True closed-app geofencing (background location + TaskManager) deliberately deferred — needs on-device iteration; time-based anchors cover closed-app via the OS scheduler.
- **Web TTS boundaries**: expo-speech web emits boundary events in Chrome/Safari with local voices; headless/exotic browsers fall back to the estimator. Fine in practice.
- **Ollama study context** is capped at 8k chars — whole-book summaries via the offline model are shallow by design (Gemini is the default for study features).
- **WPM slider changes don't re-pace an in-flight playback** (pause → play applies them). Pre-existing; low priority.
- **Reader margin notes are session-scoped** (Redux only) and keyed to the current paragraph split — they don't survive an app restart. Chat history IS persisted server-side (`GET /documents/:id/chat`), just not re-hydrated into the reader yet.
- **Android share-target** ("Share → NeuroPal") deliberately deferred until the first APK is proven.
- **Phone-side watched folder** ruled out pre-exam (background restrictions; low value vs picker).
- **Modules 1–9** (Anchors, DailyLog, Companion, Visualizer, …): schemas exist, routes deliberately absent (brief §10). The old kickoff docs in `~/Downloads/NeuroPal_Instructions/` mention a Module 9 visualizer plan — treat as FUTURE, not current scope.
- Home/Anchors/Profile screens still run on mock data — only Module 0 surfaces (Library/Reader) are wired to the backend.

## 8. Development conventions

- Preserved patterns are listed in BUILD-BRIEF §9 (asyncHandler, soft-delete filters, barrel models, full-User auth loads, status state machine, vectorId pairing, relative storage paths, error mapping, two-stage RAG). Violating them is a review-blocking bug.
- Mock data is opt-in only (`EXPO_PUBLIC_USE_MOCK=true` — bundled samples, zero network, logs straight in as a fake user). Real mode surfaces every failure visibly.
- Every substantive diff gets an adversarial multi-lens review before commit (this project's two review rounds each caught real bugs: citation misattribution, stale-response races, ingest-cache mojibake, JSON-contract collapse on LaTeX).
- Commit style: `feat:`/`fix:`/`chore:` + a body that tells the next session what changed and why. Update PROJECT-STATUS (and this file when contracts/environment change) in the same commit. Push to `origin main` — other machines sync only via git.
- `.env` files are git-ignored and machine-local. Templates: `neuropal-backend/.env.example`, `neuropal-expo-app/.env.example`.

## 9. Continuation prompt (for any model)

> Read `docs/BRAIN.md`, `docs/PROJECT-STATUS.md`, and `docs/BUILD-BRIEF.md`
> in the NeuroPal repo, then continue from PROJECT-STATUS "Next actions".
> Respect BUILD-BRIEF §2 (locked decisions), §9 (preserved patterns), §10
> (scope guards). Verify the Mac Mini's LAN IP before wiring clients
> (BRAIN §3). Run the acceptance loops in BRAIN §6 after risky changes.
