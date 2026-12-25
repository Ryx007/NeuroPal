"use client";

import Link from "next/link";
import { useState } from "react";
import { useAppearance } from "@/components/AppearanceProvider";
import { FieldCanvas, type FieldMode } from "@/components/FieldCanvas";
import { ArrowRight, Pause, Play } from "@/components/icons";
import { Texture } from "@/components/Texture";
import { fieldSettings } from "@/lib/appearance";
import styles from "./Hero.module.css";

export function Hero() {
  const { appearance, palette, reducedMotion } = useAppearance();
  const settings = fieldSettings(appearance, palette, reducedMotion);
  const [modeChoice, setModeChoice] = useState<FieldMode | null>(null);
  const [paused, setPaused] = useState(false);

  const mode: FieldMode = modeChoice ?? settings?.mode ?? "Chladni";
  const stillReason = !settings
    ? null
    : reducedMotion
      ? "Your device asks for less motion, so it holds still."
      : settings.motion === "Still"
        ? "Your look says Still, so it holds still."
        : null;
  const speed = settings && !paused && !stillReason ? settings.speed : 0;
  const field = appearance.skin === "signal" ? appearance.signal.field : "None";

  return (
    <section className={styles.hero} aria-labelledby="hero-title" data-field={field} data-has-field={settings ? "true" : "false"}>
      {settings ? (
        <FieldCanvas
          className={styles.canvas}
          mode={mode}
          speed={speed}
          accent={settings.accent}
          base={settings.base}
          amp={settings.amp}
        />
      ) : null}
      {settings ? (
        <div className={styles.canvas}>
          <Texture />
        </div>
      ) : null}
      <div className={styles.scrim} aria-hidden="true" />

      <div className={`np-container ${styles.inner}`}>
        <div className={styles.copy}>
          <h1 id="hero-title" className={`np-display np-kinetic ${styles.title}`}>
            <span>Read it.</span> <span>Hear it.</span> <span className={styles.titleAccent}>Ask it.</span>
          </h1>
          <p className={`np-lead ${styles.lead}`}>
            NeuroPal reads your papers and books aloud, marks each word as it is spoken, and answers your questions from
            the document itself. Made for minds that are already full.
          </p>
          <div className={styles.ctas}>
            <Link href="/learn/interference/" className="np-btn">
              Try a lesson
              <ArrowRight />
            </Link>
            <Link href="/app/" className="np-btn np-btn--ghost">
              Open NeuroPal
            </Link>
          </div>
        </div>

        {settings ? (
          <div className={styles.instrument} role="group" aria-label="The picture behind">
            <div className={styles.instrumentRow}>
              <button
                type="button"
                className="np-chip"
                aria-pressed={mode === "Chladni"}
                onClick={() => setModeChoice("Chladni")}
              >
                Chladni plate
              </button>
              <button
                type="button"
                className="np-chip"
                aria-pressed={mode === "Interference"}
                onClick={() => setModeChoice("Interference")}
              >
                Two sources
              </button>
              {stillReason ? null : (
                <button type="button" className="np-btn np-btn--ghost np-btn--small" onClick={() => setPaused((p) => !p)}>
                  {paused ? <Play /> : <Pause />}
                  {paused ? "Play motion" : "Pause motion"}
                </button>
              )}
            </div>
            <p className={styles.caption}>
              {mode === "Chladni"
                ? "Sand on a vibrating plate gathers where the plate stands still."
                : "Two ripples that start in step: bright where crests meet crests."}
              {stillReason ? ` ${stillReason}` : ""}
            </p>
          </div>
        ) : null}
      </div>
    </section>
  );
}
