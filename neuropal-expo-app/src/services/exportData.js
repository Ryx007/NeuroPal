import { appStore } from "../store";
import { apiHost } from "../store/ApiLink";
import { PARTS } from "../store/persist";
import { shareText } from "../utils/shareFile";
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
  await shareText(JSON.stringify(data, null, 2), { title: `neuropal-${localDate()}`, ext: "json", mimeType: "application/json" });
  return { missing };
}
