"use client";
// Display options. Every change shows on the page at once.
import { useEffect, useId, useState } from "react";
import { ChoiceChips, Switch } from "@/components/app/common/bits";
import { Stepper } from "@/components/app/common/Stepper";
import { Tabs } from "@/components/app/common/Tabs";
import { UndoIcon } from "@/components/app/common/icons";
import { useAppearance } from "@/components/AppearanceProvider";
import { PAGE_COLOURS, READER_DEFAULTS, READER_OPTIONS, type ReaderSettings } from "@/lib/neuropal/reader/core";
import { fontCss, READER_FONTS, setReaderSettings, useReaderSettings } from "@/lib/neuropal/reader/settings";
import { useReader, useReading } from "./useReader";
import styles from "./reader.module.css";

type Part = "text" | "light" | "focus";
let lastPart: Part = "text";

export function DisplayPanel() {
  const [part, setPart] = useState<Part>(lastPart);
  const [before, setBefore] = useState<ReaderSettings | null>(null);
  const s = useReaderSettings();
  return (
    <Tabs
      label="Display options"
      tabs={[
        { id: "text", label: "Text" },
        { id: "light", label: "Light" },
        { id: "focus", label: "Focus" },
      ]}
      value={part}
      onChange={(p) => setPart((lastPart = p))}
      className={styles.options}
    >
      {part === "text" ? <TextOptions s={s} /> : part === "light" ? <LightOptions s={s} /> : <FocusOptions s={s} />}
      <button
        type="button"
        className={`np-btn np-btn--quiet np-btn--small ${styles.reset}`}
        onClick={() => {
          if (before) {
            setReaderSettings(before);
            setBefore(null);
          } else {
            setBefore(s);
            setReaderSettings(READER_DEFAULTS);
          }
        }}
      >
        {before ? <UndoIcon /> : null}
        {before ? "Undo the reset" : "Reset"}
      </button>
    </Tabs>
  );
}

function TextOptions({ s }: { s: ReaderSettings }) {
  const id = useId();
  const epub = useReading((x) => x.book?.kind === "epub");
  const { appearance } = useAppearance();
  const { size, lineHeight, letterSpacing } = READER_OPTIONS;
  // Each font is shown in its own face: the page's fonts, lent to this list.
  useEffect(() => {
    for (const { file } of READER_FONTS) {
      if (!file || document.getElementById(`np-font-${file}`)) continue;
      fontCss(file).then(
        (css) => {
          if (document.getElementById(`np-font-${file}`)) return;
          const el = document.createElement("style");
          el.id = `np-font-${file}`;
          el.textContent = css;
          document.head.appendChild(el);
        },
        () => undefined,
      );
    }
  }, []);
  const skinFont = appearance.skin === "classic" ? "inter" : "atkinson";
  return (
    <>
      <Stepper label="Text size" value={s.size} {...size} show={(v) => String(v)} onChange={(v) => setReaderSettings({ size: v })} />
      <div className={styles.group}>
        <span id={`${id}-font`} className="np-label">
          Font
        </span>
        <div role="group" aria-labelledby={`${id}-font`} className={styles.fonts}>
          {READER_FONTS.filter((f) => (f.id === "book" ? epub : f.id !== skinFont)).map((f) => {
            const face = f.id === "skin" ? READER_FONTS.find((x) => x.id === skinFont)?.family : f.family;
            const label = f.id === "skin" ? (READER_FONTS.find((x) => x.id === skinFont)?.label ?? f.label) : f.label;
            return (
              <button key={f.id} type="button" className="np-chip" aria-pressed={s.font === f.id || (f.id === "skin" && s.font === skinFont) || (f.id === "skin" && s.font === "book" && !epub)} style={{ fontFamily: face ?? undefined }} onClick={() => setReaderSettings({ font: f.id })}>
                {label}
              </button>
            );
          })}
        </div>
      </div>
      <Stepper label="Line spacing" value={s.lineHeight} {...lineHeight} show={(v) => v.toFixed(1)} onChange={(v) => setReaderSettings({ lineHeight: v })} />
      <Stepper label="Letter spacing" value={s.letterSpacing} {...letterSpacing} show={(v) => (v === 0 ? "Normal" : `+${Math.round(v * 100)} %`)} onChange={(v) => setReaderSettings({ letterSpacing: v })} />
      <ChoiceChips
        label="Align"
        value={s.align}
        choices={[
          { value: "left", label: "Left" },
          { value: "justify", label: "Justified" },
        ]}
        onChange={(align) => setReaderSettings({ align })}
      />
      <ChoiceChips
        label="Margins"
        value={s.margins}
        choices={[
          { value: "narrow", label: "Narrow" },
          { value: "normal", label: "Normal" },
          { value: "wide", label: "Wide" },
        ]}
        onChange={(margins) => setReaderSettings({ margins })}
      />
      <ChoiceChips
        label="Layout"
        value={s.layout}
        choices={[
          { value: "auto", label: "Auto" },
          { value: "one", label: "One page" },
          { value: "two", label: "Two pages" },
          { value: "scroll", label: "Scroll" },
        ]}
        onChange={(layout) => setReaderSettings({ layout })}
      />
    </>
  );
}

function LightOptions({ s }: { s: ReaderSettings }) {
  const id = useId();
  const { palette } = useAppearance();
  return (
    <>
      <div className={styles.group}>
        <span id={`${id}-page`} className="np-label">
          Page colour
        </span>
        <div role="group" aria-labelledby={`${id}-page`} className={styles.swatches}>
          {PAGE_COLOURS.map((c) => (
            <button key={c.name} type="button" className={styles.swatch} aria-pressed={s.page === c.name} onClick={() => setReaderSettings({ page: c.name })}>
              <span aria-hidden="true" style={{ background: c.background ?? palette.surface, color: c.text ?? palette.onSurface }}>
                Aa
              </span>
              {c.label}
            </button>
          ))}
        </div>
      </div>
      <ChoiceChips
        label="Night warmth"
        value={s.warmth}
        choices={[
          { value: "off", label: "Off" },
          { value: "evening", label: "In the evening" },
          { value: "always", label: "Always" },
        ]}
        onChange={(warmth) => setReaderSettings({ warmth })}
      />
      <p className="np-help">Takes the blue out of the page. In the evening it comes slowly, from half past six to ten.</p>
    </>
  );
}

function FocusOptions({ s }: { s: ReaderSettings }) {
  const id = useId();
  const r = useReader();
  const chapters = useReading((x) => x.book?.hasChapters ?? true);
  return (
    <>
      <ChoiceChips
        label="Highlight while listening"
        value={s.highlight}
        choices={[
          { value: "word", label: "Word" },
          { value: "sentence", label: "Sentence" },
          { value: "both", label: "Both" },
          { value: "none", label: "None" },
        ]}
        onChange={(highlight) => {
          setReaderSettings({ highlight });
          r.repaintVoice();
        }}
      />
      <div className={styles.switchRow}>
        <span id={`${id}-ruler`}>Reading ruler</span>
        <Switch checked={s.ruler} labelledBy={`${id}-ruler`} describedBy={`${id}-ruler-help`} onChange={(ruler) => setReaderSettings({ ruler })} />
      </div>
      <p id={`${id}-ruler-help`} className="np-help">
        Keeps one line clear and dims the rest. The arrow keys up and down move it, or a finger.
      </p>
      <div className={styles.switchRow}>
        <span id={`${id}-follow`}>Turn the pages with the voice</span>
        <Switch checked={s.follow} labelledBy={`${id}-follow`} onChange={(follow) => setReaderSettings({ follow })} />
      </div>
      <ChoiceChips
        label="Page animation"
        value={s.turn}
        choices={[
          { value: "slide", label: "Slide" },
          { value: "fade", label: "Fade" },
          { value: "none", label: "None" },
        ]}
        onChange={(turn) => setReaderSettings({ turn })}
      />
      <ChoiceChips
        label="The line under the page"
        value={s.status}
        choices={[
          { value: "page", label: "Page" },
          ...(chapters ? [{ value: "chapter" as const, label: "Left in chapter" }] : []),
          { value: "book", label: "Left in book" },
          { value: "percent", label: "Percent" },
          { value: "none", label: "Nothing" },
        ]}
        onChange={(status) => setReaderSettings({ status })}
      />
    </>
  );
}
