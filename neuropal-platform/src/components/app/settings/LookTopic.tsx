"use client";
// Look: the skins and their looks as small live previews to tap, colours as
// named swatches. Everything finer is in Make it yours. Signed in, the look
// goes to your server by itself (lookSync.ts).
import Link from "next/link";
import { useAppearance } from "@/components/AppearanceProvider";
import {
  cap,
  CLASSIC_ACCENT_NAMES,
  CLASSIC_THEME_NAMES,
  matchPreset,
  paletteVars,
  resolveClassicPalette,
  resolvePalette,
  SIGNAL_ACCENTS,
  SIGNAL_OPTIONS,
  SIGNAL_PRESETS,
  skinAttributes,
  type Appearance,
  type Motion,
} from "@/lib/appearance";
import { ChoiceChips } from "../common/bits";
import styles from "./settings.module.css";

/** The look itself, very small. */
function Preview({ look, name, picked, onPick }: { look: Appearance; name: string; picked: boolean; onPick: () => void }) {
  const palette = resolvePalette(look);
  return (
    <button type="button" className={styles.look} aria-pressed={picked} onClick={onPick}>
      <span {...skinAttributes(look, palette, true)} className={styles.preview} style={paletteVars(palette)} aria-hidden="true">
        <span>
          <b>Aa</b>
          <i />
          <i />
          <span />
        </span>
      </span>
      {name}
    </button>
  );
}

function Swatches({ label, value, colours, onPick }: { label: string; value: string | null; colours: { id: string; name: string; hex: string }[]; onPick: (id: string) => void }) {
  return (
    <div role="group" aria-label={label}>
      <p className="np-label">{label}</p>
      <div className={styles.swatches}>
        {colours.map((c) => (
          <button key={c.id} type="button" className={styles.swatch} aria-pressed={value === c.id} onClick={() => onPick(c.id)}>
            <span style={{ background: c.hex }} aria-hidden="true" />
            {c.name}
          </button>
        ))}
      </div>
    </div>
  );
}

export function LookTopic() {
  const { appearance: a, reducedMotion, canUndo, edit, undo } = useAppearance();
  const signal = a.skin === "signal";
  const preset = matchPreset(a.signal);
  const contrast = a.classic.theme === "contrast";
  return (
    <>
      <div role="group" aria-label="Skin" className={styles.looks}>
        <Preview look={{ ...a, skin: "signal" }} name="Signal" picked={signal} onPick={() => edit((x) => ({ ...x, skin: "signal" }))} />
        <Preview look={{ ...a, skin: "classic" }} name="Classic" picked={!signal} onPick={() => edit((x) => ({ ...x, skin: "classic" }))} />
      </div>
      {signal ? (
        <>
          <div role="group" aria-label="Ready-made looks">
            <p className="np-label">Ready-made</p>
            <div className={styles.looks}>
              {Object.entries(SIGNAL_PRESETS).map(([name, s]) => (
                <Preview key={name} look={{ ...a, skin: "signal", signal: { ...s } }} name={name} picked={preset === name} onPick={() => edit((x) => ({ ...x, signal: { ...s } }))} />
              ))}
            </div>
          </div>
          <Swatches
            label="Colour"
            value={a.signal.acc.toUpperCase()}
            colours={SIGNAL_ACCENTS.map((x) => ({ id: x.hex.toUpperCase(), name: x.name, hex: x.hex }))}
            onPick={(acc) => edit((x) => ({ ...x, signal: { ...x.signal, acc } }), { coalesce: "acc" })}
          />
          <div>
            <ChoiceChips label="Motion" value={a.signal.motion} choices={SIGNAL_OPTIONS.motion.map((m: Motion) => ({ value: m, label: m }))} onChange={(motion) => edit((x) => ({ ...x, signal: { ...x.signal, motion } }))} />
            {reducedMotion ? <p className="np-help">Your device asks for less motion, so nothing moves whatever you pick.</p> : null}
          </div>
        </>
      ) : (
        <>
          <div role="group" aria-label="Theme">
            <p className="np-label">Theme</p>
            <div className={styles.looks}>
              {CLASSIC_THEME_NAMES.map((theme) => (
                <Preview key={theme} look={{ ...a, skin: "classic", classic: { ...a.classic, theme } }} name={cap(theme)} picked={a.classic.theme === theme} onPick={() => edit((x) => ({ ...x, classic: { ...x.classic, theme } }))} />
              ))}
            </div>
          </div>
          {contrast ? null : (
            <Swatches
              label="Colour"
              value={a.classic.accent}
              colours={CLASSIC_ACCENT_NAMES.map((id) => ({ id, name: cap(id), hex: resolveClassicPalette({ ...a.classic, accent: id }).accentFill }))}
              onPick={(accent) => edit((x) => ({ ...x, classic: { ...x.classic, accent: accent as typeof x.classic.accent } }))}
            />
          )}
        </>
      )}
      <div className={styles.row}>
        <Link href="/appearance/" className="np-btn np-btn--ghost">
          Make it yours
        </Link>
        <button type="button" className="np-btn np-btn--quiet" aria-disabled={!canUndo || undefined} onClick={() => canUndo && undo()}>
          Undo
        </button>
      </div>
    </>
  );
}
