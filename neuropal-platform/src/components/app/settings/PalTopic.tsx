"use client";
// Pal: his name, how he talks, his voice, and whether he points to people.
// Part of the look (appearance.pal): saved here and, signed in, on your
// server (lookSync.ts).
import { useId, useState } from "react";
import { useAppearance } from "@/components/AppearanceProvider";
import { normalizeAppearance } from "@/lib/appearance";
import { appearanceStore } from "@/lib/appearanceStore";
import { normalizePal, PAL_OPTIONS, palLine, palSay, palVoice, TALK_STYLES, type PalLook } from "@/lib/neuropal/look";
import { usePrefs } from "@/lib/neuropal/prefs";
import { speechSupported } from "@/lib/neuropal/reader/tts";
import { useVoices, voiceFor } from "@/lib/neuropal/reader/voices";
import { ChoiceChips } from "../common/bits";
import { PlayIcon, StopIcon } from "../common/icons";
import { PalAvatar, palImageLabel } from "../common/PalAvatar";
import { speakSample, stopSpeaking } from "../common/speech";
import { SwitchRow } from "./SwitchRow";
import styles from "./settings.module.css";

const NAME_MAX = 14;

// Pal isn't part of the look's undo history: written straight to the stored
// appearance (stamped, like every change).
function savePal(patch: Partial<PalLook>) {
  const a = appearanceStore.get();
  appearanceStore.set(normalizeAppearance({ ...a, pal: { ...a.pal, ...patch }, updatedAt: new Date().toISOString() }));
}

export function PalTopic() {
  const id = useId();
  const { appearance } = useAppearance();
  const prefs = usePrefs();
  const voices = useVoices();
  const pal = normalizePal(appearance.pal);
  const [draft, setDraft] = useState<string | null>(null);
  const [speaking, setSpeaking] = useState(false);

  const keepName = () => {
    const name = draft?.trim();
    setDraft(null);
    if (name && name !== pal.name) savePal({ name });
  };
  const hear = () => {
    if (speaking) {
      stopSpeaking();
      setSpeaking(false);
      return;
    }
    const v = palVoice(pal);
    if (speakSample(palSay(pal, "helloOkay"), { voiceURI: voiceFor("en", prefs.voices, voices), rate: v.rate, pitch: v.pitch, onEnd: () => setSpeaking(false) })) setSpeaking(true);
  };

  return (
    <>
      <div className={styles.says}>
        <PalAvatar pal={pal} size={88} speaking={speaking} label={palImageLabel(pal)} />
        <p aria-live="polite">{palLine(pal, "the CPI notes")}</p>
      </div>
      <form
        className={styles.narrow}
        onSubmit={(e) => {
          e.preventDefault();
          keepName();
        }}
      >
        <label htmlFor={`${id}-name`} className="np-field-label">
          Name
        </label>
        <input id={`${id}-name`} className="np-input" type="text" maxLength={NAME_MAX} autoComplete="off" enterKeyHint="done" value={draft ?? pal.name} onChange={(e) => setDraft(e.target.value)} onBlur={keepName} />
      </form>
      <ChoiceChips label="How he talks" value={pal.talk} choices={TALK_STYLES.map((t) => ({ value: t, label: t }))} onChange={(talk) => savePal({ talk })} />
      <div>
        <ChoiceChips label="His voice" value={pal.voice} choices={Object.keys(PAL_OPTIONS.voice).map((v) => ({ value: v, label: v }))} onChange={(voice) => savePal({ voice })} />
        {speechSupported() ? (
          <button type="button" className={`np-btn np-btn--quiet np-btn--small ${styles.after}`} onClick={hear}>
            {speaking ? <StopIcon /> : <PlayIcon />}
            {speaking ? "Stop" : `Hear ${pal.name}`}
          </button>
        ) : null}
      </div>
      <SwitchRow label="Points you to people" help={`When you seem stuck, ${pal.name} suggests a person or a quiet place to work together before more chat.`} checked={pal.people} onChange={(people) => savePal({ people })} />
      <p className="np-help">His shape, colour and face are made in the phone app.</p>
    </>
  );
}
