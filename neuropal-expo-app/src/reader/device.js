// The phone's side of reading (modules/np-reader, Android). Everywhere else, and
// in an app built without it, these do nothing.
import { Platform } from "react-native";

let native = null;
if (Platform.OS === "android") {
  try {
    native = require("expo-modules-core").requireOptionalNativeModule("NpReader");
  } catch {
    // built without it
  }
}
const listen = (event, fn) => {
  const sub = native?.addListener(event, fn);
  return () => sub?.remove();
};

/**
 * While the voice reads: a notification with the title, the chapter and its
 * buttons, which also keeps the app awake with the screen off. null = gone.
 * @param {{ title: string, chapter: string, playing: boolean } | null} now
 */
export const showVoice = (now) => (now ? native?.voice(now.title, now.chapter, now.playing) : native?.quiet());
/** fn("play" | "pause" | "next" | "previous" | "stop" | "interrupted" | "over"): its buttons, a headset, a phone call. */
export const onVoiceCommand = (fn) => listen("onCommand", ({ command }) => fn(command));

/** Which keys come here: `volume` the volume keys, `letters` a hardware keyboard's. */
export const watchKeys = ({ volume = false, letters = false }) => native?.keys(volume, letters);
export const onKey = (fn) => listen("onKey", ({ key, shift }) => fn(key, shift));

/** `brightness` 0…1, or null for the phone's own; `awake`: the screen stays on. */
export const setScreen = ({ brightness = null, awake = false }) => native?.screen(brightness ?? -1, awake);
export const hasBrightness = Boolean(native);

/** Put words on the clipboard. false: there was no way to. */
export async function copyText(text) {
  try {
    if (native) return native.copy(text);
    if (Platform.OS === "web") {
      await navigator.clipboard.writeText(text);
      return true;
    }
  } catch {
    // said below
  }
  return false;
}
export const canLookUp = Boolean(native);
/** The phone's dictionary and translation apps. */
export const lookUp = (text) => native?.lookUp(text);
export const canShare = Platform.OS !== "web";
export const shareText = (text) => require("react-native").Share.share({ message: text }).catch(() => {});
