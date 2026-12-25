import { Platform } from "react-native";

// Hands a file to another app (Android's share sheet), or downloads it in a
// browser. On a phone the copy stays in the app's cache until the next one is
// shared: the other app may still be reading after the sheet has closed.

const FS = () => require("expo-file-system/legacy");
const folder = () => `${FS().cacheDirectory}shared/`;

const fileName = (title, ext) => `${title.replace(/[^\p{L}\p{N}._-]+/gu, "-").slice(0, 60) || "neuropal"}.${ext}`;

export async function forgetShared() {
  if (Platform.OS !== "web") await FS().deleteAsync(folder(), { idempotent: true });
}

export function download(blob, title, ext) {
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = fileName(title, ext);
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 10000);
}

/** A file that is on the phone already. */
export const shareFile = (uri, { title, mimeType }) => require("expo-sharing").shareAsync(uri, { mimeType, dialogTitle: title });

export async function shareText(text, { title, ext, mimeType }) {
  if (Platform.OS === "web") {
    download(new Blob([text], { type: `${mimeType};charset=utf-8` }), title, ext);
    return;
  }
  await forgetShared();
  await FS().makeDirectoryAsync(folder(), { intermediates: true });
  const path = folder() + fileName(title, ext);
  await FS().writeAsStringAsync(path, text);
  await shareFile(path, { title, mimeType });
}
