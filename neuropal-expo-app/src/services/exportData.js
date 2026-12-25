import { Platform } from "react-native";

import { appStore } from "../store";
import { apiHost } from "../store/ApiLink";
import { PARTS } from "../store/persist";
import { localDate } from "./dayModel";
import { USE_MOCK, apiClient } from "./network";

// "Export my data": one JSON file with what is on this phone and what the
// account has on its server. What the server doesn't give is named, never left
// out silently.

const get = async (url) => (await apiClient.get(url, { timeout: 60000 })).data;

async function fromServer(missing) {
  const part = async (name, load) => {
    try {
      return await load();
    } catch {
      missing.push(name);
      return null;
    }
  };
  const documents = await part("documents", () => get("documents"));
  const [notes, day, look, simulations] = await Promise.all([
    part("notes", () => get("notes")),
    part("the day", () => get("me/day")),
    part("the look", async () => (await get("me/appearance")).appearance),
    part("saved visualizations", () => get("simulations")),
  ]);
  const perDocument = [];
  for (const doc of documents || []) {
    const id = doc._id || doc.id;
    perDocument.push({
      ...doc,
      annotations: await part(`highlights in “${doc.title}”`, () => get(`documents/${id}/annotations`)),
      questions: await part(`questions about “${doc.title}”`, () => get(`documents/${id}/chat`)),
    });
  }
  return { address: apiHost, documents: documents && perDocument, notes, day, look, simulations };
}

export async function collectMyData(state = appStore.getState()) {
  const missing = [];
  const phone = Object.fromEntries(PARTS.map((p) => [p.name, p.save(state)]));
  phone["your notes"] = state.notes.items;
  const server = USE_MOCK ? null : await fromServer(missing);
  return { data: { app: "NeuroPal", madeAt: new Date().toISOString(), account: state.auth.email || null, onThisPhone: phone, onTheServer: server, missing }, missing };
}

export async function exportMyData() {
  const { data, missing } = await collectMyData();
  const name = `neuropal-${localDate()}.json`;
  const text = JSON.stringify(data, null, 2);
  if (Platform.OS === "web") {
    const url = URL.createObjectURL(new Blob([text], { type: "application/json" }));
    const a = document.createElement("a");
    a.href = url;
    a.download = name;
    a.click();
    setTimeout(() => URL.revokeObjectURL(url), 10000);
    return { missing };
  }
  const FileSystem = require("expo-file-system/legacy");
  const Sharing = require("expo-sharing");
  const path = `${FileSystem.cacheDirectory}${name}`;
  await FileSystem.writeAsStringAsync(path, text);
  await Sharing.shareAsync(path, { mimeType: "application/json", dialogTitle: "Your NeuroPal data" });
  await FileSystem.deleteAsync(path, { idempotent: true }).catch(() => {});
  return { missing };
}
