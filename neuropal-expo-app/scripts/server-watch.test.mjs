// Coming back online without anybody pressing "Try again".
import assert from "node:assert/strict";
import { mock, test } from "node:test";

import { server, settle } from "./stubs.mjs";

const link = await import("../src/store/ApiLink.js");
const { AppState } = await import("react-native");
const { startServerWatch } = await import("../src/services/serverWatch.js");
await link.apiReady;
await settle();

test("a server that is down is asked again by itself: soon, then less often, at once when the app comes to the front", async () => {
  let asked = 0;
  let up = false;
  server.health = async () => {
    asked += 1;
    if (!up) throw new Error("Network request failed");
    return { ok: true, status: 200 };
  };
  mock.timers.enable({ apis: ["setTimeout"] });
  const pass = async (ms) => {
    mock.timers.tick(ms);
    await settle();
    return asked;
  };
  const stop = startServerWatch();
  await link.recheckApi();
  await link.recheckApi(); // a request that failed: not a reason to wait longer
  assert.deepEqual([link.getApiStatus().state, asked], ["down", 2]);
  assert.equal(await pass(5000), 3);
  assert.equal(await pass(5000), 3);
  assert.equal(await pass(5000), 4);
  AppState.emit("background");
  assert.equal(await pass(30000), 4, "nobody looks: nobody asks");
  up = true;
  AppState.emit("active");
  await settle();
  assert.deepEqual([link.getApiStatus().state, asked], ["ok", 5]);
  assert.equal(await pass(600000), 5, "it is there: no more questions");
  stop();
});
