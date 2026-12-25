# NeuroPal — Project Status

> **Purpose of this file:** make any fresh working session (human or Claude
> Code, on any machine) fully productive without needing prior chat history.
> Read this + `docs/BUILD-BRIEF.md`, then continue from "Next actions".
>
> **Keep it updated:** every working session that changes phase state should
> amend this file in the same commit.

_Last updated: 2026-12-25 — **round 5 on branch `v5-reader` (PR #5, stacked on
`v4-android-web`)**: a review of all code (about 165 findings, fixed), one new
reader for all four apps that works like Play Books, a calmer design
everywhere, a new web app and a new native iOS app, crisis check and help
lines shared by all, deleting an account, covers, recaps, marks that sync.
GitHub builds and tries out every app (iPhone and iPad simulators, an Android
emulator, three browsers). Rules: `docs/READER-UX.md`, `docs/DESIGN.md`. Expo
0.5.0, Flutter 0.4.0, iOS 0.2.0. The VPS still runs round 4 until the owner's
finishing command (HANDOFF §0); it also puts the web app at app.ryx007.work.
2026-11-19 — **round 4 on branch `v4-android-web` (PR #4,
stacked on `v3-apple-web`)**: day sync on every Android and web client
(check-ins, anchors, the minimum day, to-dos and Pal's brain dump follow the
person through their own server; contract `docs/DAY-SYNC.md`), the Flutter
app catches up (Home, calming steps with tap-to-call help lines, Pal the
assistant, document upload), study tools in the web reader, independent
reviews of everything with fixes. Expo 0.4.0, Flutter 0.3.0. The VPS runs
this branch; it goes public with the owner's finishing command.
2026-10-31 — **the backend is installed on the VPS**
(`/opt/neuropal`, compose project `neuropal-v2`, running privately).
`https://api.ryx007.work` goes live once the owner approves the Cloudflare
login and adds the AI key: one command, in HANDOFF §0 "VPS deployment".
The owner's priority then: Android (Expo + Flutter) and the web app first, the
native iOS app last (since 2026-12-24 iOS and web are urgent). All four
clients stay. 2026-10-29 — **round 3 on branch `v3-apple-web` (PR #3,
stacked on `v2-platform`)**: a native SwiftUI app for iPhone + iPad
(`neuropal-ios/` — sign-in, library, word-by-word read-aloud reader with
PDF and EPUB, Ask, Home, calming steps, Pal, widgets, Settings; simulator
builds + `swift test` on a Mac and in CI) and the NeuroPal web app at
`/app/` in the Next.js platform (same features, desktop-first; browser
checks against a real backend in CI). The cross-platform choice (Expo vs
Flutter) is still the owner's. Round 2 (2026-10-24) on `v2-platform`: the backend moves to the Contabo VPS behind a Cloudflare
Tunnel (https://api.ryx007.work, `deploy/vps/`, written and tested, **not yet
deployed** — waiting on SSH access), sign-in for the public server, the
keyboard fix (react-native-keyboard-controller), the draggable check-in
slider, Signal motion, the Pal assistant (bubble + sheet) and an Android
home-screen widget. Expo 0.3.0, Flutter 0.2.0. Round 1 (2026-10-23): two
skins, Make it yours, Signal Home, appearance sync, Flutter app, Next.js
platform, iOS widgets, CI. Read `docs/PLATFORM-PLAN.md` and HANDOFF §0 first;
everything below describes `main`.
Previous update: 2026-08-04 (port split — web app on :8081, API on :4000, with
a proxy that preserves the zero-baked-URL / any-domain property; adversarial
proxy hardening; README/BRAIN de-staled for collaborators; `docs/HANDOFF.md`
added. Prior line: 2026-07-08 reader/notes/visualizer overhaul. Full history
in the phase table below and in `docs/BRAIN.md`.)_

---

## What this project is right now

Single-user, local-first personal study tool (pivot per `docs/BUILD-BRIEF.md`).
Owner is preparing for a physics PhD oral exam. Only **Module 0** matters:
**upload document → karaoke TTS read-back → RAG Q&A grounded in the document.**

Monorepo layout:

```
NeuroPal/
├── neuropal-backend/     Node/Express + Mongo + Qdrant + Ollama + provider-agnostic AI
├── neuropal-expo-app/    Expo SDK 55 app (Android/iOS/web) — 7 screens, Redux
├── docs/                 BUILD-BRIEF.md (spec) · PROJECT-STATUS.md (this file)
└── _archive/             design refs, wireframes, old prototypes
```

Topology: backend on the **Mac Mini M4** (`:4000` + Docker Mongo/Qdrant +
Ollama), all other devices are LAN clients. See
`neuropal-backend/docs/MAC-MINI-SETUP.md` for the full bring-up.

## Phase state (per BUILD-BRIEF §4)

| Phase | State | Notes |
|---|---|---|
| **0 — Local infra** | **✅ ACCEPTED on the Mini (2026-07-07)** | Docker Mongo 8 + Qdrant up (named volumes), Ollama serving `nomic-embed-text` + `qwen2.5:7b`. All §6 checks green: Qdrant collections, Mongo ping `{ok:1}`, Ollama tags, `/healthz`. |
| **1 — Backend + AI layer** | **✅ ACCEPTED on the Mini (2026-07-07)** | Real PDF (arXiv 1401.4118, Lvovsky "Squeezed light", 21pp/16k words) → `ready` in ~10s → `/text` returns full text → `/query` grounded `{answer, citations[{chunkId,page,excerpt}]}` via **gemini-2.5-flash** (mode:rag, 8 chunks) AND via **ollama qwen2.5:7b** (correct answer; citations empty — tolerant-parse contract held). Added missing `GET /api/auth/me` (frontend boot probe 404'd without it). |
| **2 — Native frontend (S24)** | **WIRED + VERIFIED on Expo web — S24 acceptance via the APK** | Mock opt-in, visible errors, real upload/polling/query (2026-07-07). 2026-07-08: TTS rebuilt on `services/tts.js` (chunked utterances — Android caps ~4k chars — with `onBoundary`-driven karaoke + estimator fallback), big-doc windowing (Parts of 40 paragraphs, view follows the voice), long-press → `/explain`. |
| **3 — Web target (Macs)** | **WORKING** | Bundles + full Module 0 loop verified in browser (login → library → 216k-word book in parts → karaoke → cited Q&A → study sheet). Web upload fixed (real `File` in FormData). TTS boundaries via expo-speech web. |
| **4 — Exam-prep endpoints** | **DONE + UI** | `routes/study.js`: summarize/quiz/cheatsheet/explain on `aiProvider` with even chunk-sampling (budget: gemini 120k chars, ollama 8k). Gemini now schema-constrained JSON + tolerantParse escape-repair/salvage (LaTeX answers broke the old parser). `StudySheet` modal in the Reader (school icon). Verified on the QFT notes + Moby Dick. |
| **5 — APK + accessibility** | **APK PIPELINE UP (local Gradle)** | `expo prebuild` + `gradlew assembleRelease` on the Mini. Gotchas solved: JDK17 toolchain (user-level Temurin + gradle.properties), `expo-build-properties` for cleartext HTTP, `babel-preset-expo@55` pin (57 broke Hermes). See BRAIN §6 runbook. Accessibility sweep still pending. |
| **Extras (2026-07-08)** | **DONE** | Real EPUB extractor (adm-zip, OPF spine). Ingest `progress` 0→1 on Document (books show live % while embedding). **Inbox drop-folder**: `~/NeuroPal-Inbox` watched (chokidar) — drop a book, it auto-ingests (verified with a 216k-word EPUB). |
| **Redesign D1–D12 + feature battery (2026-07-08)** | **DONE (browser-verified)** | D1 drawer nav, D2 Settings screen, D5 glass toasts, D7 Toolbox, D8 Play-Books reader (top bar/TOC/display sheet), D9 KaTeX (served from `/katex`), D10 Tidal player (WPM→950), D11 collapsible arXiv+Scholar search in Library, D12 Qiskit-grade Bloch sphere (drag state, presets, dotted arcs, live ⟨σ⟩) + AI viz via `POST /api/viz/spec`. Annotations/highlights/bookmarks (backend-persisted, word-anchored), text selection (long-press native / menu-armed web), go-to-page, chapter TOC jump, md/docx/pptx/djvu/txt import, markdown edit-on-the-fly (`/raw`), notes color wheel + hex, note export PDF/PNG/SVG. Reader text de-dup via chunk `overlapChars` (all docs reingested). |
| **Feedback round (2026-07-08, phone-tested)** | **DONE (browser-verified)** | Toast now auto-hides/closes (own host, dumped the broken lib). Reader Ask opens a real Q&A sheet; study Summary/Quiz/Cheatsheet/Flashcards all work via Gemini→Ollama quota fallback. Audible-style per-chapter player (chapter scrubber, ⏮/⏭, CH n/N, TOC durations) + unicode-equation cards. Home MVD + Next Anchor editable; Toolbox Planner + To-Do; pomodoro any-value; reminders fire via in-app popup + honest scheduling + Google Calendar template link; Settings system-voice picker. |
| **Reader player A/B (2026-07-09, browser-verified)** | **DONE** | D8–D10 2-reader mockups: unified Tidal player as one component, two heights — docked mini (A, default) expands to full-screen now-playing (B), collapses back. Chapter-scoped scrubber, ◀/▶ = prev/next chapter, tone + WPM (pill→stepper), gradient cover, Ask. Backend tandem: `GET /:id/progress` + reader restores position on open and heartbeats on pause/seek/blur/background (Audible resume). 6-agent fidelity review, 14 findings applied. |
| **P1 — equations (2026-07-09, work order §2)** | **DONE (accepted on arXiv + Walls–Milburn + Griffiths slices)** | Extraction tiers: `arxiv-latex` (e-print LaTeX source; import persists `meta.arxivId`) → `nougat` (neuropal-mathserve, FastAPI + facebook/nougat-small on MPS :8077, math-density-gated) → pdf-parse/OCR; `Document.extractor` records the tier. Math-atomic chunker (never splits $…$). Reader: KaTeX display blocks + unicode-prettified inline math as single karaoke units; TTS never reads raw LaTeX — Speak-equations toggle (skip / "equation" / rule-based read-aloud) in Aa sheet + Settings. Fixed a speakFractions infinite loop (brace-less \frac12). 5-lens adversarial review: 22 verified findings, all fixed — incl. mathserve auth (shared token + Host check + path allowlist), JOBS eviction, nougat anti-repetition + MPS-OOM handling, $-pairing (currency/wrapped-inline), symlink-safe \input resolution, duplicate-import 409, and Ollama embed `num_ctx: 8192` (default 2048 500'd on dense-LaTeX chunks). |
| **P2 — chapters/TOC (2026-07-10, work order §3)** | **DONE (accepted: arXiv sections · Walls outline · Griffiths detect · client sectioning)** | Real structure per tier → `Document.toc` (LaTeX \sections, nougat headings, EPUB nav/ncx titles + spine boundaries, PDF outline via pdfjs-dist with junk-bookmark title recovery + strict running-head fallback w/ dedupe). Anchors resolved against chunk-reconstructed text (client index parity by construction). `/text` serves toc; reader builds real chapters (proportional page mapping, (cont. N) splitting, front-matter section) — synthetic Parts only when no structure exists. Verified: arXiv 7 sections → 12 named reader sections with exact boundaries; Walls 22 chapters from a junk-bookmark outline. NOTE: legacy docs ingested before P2 have no `toc` until reingested. |
| **P3 — sync (2026-07-11, work order §4)** | **DONE (browser-verified over MagicDNS; S24 needs the new APK installed)** | Diagnosis confirmed: reachability/config, not architecture. Tailscale brought up on the Mini (already authenticated) → MagicDNS `ryx-mac-mini.<tailnet>.ts.net`; the S24 was already enrolled in the tailnet. `ApiLink` now resolves among CANDIDATES (web same-origin :4000 → MagicDNS → LAN IP) via `/healthz` probe at startup / on "Check now" / after any no-response error; axios instances re-point live. Settings got a "Backend connection" group (state + active host + per-candidate latency + Check now — verified live in browser: Connected, MagicDNS active 82ms, LAN 77ms, preference order wins over latency). Web re-exported and APK rebuilt with both URLs baked; published to `/apk` (correct Android MIME type confirmed). Owner to-do: install the new APK, keep Tailscale ON on the phone, confirm Tailscale "Start on login" on the Mini, optional router DHCP reservation. |
| **P4 — reader (2026-07-11, work order §5)** | **DONE (browser-verified over MagicDNS; S24 audio/swipe acceptance needs the new APK)** | §5.1 real word↔page anchors: tiers with page knowledge emit `pagesText` → `resolvePageAnchors` fingerprints pages against the canonical paragraphs → `Document.pageMap` + REAL per-chunk citation pages (null = honest "source N"); mathserve returns `markdown_pages` (12/12 pages exact on the JC slice; arXiv 19/21 via LaTeX↔pdf-text cross-match); reader `pageSync` makes view toggles/go-to-page/bookmarks resolve from one shared anchor BOTH directions (verified: text Ch2 ↔ page 10 ↔ "Detection" Ch7). §5.2 wrong-doc bug dead (docs[0] fallback removed + drawer forwards live docId + id falls back to session), playback survives navigation (Now-playing pill returns to it; Player pill re-summons chrome; ended session restarts). §5.3 ≥44px labelled nav FAB on every screen via screenLayout overlay, above the docked player on Reader, hidden under expanded player; swipe native-only. §5.4 truthful chips + title search + empty state, GET /documents `?type=&status=&q=` + ReadingSession join (readingProgress/lastReadAt — Home resume card now shows the actually-last-read book). Review: 4-lens workflow died on the monthly spend limit (agents errored, zero findings returned) → solo adversarial pass; 1 fix applied (resolvePageAnchors early-bail on fingerprint dry streak, smoke-tested). Legacy docs need reingest for pageMap/real citation pages. |
| **P5 — visualizer (2026-07-11, work order §6)** | **DONE (browser-verified over MagicDNS)** | §6.1/6.2 six new VERIFIED hand-written templates in `vizTemplates.js`: **Hong–Ou–Mandel exactly per spec** — P_coinc=½[1−V·e^{−(Δt/τc)²}], Monte-Carlo pairs with drawn bunching paths, live dip plot + Δt marker, counters reset on slider change (verified live: 0/3193 coincidences at Δt=0 V=1; curve → ½; browser screenshot) — plus single-photon double-slit (dot-by-dot buildup matching the cos²·sinc² overlay; fringe spacing readout exact), 1D wells (infinite/finite/harmonic + barrier; finite well solves the transcendental equations, E₁ and κa verified exact), Mach–Zehnder (block-an-arm kills interference), hydrogen radial/angular (general Laguerre/Legendre recurrences, n≤5). AI path (`/viz/spec`) now template-matches FIRST ('hong ou mandel dip'→hom, 'tunnelling…barrier'→wells, curl-verified) and free-generates only novel asks, labelled **AI-GENERATED — UNVERIFIED PHYSICS** (verified live with an RC-circuit generation — which also proved novel prompts still work). §6.3 `SavedSimulation` model + `/api/simulations` CRUD (validator shared with the generator; soft-delete) + Saved tab: save/reopen/delete verified in-browser for both kinds, spec persisted (AI sim: 2.8k-char drawJs round-trips). §6.4 3D WITHOUT the heavy native dep: hand-rolled canvas 3D — rotating hydrogen |ψ_nlm|² point cloud (CDF-sampled from the real density, drag-to-orbit, painter depth) + free-rotating Bloch sphere (Drag: state ↔ view toggle) — expo-gl/three not needed, zero APK risk. Review: solo adversarial pass (spend limit; all 11 embedded template scripts parse-validated, physics spot-checked in node). |
| **P6 — typed notes (2026-07-11, work order §7)** | **DONE (browser-verified over MagicDNS)** | `Note` model — BOTH kinds through one synced backend model: typed (canonical **Markdown**, inline `$…$`/`$$…$$` math) + ink (the strokes that were AsyncStorage-local-only pre-P6; client migrates them up once on open) — + `/api/notes` CRUD (asyncHandler/{error}/soft-delete; kind immutable on update) with optional `documentId`+`anchor{wordStart,wordEnd,page}`. Client: notesSlice is thunk-driven against the backend (curl-created notes appeared in the UI = sync proven); NotesScreen lists both kinds with labelled Typed/Ink entry FABs; **TypedNoteEditor** = markdown-first editor (toolbar B/I/H/list/code/$…$/$$…$$, 44px targets) with live preview that renders headings/lists/bold/italic/code AND math through the reader's own pipeline (KaTeX verified in-browser: BS unitary rendered). Deviation from the work order's tentap RECOMMENDATION, deliberately: tentap has no inline-$ math and weak web support; markdown-first hits every acceptance criterion with zero new deps. Reader ⋮ → "Typed note here" creates a doc-anchored note (verified live: wordStart 11591 + **page 19 via the P4 pageMap**, cursor paragraph quoted as seed) and opens the editor — handoff via redux `pendingOpenId`, NOT route params (params to never-unmounting drawer screens proved unreliable again; same class as the P4 wrong-doc bug). Export: `.md` (canonical) + `.txt` (markdown stripped, math verbatim) via the existing share/download machinery; ink keeps PDF/PNG/SVG. Review: solo pass (spend limit). |
| **P7 — performance (2026-07-11, work order §8)** | **DONE (measured on web/M4; S24 Hermes profile handed to owner)** | Profile-first, honored honestly: rAF frame-delta sampling during Cohen (948pp) playback on the M4 web build showed **zero jank BEFORE any change** (997 frames, 100fps, worst 12.1ms, 0 frames >33ms) — so the heavy §8 rewrites (flash-list, text-out-of-redux, boundary throttling) are NOT justified by measurement and were deliberately skipped: the reader already renders one ≤40-paragraph Part, the pages view is a virtualized FlatList, the Library grid is ~10 cards, and karaoke was already paragraph-isolated by `paragraphHighlightEqual`. What WAS measurably wasteful (CPU per karaoke tick, invisible on M4 but real on the S24's slower JS core): per-boundary `ranges.find` linear scans over the whole doc's ranges × every visible paragraph + a display-math regex + a chat filter per paragraph, re-tokenizing the active paragraph per tick, and un-memoized MathView WebViews entering reconciliation every tick. Fixed: `rangeByPid`/`latexBySection`/`chatByPid` maps memoized in ReaderBody (O(1) per paragraph), `tokenizeMathParagraph` memoized in ParagraphText, `memo(MathView)` both platforms. After: 998 frames, 100fps, p95 11.8→11.2ms, still 0 long frames. Owner to-do for the on-device half: play a big book on the S24 with the new APK — if anything stutters, `npx expo start` + Hermes sampling profiler (dev menu → Enable Sampling Profiler) and send the trace. |
| **P8 — reminders (2026-07-11, work order §9)** | **CODE DONE (web-verified; closed-app firing + channels need the new APK on the S24)** | Android **channels per category** — medication (MAX importance, heavy vibration) / anchor / reminder / pomodoro (soft) — every schedule tagged `data.{kind,refId}`. **Re-arm on launch** (`rearmSchedules` in AppProviders bootstrap): Android drops OS schedules on reboot; launch now cancels+rebuilds anchor DAILYs and reschedules any future one-shot whose refId vanished — idempotent, never prompts. **Anchors now actually schedule OS notifications** (they never did — only Toolbox reminders had scheduleAt): a DAILY per anchor, med-shaped anchors auto-ride the medication channel; edits resync via a debounced store subscription. Toolbox: Reminder/Medication category chips; pomodoro rides its own channel. **§12-approved scopes:** expo-calendar (per-reminder "add to device calendar" button; Google-link kept) + expo-location (AnchorEditor "also fire at my current location" pin; foreground proximity check fires anchor notifications when Home gains focus in-radius, 45-min cooldown — closed-app geofencing deliberately deferred: needs background-location + TaskManager + on-device iteration; time-based anchors already cover closed-app). app.json plugins updated (permission strings). Owner acceptance on the S24 with the new APK: set a morning anchor + a medication reminder → both fire app-closed on distinct channels; reboot the phone, open the app once → schedules re-arm. |
| **Triage Issue 1 — ingest AggregateError (2026-07-12)** | **FIXED (root cause proven, boot-persistent)** | ROOT CAUSE (evidence, not guess): the Mini rebooted Jul 11 15:09; Docker/pm2 were brought back by hand but **Ollama never restarted** — every upload extracted fine (pageCount written) then died at embedding with `ECONNREFUSED ::1:11434; 127.0.0.1:11434`, surfaced only as bare "AggregateError". Discriminating test: tiny txt/PDF/EPUB ALL failed while Ollama was down (→ dependency, not scale) and all reached `ready` after restoring it. FIXES: ① error unwrapping (`describeIngestError` flattens err.errors[]+cause) + `Document.ingestStage` — failures now read `failed at embedding (chunk 0/1): ECONNREFUSED …` (verified live); full stack + errors[] to pm2. ② Boot persistence: Ollama LaunchAgent (`~/Library/LaunchAgents/com.neuropal.ollama.plist`, RunAtLoad+KeepAlive — survives reboot AND crashes), Docker Desktop AutoStart false→true + Login Item, compose already `restart: unless-stopped`, `pm2 save` done; **`pm2 startup` still needs owner sudo** (command in report). ③ Scale hardening while in there: embed retry w/ backoff (1s/4s/10s on ECONNREFUSED/RESET/timeout/429/5xx), windowed embed→upsert→insert (200/window — memory bounded, per-window durable checkpoints), deterministic uuidv5 point ids (idempotent re-upserts), **failed ingests RESUME from the last committed window** (/reingest keeps chunks on failed docs; pipeline self-verifies text-head compatibility). ④ `GET /healthz?deps=1` reports mongo/qdrant/ollama/extractor up/down+latency; Settings → Backend connection shows the four rows. ⑤ Failed docs: Library card CTA is now **Retry ingest** (real error in subtitle), Reader failed-state gets a **Reingest document** button. Extractor fallback (nougat down → pdf-parse, never a failed doc) verified pre-existing. Both Griffiths books reingested to `ready` (PDF: 519 chunks, 9-chapter TOC, 566/644 pages anchored; EPUB: 475 chunks, 182 nav titles). |
| **Triage Issue 2 — nav FAB removed (2026-07-12)** | **DONE (web-verified; native = S24 tap)** | The floating bottom-left hamburger is gone — component, mounts, styles, clearance constants (grep-verified no remnants). Drawer access after removal: **native** = drawer edge-swipe (navigator-level gesture, works even with Reader chrome hidden) + header hamburger on all headered screens + the Reader top bar's new hamburger; **web** = persistent header hamburger on every screen INCLUDING the Reader (added to ReaderTopBar) plus a minimal top-left hamburger that appears on web whenever the Reader chrome is hidden (verified live: opens the drawer mid-immersion). Tap-to-restore-chrome unchanged. The bottom-right now-playing/Player pills are NOT the rejected element and remain (they carry the P4 playback-survives-navigation acceptance). |
| **Owner decisions round (2026-07-12)** | **DONE** | ① `pm2 startup` executed by owner (verified: `com.PM2` launchd daemon enabled) — boot persistence now complete (pm2 + Ollama LaunchAgent + Docker AutoStart). ② The 8 soft-deleted books stay deleted per owner ("build the library properly moving forward"); the 4 tiny triage test docs removed too. ③ `neuropal2-api` (foreign Codex checkout, :4100, shared Mongo) stopped + deleted from pm2 + saved; re-enable steps in BRAIN §3. ④ **AUTO two-pass ingest shipped and proven E2E**: fast pass never waits for Nougat → math PDF `ready` in ~20s (was minutes); density/forceMath queues a serial background Nougat upgrade that builds everything while old chunks still serve, then swaps in seconds; failures never degrade; interrupted upgrades re-arm on boot; cards show "· math upgrade running…" and the chip flips PDF-PARSE→NOUGAT. Evidence: slice reingest → ready@pdf-parse 20s → nougat/done, 55 `$$` blocks, pageMap 11/12. Known lesser path: upgrade-pass TOC re-resolve lacks the raw pages array (junk-outline title recovery weaker than first pass; real outlines unaffected). |
| **Triage Issue 0 — reachability made permanent (2026-07-17)** | **DONE (web-verified; APK rebuilt)** | DIAGNOSIS: Mini healthy (pm2/API up 5 days, 0 restarts — the Jul-12 boot-persistence held; all healthz deps green). The outage was CLIENT-side: **DHCP drifted again (.169 → .229)** killing every APK's baked LAN fallback, while the **S24's Tailscale was off** (last seen 9h) killing MagicDNS resolution — both candidates dead at once. FIXES: ① **runtime-editable Backend address** in Settings (AsyncStorage `neuropal-api-override`, probed FIRST, applied to live bindings immediately, baked env = seed only) + Save & test button → no more APK rebuilds for IP moves, ever; ② **global offline banner** (floats over every screen when ALL candidates fail, names the tried host, tap = retry) — verified live: banner appeared under a forced all-fail, recovery on tap, bogus override rescued by remaining candidates (designed safety net). Already-done items verified, not redone: pm2 startup (owner, Jul 12), compose `unless-stopped`, Ollama LaunchAgent, mathserve on pm2, Tailscale up on Mini + S24 enrolled. OWNER ACTIONS: turn Tailscale ON on the S24; router DHCP reservation (the Mini’s Wi-Fi MAC → 192.168.3.169) which also revives old APKs' fallback. |
| **Triage Issue 1 — EPUB dual-representation reader (2026-07-19)** | **DONE (web-verified E2E on the Griffiths EPUB; native karaoke = S24 tap)** | ROOT CAUSE (owner-verified, confirmed live): publisher math EPUBs ship equations as `<img class="math_">` JPEGs with `alt="image"` — `htmlToText()` stripped ALL tags to spaces, so equations vanished and `un<em>likely</em>` → "un likely". ADOPTED the dual-representation reader: **DISPLAY** = backend serves the epub read-only (`GET /:id/epub-manifest` = spine + NESTED toc + page-list; `GET /:id/epub/*` = zip-key lookup, `..` rejected, correct content-types, 24h cache) and `EpubReader.jsx` renders ONE spine chapter of publisher XHTML in a WebView/iframe with `<base>` → publisher CSS/images/fonts untouched, app CSS layered on top (4 themes + Publisher font option + size/spacing/margins, live-injected without reload); readable the MOMENT the upload lands. **AUDIO/RAG** = injected runtime TreeWalks the live DOM once → token stream to RN → TTS speaks THAT stream (one tokenization by construction), onBoundary → `epubHighlight(i)` → CSS Custom Highlight API (span-wrap active-paragraph fallback), tap-word = caretRangeFromPoint seek, equations = one placeholder token honoring Speak-equations; fixed `htmlToText` for RAG (inline tags glue — "unlikely"; `<img>`/`<math>` → `[equation]`/`[alt]`; td/th spaced). **STRUCTURE** = real nested TOC (Griffiths: 178 nodes, Part I → 1 The Wave Function → 1.3.1), real page-list pages only when shipped (Griffiths has none → chapter titles, never fabricated), progress = (spineIndex, wordIndex) in ReadingSession (`lastPage`=spine), annotations pack (spine,token) into the existing word-index fields. EVIDENCE (browser E2E): §1.1 renders publisher-exact (21/21 images incl. 20 math JPEGs, both publisher stylesheets), tap "classical" → karaoke range lands on "classical", Play → speechSynthesis boundaries advance highlight ("classical"→"position"), Sepia → iframe repaints `#F3EBDD` live, progress saved `lastPage:8, lastWordIndex:76`, `htmlToText` unit-verified. PDFs keep their path untouched; Library upload card hints "for books, EPUB gives the best math rendering". |
| **Triage Issue 2 — unified notes canvas (2026-07-19)** | **DONE (web-verified E2E; S-Pen routing + pressure need the S24 APK)** | Typed and Ink merged into ONE Samsung-Notes-style canvas: `Note{kind:'canvas', blocks:[{id,type:'text',x,y,w,content:<Markdown>}], strokes}` on a single growing page. `CanvasNoteEditor` replaces both editors (TypedNoteEditor deleted; its Markdown+math renderer extracted to `notes/markdownPreview.jsx`); Notes list has ONE "New note". Toolbar: Select/Type · Pen · Highlighter · Eraser · Undo (snapshot stack, 50 deep) + the existing color wheel/custom color/3 widths. **Input routing (REPORTED API):** RN new-arch POINTER EVENTS (`onPointerDown/Move/Up`, Fabric W3C dispatch, RN 0.83 + newArchEnabled) supply `pointerType`/`pressure`; the classic RESPONDER system supplies canvas-local geometry and steals the gesture from the ScrollView via `onStartShouldSetResponderCapture`. Type mode: only pointerType `'pen'` inks (S-Pen ALWAYS draws, even over a text box); tap empty = new text box editing immediately, tap box = edit, header handle = drag to move, ✕ = delete. Pen/Highlighter/Eraser: `'pen'`+`'mouse'` draw, `'touch'` scrolls (palm rejection); devices with no pointer events fall back to responder-only (everything draws — degraded but functional). Pressure scales stroke width (mean over stroke, 0.55+0.9p). **Migration lossless + one-way:** legacy typed → one full-width block (server KEEPS `contentMarkdown` too), ink → strokes; PUT only permits kind→'canvas' (downgrade refused — curl-verified). **Export:** PDF/PNG/SVG flatten renders BOTH layers (strokes as paths + wrapped `<text>`); Markdown = blocks in reading order with `[ink drawing]` markers per stroke cluster (unit-verified ordering). **E2E (web):** tap→box→`**bold** $\hbar\omega$` renders, mouse circle inks in Pen mode, drag moved exactly (90,70), Undo restored (0,0), server sync verified (`kind:canvas`, block x=62,y=80 + 17-pt stroke), legacy "Squeezed light" typed note opened in canvas and upgraded losslessly. FIXED during E2E: RN-web Pressable press events lack `locationX` → NaN block coords → server 400; coordinates now fall back to `offsetX` and non-finite taps are refused. S24 items for owner: S-Pen inks in Type mode, finger scrolls in Pen mode, pressure width, export share sheets. |
| **Front-end / API port split (2026-07-27)** | **DONE (verified E2E in the browser + curl)** | The web build now has its OWN process and port: `neuropal-web` (`neuropal-backend/src/webServer.js`) serves `WEB_DIST` on **:8081**; `neuropal-api` on **:4000** is API-only (`GET /` there returns the 404 envelope; the old static mount is now behind `SERVE_WEB_FROM_API=true`, default off). **:8081 PROXIES `/api`, `/healthz`, `/katex`, `/apk` → :4000** rather than having the browser call :4000 cross-origin, which is what preserves the 2026-07-26 relative-path property — the bundle still contains ZERO backend URLs, so it deploys at any domain, and relocating the API is one `API_PROXY_TARGET` edit instead of a rebuild. Proxy is hand-rolled on node:http (**no new dependency**), streams both directions (no buffering — a 96 MB APK and multipart uploads pass through), forwards X-Forwarded-*, and installs **no body parser** so request bodies pipe intact. Three things made the proxy mandatory over plain CORS (all confirmed by a 5-agent sweep): KaTeX (`mathViewHtml.js` injects `${apiHost}/katex/…` → `/katex/…` into a *sandboxed srcdoc* iframe that resolves against the page origin), the EPUB reader's injected `<base href="/api/documents/:id/epub/<dir>/">`, and `/healthz` (fetched directly by ConnectionStatus, and the ApiLink probe). Registering the proxy BEFORE the SPA fallback also kills the sharpest failure mode the sweep predicted — an SPA server answering `/healthz` with `index.html` would report a *falsely healthy* backend; measured instead: API stopped → real **502 in 6 ms**, web shell still served, recovery with no web-server restart. EVIDENCE: `:8081/` 200 html · `:4000/` 404 `{"error":"Not found"}` · `/healthz?deps=1` all four deps green through the proxy · `/katex/katex.min.css` 200 text/css + **screenshot of rendered KaTeX equations** · `/apk` 200 `application/vnd.android.package-archive` 96 MB · EPUB `<base>` resolved to `http://localhost:8081/api/documents/…/epub/text/` with **18/18 publisher equation images + 2 stylesheets loaded** · POST/DELETE `/api/notes` round-tripped and confirmed in Mongo · SPA deep links (`/library`, `/reader/abc`) 200 html · Settings shows "Connected / this server". Metro's default port IS 8081, so `.claude/launch.json` moves the dev server to **8082** (dev still guesses `<hostname>:4000` — it has no proxy). `pm2 save` done, so both processes return on boot. **Adversarial review of the hand-rolled proxy** (4 lenses → refute each finding): 17 raised, 10 refuted as LAN-irrelevant (X-Real-IP spoofing, absolute-form targets, SSRF), **7 confirmed — which collapse to 3 distinct bugs**, each found independently by 2–4 lenses (the convergence is the signal). All three were reproduced first-hand on Node 20.20 before fixing, and all three are fixed: (a) no `error` listener on `upstreamRes`, so an API death mid-response left the browser **hanging forever** — measured 3s+ hang → correct abort in 155ms; (b) only `req.on('aborted')` was handled, which never fires when the client vanishes during the RESPONSE, so every abandoned download leaked a socket AND left the API generating a body nobody reads — measured upstream-saw-abort 0 → 1 after adding `res.on('close')`; (c) forwarding a client `Trailer` header onto a **bodyless** request throws an uncatchable ERR_HTTP_TRAILER_INVALID that **kills the process** — one unauthenticated `printf 'GET /api/documents HTTP/1.1\r\nHost: h\r\nTrailer: X\r\n\r\n' \| nc host 8081` is enough; fixed by stripping hop-by-hop headers (RFC 7230 §6.1) both directions. **Process note on (c):** I first called it a false positive after it failed to reproduce — my two attempts both sent a request BODY, and the crash only fires on a bodyless request, so a curl-shaped test misses it entirely; re-testing the reviewer's exact netcat vector against a replica of the pre-strip code produced `UNCAUGHT ERR_HTTP_TRAILER_INVALID`. The fix was already correct; only my characterisation was wrong, and the code comment now carries the real repro. Also added an `EADDRINUSE` listener that names the likely culprit (a stray `expo start --web`) instead of pm2 restart-looping in silence. Deliberately NO upstream timeout: long ingest uploads are legitimate, the client already sets its own axios timeouts, and (b) now tears the upstream down when the client gives up. NOT a regression, found while verifying: equation iframes report `scrollHeight` 0 so `MathView.web.js` keeps its 64px default and tall math clips — reproduced identically with relative AND absolute hosts, so it predates this work (spawned as a separate task). |
| **Triage Issue 3 — legacy docs, math evidence, TOC (2026-07-12)** | **DONE (evidence in report)** | (a) Maintenance path shipped: per-doc **Reingest** + **Reingest (math)** in the card long-press sheet (math = `{forceMath:true}`, bypasses the density probe), **Reingest all** in Settings (sequential backend queue), and an **extractor chip** (NOUGAT/ARXIV-LATEX highlighted vs PDF-PARSE/LEGACY) on every card. (b) WHERE MATH DIES, with raw /text evidence: the CURRENT pipeline is fine — the nougat JC slice stores real LaTeX (68 `$$` blocks incl. `$$H=\sum_k \hbar\omega b^\dagger b + …\tag{10.23}$$`, 100 inline spans) and KaTeX renders it; the mangled screenshot was a LEGACY pdf-parse doc. NEW finding: the Griffiths 3rd-ed PDF's text layer **drops equations entirely** (0.37 math-glyphs/1000, 13 '=' in 850k chars — "1 eV = J.") so the density probe can't see it → that class needs the force-Nougat button, not a heuristic. (c) two-pass ingest = ⟨DECISION⟩ answered in report, not implemented. (d) real TOC (§3) IS landed (eb452e2) — the 40-entry "Pa…" screenshot was a legacy doc ingested pre-P2. **Separate finding:** the owner's 8 legacy books were soft-DELETED Jul 11 17:29–:30 (by the owner or the second Codex-checkout API, not this session) — recoverable for 30 days on request. |

## Decisions log (locked — do not re-litigate)

- **Auth = JWT + `LOCAL_MODE`** (brief §2.7). A JWT→opaque-sessions migration
  was built earlier, then reverted by a repo restore; brief locks JWT. The
  orphan `Session.js` model was deleted; `jsonwebtoken` restored to deps.
- **Gemini SDK verified 2026-07-05:** package `@google/genai` (v2.10.0),
  `new GoogleGenAI({apiKey})` → `ai.models.generateContent({model, contents,
  config})` → `response.text`. Old `@google/generative-ai` is dead (0.24.1,
  frozen). Default model `gemini-2.5-flash` (free tier).
- **Embeddings:** local Ollama `nomic-embed-text` (768-dim). Env var is
  `OLLAMA_EMBED_MODEL` (legacy `OLLAMA_MODEL` still accepted). `EMBEDDER=mock`
  exists for infra-less dev.
- **Local reasoning fallback:** `qwen2.5:7b` via Ollama `/api/chat` with
  `format:'json'` for contract reliability.
- **Git:** local `.git` was corrupt (zip-extraction damage) and was re-initialized
  on 2026-07-05. Old GitHub history preserved under branch `legacy/pre-pivot`;
  `main` now carries the clean local-first baseline.

## Gotchas that already burned time (don't repeat)

1. **Re-extracting zips over the repo** produced `file(1).js` duplicates and
   corrupted `.git`. Never unzip over the working tree again — `git pull` is
   the only sync mechanism now.
2. `.env` is git-ignored — every new machine needs it created (see
   MAC-MINI-SETUP §2) or `scp`'d from a working machine.
3. The mixed zip snapshot had `models/index.js` exporting a deleted `Session`
   model and `package.json` missing `jsonwebtoken`. Both fixed. If the server
   won't require, check the barrel first.
4. Frontend `src/services/network.js` silently serves **mock answers** when
   `EXPO_PUBLIC_API_BASE_URL` is unset — the app looks "working but
   disconnected". Fixing this is the FIRST Phase-2 task (brief §4 Phase 2).

## Next actions (in order)

> Full mid-flight context, established root causes (don't re-derive), and
> rejected alternatives live in **`docs/HANDOFF.md`** — read it first.

**v2 (branch `v2-platform`, PR to `main`):** milestone M1 per
`docs/PLATFORM-PLAN.md` §5 is built: Expo app 0.2.0 and the Flutter app
"NeuroPal F" (both APKs handed to the owner 2026-10-23), the Next.js
platform site, iOS widgets (simulator-built in CI), CI for everything.
Round 2 (2026-10-24, HANDOFF §0) adds the cloud server, sign-in, the
keyboard fix, the check-in slider, the Pal assistant and the Android widget
(Expo 0.3.0, Flutter 0.2.0).
Next gates, in order:
1. **Deploy the VPS stack** as soon as there is SSH access (HANDOFF §0
   round 2): `install.sh`, then check `https://api.ryx007.work/healthz?deps=1`
   and register the owner's account with the invite code from
   `deploy/vps/.env`.
2. Owner acceptance on the S24, the widget included.
3. The AI-provider decision (HANDOFF §0).

Then M2: Focus soundscapes in Expo, a Signal pass over
Library/Notes/Toolbox, Flutter catch-up (Pal, Home, interpreters, two-way
sync), and the evidence-ranked tools in the project doc
`claude/nd-tools-research.md` (if-then planner, sleep coach, safety plan,
Now/Next timeline first).

0. **S24 on-device acceptance (the only real work left).** Everything is
   browser-verified; these paths exist only on the phone. **The APK on
   `/apk` is from before the EPUB reader, notes canvas, port split and
   equation fix — rebuild it first** (BRAIN §6 runbook), then check:
   EPUB reader (instant open, exact equations, karaoke, tap-to-seek); the
   unified notes canvas **S-Pen `pointerType` routing** (pen inks in Type
   mode, finger scrolls in Pen mode, pressure → width — never verified
   off-device); **equation sizing on the native WebView** (the web half is
   fixed and verified in `d1d3088`, but `MathView.js`'s `postMessage` host
   was only read, not run); share-sheet exports.
   Note the APK reaches the API directly on `:4000` — the :8081 web server is
   irrelevant to it — so if it can't connect, use Settings → Backend address.
1. **Router DHCP reservation for the Mini** (owner action) — it's on `.229`
   again, so this still isn't done: router → Address Reservation → the
   Mini's Wi-Fi MAC → `192.168.3.169`. Until then baked APK LAN fallbacks
   keep dying on drift; the Settings backend-address override is the
   workaround.
2. **Collaborator write access** (owner action) — repo is public (clone/fork
   works already); add a friend at
   `github.com/Ryx007/NeuroPal/settings/access` to let them push.

**Machine facts (Mini):** WiFi is `en1`, **currently `192.168.3.229`** (DHCP
drifted off `.169` — see action 1). Repo: `~/Documents/Gitkraken/NeuroPal`.
Serving is now TWO processes: `neuropal-web` :8081 (web app + proxy) and
`neuropal-api` :4000 (API only) — the baked `EXPO_PUBLIC_*` addresses only
matter for the APK now, since web resolves the API relative to :8081.

## How to continue with Claude Code on another machine

```bash
git clone https://github.com/Ryx007/NeuroPal.git && cd NeuroPal
claude   # then: "Read docs/HANDOFF.md, then docs/BRAIN.md, then continue from PROJECT-STATUS 'Next actions'."
```

To also bring the backend + data up on that machine (Mongo dump, Qdrant
snapshots, uploaded files), use the owner's travel scripts:
`scripts/pack-for-travel.sh` on the Mini → USB → `scripts/unpack-on-laptop.sh`
on the laptop (starts all three services under pm2). Code comes from git;
models re-download.
