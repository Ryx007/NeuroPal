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
  resolveClassicPalette,
  SIGNAL_ACCENTS,
  SIGNAL_OPTIONS,
  SIGNAL_PRESETS,
  type Motion,
} from "@/lib/appearance";
import { LookPreview, looksClass, Swatches } from "@/components/look/LookPreview";
import { ChoiceChips } from "../common/bits";
import styles from "./settings.module.css";

export function LookTopic() {
  const { appearance: a, reducedMotion, canUndo, edit, undo } = useAppearance();
  const signal = a.skin === "signal";
  const preset = matchPreset(a.signal);
  const contrast = a.classic.theme === "contrast";
  return (
    <>
      <div role="group" aria-label="Skin" className={looksClass}>
        <LookPreview look={{ ...a, skin: "signal" }} name="Signal" picked={signal} onPick={() => edit((x) => ({ ...x, skin: "signal" }))} />
        <LookPreview look={{ ...a, skin: "classic" }} name="Classic" picked={!signal} onPick={() => edit((x) => ({ ...x, skin: "classic" }))} />
      </div>
      {signal ? (
        <>
          <div role="group" aria-label="Ready-made looks">
            <p className="np-label">Ready-made</p>
            <div className={looksClass}>
              {Object.entries(SIGNAL_PRESETS).map(([name, s]) => (
                <LookPreview key={name} look={{ ...a, skin: "signal", signal: { ...s } }} name={name === "Signal" ? "Original" : name} picked={preset === name} onPick={() => edit((x) => ({ ...x, signal: { ...s } }))} />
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
            <div className={looksClass}>
              {CLASSIC_THEME_NAMES.map((theme) => (
                <LookPreview key={theme} look={{ ...a, skin: "classic", classic: { ...a.classic, theme } }} name={cap(theme)} picked={a.classic.theme === theme} onPick={() => edit((x) => ({ ...x, classic: { ...x.classic, theme } }))} />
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
