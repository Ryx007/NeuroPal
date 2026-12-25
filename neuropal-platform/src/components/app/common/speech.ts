"use client";
// "Say this", for samples in Settings and for Pal. Reading aloud is the
// reader's own (lib/neuropal/reader/tts.ts); this only previews a voice.
import { speechSupported } from "@/lib/neuropal/reader/tts";

/** Speak a short sample. `onEnd` when it ends or fails; false without speech. */
export function speakSample(text: string, opts: { voiceURI: string | null; lang?: string; rate: number; pitch: number; onEnd?: () => void }): boolean {
  if (!speechSupported()) return false;
  const synth = window.speechSynthesis;
  synth.cancel();
  const u = new window.SpeechSynthesisUtterance(text);
  const voice = opts.voiceURI ? synth.getVoices().find((v) => v.voiceURI === opts.voiceURI) : undefined;
  if (voice) u.voice = voice;
  u.lang = voice?.lang ?? opts.lang ?? "en";
  u.rate = opts.rate;
  u.pitch = opts.pitch;
  u.onend = () => opts.onEnd?.();
  u.onerror = () => opts.onEnd?.();
  synth.speak(u);
  return true;
}

export function stopSpeaking() {
  if (speechSupported()) window.speechSynthesis.cancel();
}
