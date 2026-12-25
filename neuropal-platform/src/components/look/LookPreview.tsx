"use client";
// A look, very small and live, to tap; and colours as named swatches. Used in
// Settings and in Make it yours.
import { paletteVars, resolvePalette, skinAttributes, type Appearance } from "@/lib/appearance";
import styles from "./look.module.css";

export function LookPreview({ look, name, picked, onPick }: { look: Appearance; name: string; picked: boolean; onPick: () => void }) {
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
      <span className={styles.name}>{name}</span>
    </button>
  );
}

/** A row of previews that wraps. */
export const looksClass = styles.looks;

export function Swatches({ label, value, colours, onPick }: { label: string; value: string | null; colours: { id: string; name: string; hex: string }[]; onPick: (id: string) => void }) {
  return (
    <div role="group" aria-label={label}>
      <p className="np-label">{label}</p>
      <div className={styles.swatches}>
        {colours.map((c) => (
          <button key={c.id} type="button" className={styles.swatch} aria-pressed={value === c.id} onClick={() => onPick(c.id)}>
            <span className={styles.colour} style={{ background: c.hex }} aria-hidden="true" />
            <span className={styles.name}>{c.name}</span>
          </button>
        ))}
      </div>
    </div>
  );
}
