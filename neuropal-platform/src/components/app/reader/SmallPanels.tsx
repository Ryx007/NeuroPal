"use client";
// The small things that open around the page: the More menu, the voice's
// settings, go to page, the note of a highlight, the recap, and what this
// document is.
import Link from "next/link";
import { useEffect, useId, useRef, useState } from "react";
import { openCalm, ROUTES } from "@/components/app/common/appNav";
import { ChoiceChips } from "@/components/app/common/bits";
import { ChatIcon, LeafIcon, TrashIcon } from "@/components/app/common/icons";
import { Stepper } from "@/components/app/common/Stepper";
import { useNow } from "@/components/app/common/useNow";
import { setPrefs, usePrefs, WPM } from "@/lib/neuropal/prefs";
import { typeLabel } from "@/lib/neuropal/reader/format";
import { groupVoices, languageName, pickVoice, useVoices, voiceFor, voiceLabel } from "@/lib/neuropal/reader/voices";
import { durationText, wordsLeftInBook } from "@/lib/neuropal/reader/core";
import { savedDocument, type SavedDocument } from "@/lib/neuropal/offline";
import { useMedia } from "@/lib/store";
import { GoToIcon, InfoIcon, PagesIcon, RecapIcon } from "./icons";
import { StudyIcon } from "./study/icons";
import { placeText, useReader, useReading } from "./useReader";
import styles from "./reader.module.css";

// ---- More ---------------------------------------------------------------------------

export function MorePanel() {
  const r = useReader();
  const { shortcuts } = usePrefs();
  const book = useReading((s) => s.book);
  const original = useReading((s) => s.original !== null);
  const key = (k: string) => (shortcuts ? <kbd aria-hidden="true">{k}</kbd> : null);
  return (
    <ul className={styles.menu}>
      {book ? (
        <>
          <li>
            <button type="button" onClick={() => r.open("recap")}>
              <RecapIcon />
              Catch me up
            </button>
          </li>
          <li>
            <button type="button" onClick={() => r.open("ask")}>
              <ChatIcon />
              Ask about this document
            </button>
          </li>
          <li>
            <button type="button" onClick={() => r.open("study")}>
              <StudyIcon />
              Study
              {key("S")}
            </button>
          </li>
        </>
      ) : null}
      {r.originals ? (
        <li>
          <button type="button" onClick={() => (original ? r.readOriginal() : r.showOriginal())}>
            <PagesIcon />
            {original ? "Flowing text" : "Original pages"}
          </button>
        </li>
      ) : null}
      {book ? (
        <li>
          <button type="button" onClick={() => r.open("goto")}>
            <GoToIcon />
            Go to page…
          </button>
        </li>
      ) : null}
      <li>
        <button type="button" onClick={() => r.open("about")}>
          <InfoIcon />
          About this document
        </button>
      </li>
      <li className={styles.menuLast}>
        <button
          type="button"
          onClick={() => {
            r.close();
            openCalm();
          }}
        >
          <LeafIcon className={`np-icon ${styles.leaf}`} />
          Calming steps
          {key("C")}
        </button>
      </li>
    </ul>
  );
}

// ---- the voice --------------------------------------------------------------------------

export function SpeedPanel() {
  const { wordsPerMinute } = usePrefs();
  return <Stepper label="Words a minute" value={wordsPerMinute} {...WPM} show={(v) => String(v)} say={(v) => `${v} words a minute`} onChange={(v) => setPrefs({ wordsPerMinute: v })} />;
}

const MINUTES = [5, 10, 15, 25];

export function SleepPanel() {
  const r = useReader();
  const sleep = useReading((s) => s.voice.sleep);
  const chapters = useReading((s) => s.book?.hasChapters ?? false);
  const now = useNow(15_000);
  const value = !sleep ? "off" : sleep.kind === "chapter" ? "chapter" : String(sleep.minutes);
  const left = sleep?.kind === "time" ? Math.max(1, Math.ceil((sleep.until - now) / 60000)) : 0;
  return (
    <>
      <ChoiceChips
        label="Stop reading after"
        value={value}
        choices={[
          { value: "off", label: "Off" },
          ...MINUTES.map((m) => ({ value: String(m), label: `${m} min`, ariaLabel: `${m} minutes` })),
          ...(chapters ? [{ value: "chapter", label: "End of chapter" }] : []),
        ]}
        onChange={(v) => r.setSleep(v === "off" ? null : v === "chapter" ? "chapter" : "time", Number(v) || 0)}
      />
      {left ? <p className="np-help">{left === 1 ? "Less than a minute left." : `${left} minutes left.`} The voice finishes its sentence.</p> : null}
    </>
  );
}

export function VoicePanel() {
  const r = useReader();
  const id = useId();
  const prefs = usePrefs();
  const voices = useVoices();
  const lang = useReading((s) => s.book?.lang ?? "en");
  const { matching, others } = groupVoices(voices, lang);
  const picked = voiceFor(lang, prefs.voices, voices);
  const mouse = useMedia("(hover: hover) and (pointer: fine)");
  return (
    <>
      <div>
        <label htmlFor={`${id}-voice`} className="np-field-label">
          Voice for {languageName(lang)}
        </label>
        <select id={`${id}-voice`} className="np-input" value={picked ?? ""} onChange={(e) => pickVoice(lang, e.target.value || null)}>
          <option value="">Your device’s own</option>
          {matching.length ? (
            <optgroup label={languageName(lang)}>
              {matching.map((v) => (
                <option key={v.voiceURI} value={v.voiceURI}>
                  {voiceLabel(v)}
                </option>
              ))}
            </optgroup>
          ) : null}
          {others.length ? (
            <optgroup label="Other languages">
              {others.map((v) => (
                <option key={v.voiceURI} value={v.voiceURI}>
                  {voiceLabel(v)}
                </option>
              ))}
            </optgroup>
          ) : null}
        </select>
        {voices.length && !matching.length ? <p className="np-help">This device has no voice for {languageName(lang)}. Its system settings can add one.</p> : null}
      </div>
      <Stepper label="Pitch" value={prefs.pitch} min={0.5} max={1.5} step={0.1} show={(v) => (Math.abs(v - 1) < 0.01 ? "Normal" : v < 1 ? `Lower (${v.toFixed(1)})` : `Higher (${v.toFixed(1)})`)} onChange={(v) => setPrefs({ pitch: Math.round(v * 10) / 10 })} />
      <ChoiceChips
        label="At an equation"
        value={prefs.equations}
        choices={[
          { value: "say", label: "Say “equation”" },
          { value: "skip", label: "Say nothing" },
        ]}
        onChange={(equations) => {
          setPrefs({ equations });
          r.sayEquations(equations === "say");
        }}
      />
      <p className="np-help">{mouse ? "Click a word to hear it from there." : "Tap a word twice to hear it from there."}</p>
      <button type="button" className="np-btn np-btn--ghost" onClick={() => r.stopVoice()}>
        Stop reading aloud
      </button>
    </>
  );
}

// ---- go to page ------------------------------------------------------------------------------

export function GoToPanel() {
  const r = useReader();
  const id = useId();
  const book = useReading((s) => s.book);
  const [text, setText] = useState("");
  const [wrong, setWrong] = useState(false);
  if (!book) return null;
  const first = book.pages.real ? book.pages.anchors[0].label : "1";
  return (
    <form
      className={styles.goto}
      onSubmit={(e) => {
        e.preventDefault();
        if (!text.trim()) return;
        if (r.goToPage(text)) r.close();
        else setWrong(true);
      }}
    >
      <label htmlFor={`${id}-page`} className="np-field-label">
        Page
      </label>
      <div className={styles.gotoRow}>
        <input
          id={`${id}-page`}
          className="np-input"
          autoComplete="off"
          enterKeyHint="go"
          maxLength={12}
          value={text}
          aria-invalid={wrong || undefined}
          aria-describedby={`${id}-help`}
          data-autofocus
          onChange={(e) => {
            setText(e.target.value);
            setWrong(false);
          }}
        />
        <button type="submit" className="np-btn">
          Go
        </button>
      </div>
      <p id={`${id}-help`} className="np-help" role={wrong ? "alert" : undefined}>
        This document has pages {first}–{book.pages.last}.
      </p>
    </form>
  );
}

// ---- the note of a highlight -----------------------------------------------------------------------

export function NotePanel() {
  const r = useReader();
  const id = useId();
  const mark = useReading((s) => s.selection?.mark ?? null);
  const quote = useReading((s) => s.selection?.text ?? "");
  const [note, setNote] = useState(() => r.state.marks.find((a) => a.id === mark)?.note ?? "");
  // Kept while typing, and at once whichever way this closes, the tab included.
  const latest = useRef(note);
  useEffect(() => {
    latest.current = note;
    if (!mark) return;
    const t = window.setTimeout(() => r.saveNote(mark, note), 800);
    return () => window.clearTimeout(t);
  }, [r, mark, note]);
  useEffect(() => (mark ? r.typing(() => r.saveNote(mark, latest.current)) : undefined), [r, mark]);
  if (!mark) return null;
  return (
    <>
      <blockquote className={styles.quote}>{quote}</blockquote>
      <div>
        <label htmlFor={`${id}-note`} className="np-field-label">
          Your note
        </label>
        <textarea id={`${id}-note`} className="np-input" rows={5} maxLength={4000} value={note} data-autofocus onChange={(e) => setNote(e.target.value)} />
      </div>
      <div className={styles.actions}>
        <button type="button" className="np-btn" onClick={() => r.close()}>
          Done
        </button>
        <button type="button" className="np-btn np-btn--quiet" onClick={() => r.remove(mark)}>
          <TrashIcon />
          Remove highlight
        </button>
      </div>
    </>
  );
}

// ---- catch me up ------------------------------------------------------------------------------------

export function RecapPanel({ onGo }: { onGo: () => void }) {
  const r = useReader();
  const { busy, recap, local, note } = useReading((s) => s.recap);
  return (
    <div className={styles.recap} aria-busy={busy || undefined} data-autofocus tabIndex={-1}>
      {busy ? (
        <>
          <p>Reading what comes before this page…</p>
          <div className={styles.greyLines} aria-hidden="true">
            <i />
            <i />
            <i />
            <i />
          </div>
        </>
      ) : null}
      {recap ? (
        <>
          <p className={styles.recapWhere}>{recap.where}</p>
          <ul className={styles.points}>
            {recap.points.map((p) => (
              <li key={p}>{p}</li>
            ))}
          </ul>
          {recap.terms.length ? (
            <dl className={styles.terms}>
              {recap.terms.map((t) => (
                <div key={t.term}>
                  <dt>{t.term}</dt>
                  <dd>{t.meaning}</dd>
                </div>
              ))}
            </dl>
          ) : null}
          <p className="np-help">Only from what comes before this page.</p>
        </>
      ) : null}
      {note ? <p>{note}</p> : null}
      {local?.text ? <blockquote className={styles.quote}>{local.text}</blockquote> : null}
      {local?.marks.length ? (
        <>
          <p className="np-label">Your latest highlights</p>
          <ul className={styles.rows}>
            {local.marks.map((a) => (
              <li key={a.id}>
                <button
                  type="button"
                  className={styles.row}
                  onClick={() => {
                    r.go(a.wordStart, { flash: [a.wordStart, a.wordEnd] });
                    onGo();
                  }}
                >
                  <span className={styles.dot} data-colour={a.color} aria-hidden="true" />
                  <span className={styles.rowQuote}>{a.excerpt}</span>
                </button>
              </li>
            ))}
          </ul>
        </>
      ) : null}
    </div>
  );
}

// ---- about this document ----------------------------------------------------------------------------------

export function AboutPanel() {
  const r = useReader();
  const { wordsPerMinute } = usePrefs();
  const doc = useReading((s) => s.doc);
  const book = useReading((s) => s.book);
  const position = useReading((s) => s.position);
  const [saved, setSaved] = useState<SavedDocument | null>(null);
  useEffect(() => {
    let alive = true;
    void savedDocument(r.id).then((d) => alive && setSaved(d));
    return () => {
      alive = false;
    };
  }, [r]);
  if (!doc) return null;
  const words = book ? book.timeline.total : (doc.wordCount ?? 0);
  const added = doc.createdAt ? new Date(doc.createdAt).toLocaleDateString(undefined, { day: "numeric", month: "long", year: "numeric" }) : "";
  const facts: [string, string][] = [
    ["Title", doc.title],
    ...(book?.author ? ([["Author", book.author]] as [string, string][]) : []),
    ["Kind", typeLabel(doc.type)],
    ...(book ? ([["Language", languageName(book.lang)]] as [string, string][]) : []),
    ...(words ? ([["Length", `${book ? `${book.pages.count.toLocaleString()} pages, ` : ""}${words.toLocaleString()} words`]] as [string, string][]) : []),
    ...(book
      ? ([
          ["You are on", placeText(book, position)],
          ["Left to read", durationText(wordsLeftInBook(book.timeline, position), wordsPerMinute)],
        ] as [string, string][])
      : []),
    ...(added ? ([["Added", added]] as [string, string][]) : []),
    ["Without a connection", saved?.complete ? "Opens: it is saved on this device" : r.keeps ? "Being saved on this device" : "Not saved on this device"],
  ];
  return (
    <>
      <dl className={styles.facts}>
        {facts.map(([k, v]) => (
          <div key={k}>
            <dt>{k}</dt>
            <dd>{v}</dd>
          </div>
        ))}
      </dl>
      {r.keeps ? null : (
        <p className="np-help">
          <Link href={`${ROUTES.settings}#advanced`}>Settings</Link> say when documents are kept on this device.
        </p>
      )}
    </>
  );
}
