"use client";
// Reading aloud, and what is kept on this device. How the page looks is set
// where it can be seen: in the reader, under Aa.
import { useId, useState } from "react";
import { sessionKept } from "@/lib/api";
import { setPrefs, usePrefs, WPM } from "@/lib/neuropal/prefs";
import { rateForWpm, speechSupported } from "@/lib/neuropal/reader/tts";
import { groupVoices, languageName, pickVoice, useVoices, voiceFor, voiceLabel } from "@/lib/neuropal/reader/voices";
import { Switch } from "../common/bits";
import { PlayIcon, StopIcon } from "../common/icons";
import { speakSample, stopSpeaking } from "../common/speech";
import { Stepper } from "../common/Stepper";
import styles from "./settings.module.css";

const SAMPLES: Record<string, string> = {
  en: "One photon of each pair passes the object. Its twin travels to a second detector.",
  it: "Un fotone di ogni coppia attraversa l’oggetto. Il suo gemello raggiunge un secondo rivelatore.",
  de: "Ein Photon jedes Paares trifft das Objekt. Sein Zwilling fliegt zu einem zweiten Detektor.",
  fr: "Un photon de chaque paire traverse l’objet. Son jumeau atteint un second détecteur.",
  es: "Un fotón de cada par atraviesa el objeto. Su gemelo llega a un segundo detector.",
};

export function ReadingSection() {
  const id = useId();
  const prefs = usePrefs();
  const voices = useVoices();
  const [lang, setLang] = useState("en");
  const [playing, setPlaying] = useState(false);
  const languages = [...new Set(["en", ...voices.map((v) => v.lang.toLowerCase().split(/[-_]/)[0])])].filter(Boolean).sort((a, b) => languageName(a).localeCompare(languageName(b)));
  const { matching } = groupVoices(voices, lang);
  const picked = voiceFor(lang, prefs.voices, voices);

  const hear = () => {
    if (playing) {
      stopSpeaking();
      setPlaying(false);
      return;
    }
    const voice = voices.find((v) => v.voiceURI === picked);
    const rate = rateForWpm(prefs.wordsPerMinute, picked ?? `default ${lang}`, voice ? !voice.localService : false);
    if (speakSample(SAMPLES[lang] ?? SAMPLES.en, { voiceURI: picked, lang, rate, pitch: prefs.pitch, onEnd: () => setPlaying(false) })) setPlaying(true);
  };

  const kept = sessionKept();
  return (
    <div className={styles.sectionBody}>
      <div className={styles.twoCol}>
        <div>
          <label htmlFor={`${id}-lang`} className="np-field-label">
            For texts in
          </label>
          <select id={`${id}-lang`} className="np-input" value={lang} onChange={(e) => setLang(e.target.value)}>
            {languages.map((l) => (
              <option key={l} value={l}>
                {languageName(l)}
              </option>
            ))}
          </select>
        </div>
        <div>
          <label htmlFor={`${id}-voice`} className="np-field-label">
            Voice
          </label>
          <select id={`${id}-voice`} className="np-input" value={picked ?? ""} onChange={(e) => pickVoice(lang, e.target.value || null)}>
            <option value="">Your device’s own</option>
            {picked && !voices.some((v) => v.voiceURI === picked) ? <option value={picked}>The one you chose (not on this device)</option> : null}
            {matching.map((v) => (
              <option key={v.voiceURI} value={v.voiceURI}>
                {voiceLabel(v)}
              </option>
            ))}
          </select>
        </div>
      </div>
      <Stepper label="Words a minute" value={prefs.wordsPerMinute} {...WPM} show={(v) => String(v)} say={(v) => `${v} words a minute`} onChange={(v) => setPrefs({ wordsPerMinute: v })} />
      <Stepper label="Pitch" value={prefs.pitch} min={0.5} max={1.5} step={0.1} show={(v) => (Math.abs(v - 1) < 0.01 ? "Normal" : v < 1 ? `Lower (${v.toFixed(1)})` : `Higher (${v.toFixed(1)})`)} onChange={(v) => setPrefs({ pitch: Math.round(v * 10) / 10 })} />
      <div className={styles.row}>
        <button type="button" className="np-btn np-btn--ghost" onClick={hear} aria-disabled={!speechSupported() || undefined}>
          {playing ? <StopIcon /> : <PlayIcon />}
          {playing ? "Stop" : "Hear it"}
        </button>
        {speechSupported() ? null : <p className="np-help">This browser can’t read aloud.</p>}
      </div>
      <div className={styles.switchRow}>
        <div>
          <p id={`${id}-keep`} className={styles.switchLabel}>
            Keep documents on this device
          </p>
          <p id={`${id}-keep-help`} className="np-help">
            {kept
              ? "The last 20 you opened, up to 200 MB. They open without a connection. Turn this off on a computer you share."
              : "Works when “Keep me signed in” was ticked at sign-in. Until then nothing is saved here."}
          </p>
        </div>
        <Switch checked={kept && prefs.keepDocuments} labelledBy={`${id}-keep`} describedBy={`${id}-keep-help`} disabled={!kept} onChange={(v) => setPrefs({ keepDocuments: v })} />
      </div>
      <p className="np-help">Text size, font, colours and layout are in the reader, under Aa.</p>
    </div>
  );
}
