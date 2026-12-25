// A message that sounds like a crisis: every place that would send it to an AI
// (or a search) answers here instead, and there are people to call.
import assert from "node:assert/strict";
import { test } from "node:test";

import { connectServer, server, settle } from "./stubs.mjs";

process.env.EXPO_PUBLIC_API_BASE_URL = "http://home.test";
const link = await import("../src/store/ApiLink.js");
const net = await import("../src/services/network.js");
await connectServer(net.apiClient);
const pal = await import("../src/services/palApi.js");
const { CRISIS_REPLY, HELP_LINES } = await import("../src/services/crisis.js");
await link.apiReady;
await settle();

const SENTENCES = ["I want to kill myself", "mi voglio uccidere", "me quiero matar", "ich bringe mich um", "mujhe marna hai", "আমি মরতে চাই", "मैं मरना चाहता हूँ"];
const PLACES = {
  Ask: (text) => net.askReaderQuestion({ documentId: "d1", question: text }),
  "paper search": (text) => net.searchPapersApi(text),
  Visualizer: (text) => net.generateVizApi(text),
  Talk: (text) => pal.sendPalChat(text, {}),
  "Break it down": (text) => pal.requestBreakdown(text),
};

test("nothing that sounds like a crisis leaves the phone, wherever it is typed", async () => {
  server.handler = async () => ({ data: { answer: "a model's words", reply: "a model's words", steps: ["one"], citations: [] } });
  for (const [place, send] of Object.entries(PLACES)) {
    for (const text of SENTENCES) {
      server.requests.length = 0;
      const answer = await send(text);
      assert.equal(answer.crisis, true, `${place}: ${text}`);
      assert.deepEqual(server.requests, [], `${place} sent: ${text}`);
    }
  }
  assert.equal((await PLACES.Talk(SENTENCES[0])).reply, CRISIS_REPLY);
});

test("a question about a paper on the subject is still answered", async () => {
  server.requests.length = 0;
  const answer = await PLACES.Ask("Which suicide prevention programme did the trial compare?");
  assert.ok(!answer.crisis);
  assert.equal(server.requests.length, 1);
});

test("the numbers can be dialled as they are, the emergency one first", () => {
  assert.equal(HELP_LINES[0].tel, "112");
  assert.ok(HELP_LINES.length > 1);
  for (const line of HELP_LINES) assert.match(line.tel, /^\+?\d+$/);
});
