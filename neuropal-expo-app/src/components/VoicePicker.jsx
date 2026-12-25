import * as Speech from "expo-speech";
import { useEffect, useState } from "react";
import { Platform, View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { listVoices } from "../services/tts";
import { setVoiceId } from "../store/slices/uiSlice";
import { Button, IconButton, Row, Rows, T } from "./primitives";

// The phone's own voices, the better ones first (services/tts.js sorts them).
// Choosing one says a line in it.

const SAMPLE = "This is how your documents will sound.";
const FEW = 6;

export function VoicePicker() {
  const dispatch = useDispatch();
  const chosen = useSelector((s) => s.ui.voiceId);
  const [voices, setVoices] = useState(null);
  const [all, setAll] = useState(false);

  useEffect(() => {
    let here = true;
    listVoices().then((v) => here && setVoices(v || []));
    return () => {
      here = false;
      Speech.stop();
    };
  }, []);

  const say = (voice) => {
    Speech.stop();
    Speech.speak(SAMPLE, { voice, rate: 1 });
  };
  const list = all ? voices || [] : (voices || []).slice(0, FEW);
  // The chosen one shows even when it is far down the list.
  const far = (voices || []).find((v) => v.identifier === chosen && !list.includes(v));
  const rows = far ? [far, ...list] : list;

  return (
    <View>
      <T as="label">Voice</T>
      {voices === null ? null : voices.length === 0 ? (
        <T as="body" tone="dim" style={{ marginTop: 8 }}>
          This device lists no voices. It reads with its own default.
        </T>
      ) : (
        <>
          <Rows style={{ marginTop: 4 }}>
            <Row title="The device’s default" selected={!chosen} onPress={() => dispatch(setVoiceId(null))} right={<IconButton icon="volume-up" size={20} label="Hear the default voice" onPress={() => say(undefined)} />} />
            {rows.map((v) => (
              <Row
                key={v.identifier}
                title={v.name || v.identifier}
                note={v.language}
                selected={v.identifier === chosen}
                onPress={() => {
                  dispatch(setVoiceId(v.identifier));
                  say(v.identifier);
                }}
                right={<IconButton icon="volume-up" size={20} label={`Hear ${v.name || v.identifier}`} onPress={() => say(v.identifier)} />}
              />
            ))}
          </Rows>
          {voices.length > FEW ? <Button kind="plain" label={all ? "Show fewer" : `All ${voices.length} voices`} onPress={() => setAll((v) => !v)} /> : null}
          {Platform.OS === "android" ? <T as="note">Better voices can be installed in Android’s settings, under Text-to-speech.</T> : null}
        </>
      )}
    </View>
  );
}
