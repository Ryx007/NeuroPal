"use client";
// Home: the sections the person chose, in their order (the look's Home
// layout with today's weekday or weekend rules). One column; from a tablet
// lying down two, the large sections left and the others right. When someone
// is overwhelmed, everything but the calming steps and the next anchor waits
// behind one button.
import { useState } from "react";
import { useAppearance } from "@/components/AppearanceProvider";
import { FieldCanvas } from "@/components/FieldCanvas";
import { Texture } from "@/components/Texture";
import { fieldSettings } from "@/lib/appearance";
import { currentState, nextAnchor, useDay } from "@/lib/neuropal/day";
import { homeTiles, normalizePal, type HomeTile } from "@/lib/neuropal/look";
import { partOfDay } from "@/lib/neuropal/palLogic";
import { displayName, useAppSession } from "@/lib/neuropal/session";
import { useMedia } from "@/lib/store";
import { CheckIn } from "../common/CheckIn";
import { useNow } from "../common/useNow";
import { SuggestionCard } from "../pal/SuggestionCard";
import { AnchorsDialog, type AnchorsTarget } from "./AnchorsDialog";
import { AnchorSection } from "./AnchorSection";
import { FocusSection, PalSection } from "./LinkSections";
import { MinimumDay } from "./MinimumDay";
import { ReadingSection } from "./ReadingSection";
import styles from "./home.module.css";

const DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
const HELLO = { morning: "Good morning", afternoon: "Good afternoon", evening: "Good evening", night: "Hello" };

/** The look's moving picture, with nothing on it. A press holds it still; overwhelmed or without motion it rests by itself. */
function Field({ rest }: { rest: boolean }) {
  const { appearance, palette, reducedMotion } = useAppearance();
  const [held, setHeld] = useState(false);
  const f = fieldSettings(appearance, palette, reducedMotion);
  if (!f) return null;
  const picture = (
    <>
      <FieldCanvas layout="card" className={styles.fieldCanvas} mode={f.mode} speed={held || rest ? 0 : f.speed} accent={f.accent} base={f.base} amp={f.amp} />
      <Texture />
    </>
  );
  if (rest || f.speed === 0) return <div className={styles.field}>{picture}</div>;
  return (
    <button type="button" className={styles.field} aria-pressed={held} aria-label="Hold the picture still" title={held ? "Let it move" : "Hold it still"} onClick={() => setHeld(!held)}>
      {picture}
    </button>
  );
}

export function HomeView() {
  const { appearance } = useAppearance();
  const { user } = useAppSession();
  const day = useDay();
  const now = new Date(useNow(30_000));
  const pal = normalizePal(appearance.pal);
  const roomy = useMedia("(min-width: 50em)");
  const [anchors, setAnchors] = useState<{ target: AnchorsTarget } | null>(null);
  const [all, setAll] = useState(false);
  // Typed into the minimum day and not added yet: it outlives a turned screen.
  const [draft, setDraft] = useState<string | null>(null);

  const over = currentState(day, now) === "red";
  const tiles = homeTiles(appearance.home, appearance.skin, now);
  const next = nextAnchor(day.anchors, now);
  const name = displayName(user);

  const section = (t: HomeTile) => {
    switch (t.id) {
      case "state":
        return <CheckIn key={t.id} day={day} now={now} />;
      case "anchor":
        if (next) return <AnchorSection key={t.id} size={t.size} anchor={next} now={now} quiet={over} onAll={() => setAnchors({ target: null })} />;
        if (over) return null;
        return (
          <div key={t.id} className={styles.noAnchor}>
            <SuggestionCard pal={pal} day={day} face={!tiles.some((x) => x.id === "pal")} />
            <button type="button" className="np-btn np-btn--quiet np-btn--small" onClick={() => setAnchors({ target: day.anchors.length ? null : { add: true } })}>
              {day.anchors.length ? "Anchors: all done for today" : "Add an anchor"}
            </button>
          </div>
        );
      case "mvd":
        return <MinimumDay key={t.id} size={t.size} tasks={day.tasks} draft={draft} onDraft={setDraft} />;
      case "reading":
        return <ReadingSection key={t.id} size={t.size} />;
      case "focus":
        return <FocusSection key={t.id} pal={pal} />;
      case "pal":
        return <PalSection key={t.id} size={t.size} pal={pal} day={day} />;
    }
  };

  // Overwhelmed: the check-in with the calming steps, and what has its time.
  const waits = (t: HomeTile) => over && !all && t.id !== "state" && !(t.id === "anchor" && next);
  const shown = tiles.filter((t) => !waits(t));
  const large = shown.filter((t) => t.size === "L");
  const others = shown.filter((t) => t.size !== "L");
  const two = roomy && large.length > 0 && others.length > 0;

  return (
    <div className={styles.home} data-two={two || undefined}>
      <header className={styles.greeting}>
        <div>
          <h1 className="np-title">
            {HELLO[partOfDay(now)]}
            {name ? `, ${name}` : ""}
          </h1>
          <p className="np-muted">
            {DAYS[now.getDay()]} {now.getDate()} {MONTHS[now.getMonth()]}
          </p>
        </div>
        {roomy ? <Field rest={over} /> : null}
      </header>
      {two ? (
        <div className={styles.columns}>
          <div className={styles.column}>{large.map(section)}</div>
          <div className={styles.column}>{others.map(section)}</div>
        </div>
      ) : (
        <div className={styles.column}>{shown.map(section)}</div>
      )}
      {over && tiles.some((t) => t.id !== "state" && t.id !== "anchor") ? (
        <button type="button" className={`np-btn np-btn--quiet ${styles.rest}`} aria-expanded={all} onClick={() => setAll(!all)}>
          {all ? "Put the rest away" : "Show the rest of today"}
        </button>
      ) : null}
      <AnchorsDialog open={anchors !== null} onClose={() => setAnchors(null)} target={anchors?.target ?? null} anchors={day.anchors} now={now} />
    </div>
  );
}
