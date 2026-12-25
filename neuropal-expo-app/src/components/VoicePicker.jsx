import * as Speech from "expo-speech";
import { useEffect, useMemo, useState } from "react";
import { Platform, View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { listVoices } from "../services/tts";
import { pickVoice } from "../store/slices/uiSlice";
import { Button, Choices, IconButton, Row, Rows, T } from "./primitives";

// The phone's own voices, one for each language you read in; the better ones come
// first (services/tts.js sorts them). Choosing one says a line in it.

const SAMPLES = {
  en: "This is how your documents will sound.",
  it: "I tuoi documenti suoneranno così.",
  de: "So werden deine Dokumente klingen.",
  fr: "Voici comment vos documents vont sonner.",
  es: "Así sonarán tus documentos.",
  pt: "É assim que os seus documentos vão soar.",
};
const NAMES = { en: "English", it: "Italiano", de: "Deutsch", fr: "Français", es: "Español", pt: "Português", nl: "Nederlands", pl: "Polski", ru: "Русский", hi: "हिन्दी", bn: "বাংলা", ja: "日本語", ko: "한국어", zh: "中文", ar: "العربية", tr: "Türkçe" };
const FEW = 6;

const langOf = (voice) => String(voice.language || "").slice(0, 2).toLowerCase();

/** `lang` ("it"): the language it opens with; else the likeliest one. */
export function VoicePicker({ lang: first = null }) {
  const dispatch = useDispatch();
  const { voices: chosen, voiceId } = useSelector((s) => s.ui);
  const [voices, setVoices] = useState(null);
  const [lang, setLang] = useState(first);
  const [allLangs, setAllLangs] = useState(false);
  const [all, setAll] = useState(false);

  useEffect(() => {
    let here = true;
    listVoices().then((v) => {
      if (!here) return;
      const old = v.find((x) => x.identifier === voiceId);
      if (old) dispatch(pickVoice({ lang: langOf(old), id: old.identifier }));
      setVoices(v);
    });
    return () => {
      here = false;
      Speech.stop();
    };
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // Languages with a chosen voice first, then the phone's own, then English.
  const langs = useMemo(() => {
    const own = Intl.DateTimeFormat().resolvedOptions().locale.slice(0, 2).toLowerCase();
    const weight = (l) => (chosen[l] ? 3 : 0) + (l === own ? 2 : 0) + (l === "en" ? 1 : 0);
    return [...new Set((voices || []).map(langOf))].filter(Boolean).sort((a, b) => weight(b) - weight(a) || (NAMES[b] ? 1 : 0) - (NAMES[a] ? 1 : 0) || a.localeCompare(b));
    // Only when the voices arrive: a choice doesn't move the languages about.
  }, [voices]); // eslint-disable-line react-hooks/exhaustive-deps

  if (!voices) return null;
  if (!voices.length) {
    return (
      <View>
        <T as="label">Voice</T>
        <T as="body" tone="dim" style={{ marginTop: 8 }}>
          This device lists no voices. It reads with its own default.
        </T>
      </View>
    );
  }

  const now = langs.includes(lang) ? lang : langs[0];
  const mine = voices.filter((v) => langOf(v) === now);
  const pick = chosen[now] || null;
  const few = all ? mine : mine.slice(0, FEW);
  // The chosen one shows even when it is far down the list.
  const far = mine.find((v) => v.identifier === pick && !few.includes(v));
  const say = (voice) => {
    Speech.stop();
    Speech.speak(SAMPLES[now] || SAMPLES.en, { voice, language: now, rate: 1 });
  };
  return (
    <View>
      {langs.length > 1 ? (
        <Choices label="Voice for" value={now} options={langs.filter((l, i) => allLangs || i < 4 || l === now).map((l) => ({ value: l, label: NAMES[l] || l.toUpperCase() }))} onChange={setLang} />
      ) : (
        <T as="label">Voice</T>
      )}
      {langs.length > 4 && !allLangs ? <Button kind="plain" label="More languages" onPress={() => setAllLangs(true)} /> : null}
      <Rows style={{ marginTop: 8 }}>
        <Row title="The device’s own" selected={!pick} chevron={false} onPress={() => dispatch(pickVoice({ lang: now, id: null }))} right={<IconButton icon="volume-up" size={20} label="Hear the device’s own voice" onPress={() => say(undefined)} />} />
        {(far ? [far, ...few] : few).map((v) => (
          <Row
            key={v.identifier}
            title={v.name || v.identifier}
            note={v.language}
            selected={v.identifier === pick}
            chevron={false}
            onPress={() => {
              dispatch(pickVoice({ lang: now, id: v.identifier }));
              say(v.identifier);
            }}
            right={<IconButton icon="volume-up" size={20} label={`Hear ${v.name || v.identifier}`} onPress={() => say(v.identifier)} />}
          />
        ))}
      </Rows>
      {mine.length > FEW ? <Button kind="plain" label={all ? "Show fewer" : `All ${mine.length} voices`} onPress={() => setAll((v) => !v)} /> : null}
      {Platform.OS === "android" ? <T as="note">Better voices can be installed in Android’s settings, under Text-to-speech.</T> : null}
    </View>
  );
}
