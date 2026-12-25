import assert from "node:assert/strict";
import { test } from "node:test";

import { packPosition } from "../src/index.js";
import { openPlace, placeBackDone, placeFromSession, placeKnown, placeMayGo, placeMoved, placeRead, placeSent, placeShown, placeToSend } from "../src/place.js";

const T = (min) => new Date(Date.UTC(2026, 11, 24, 12, min)).toISOString();

test("opening and leaving sends nothing, whatever the server says or doesn't", () => {
  let s = openPlace();
  assert.equal(placeToSend(s), null, "not answered yet");
  s = placeKnown(s, { position: 128000, at: T(0) });
  assert.deepEqual([s.position, s.go], [128000, true]);
  assert.equal(placeToSend(placeShown(s)), null, "a place that was only loaded isn't sent back");
  assert.equal(placeToSend(placeKnown(openPlace(), null)), null, "never opened before");
});

test("a request that fails is not 'start at 0': reading on from the start still counts, a glance doesn't", () => {
  let s = openPlace(); // GET failed: placeKnown never called
  assert.equal(placeToSend(s), null);
  s = placeMoved(s, 40, T(1));
  assert.deepEqual(placeToSend(s), { position: 40, at: T(1), seconds: 0 });
});

test("the saved copy opens at once; a newer place from another device wins, with a way back only if they had moved", () => {
  let s = openPlace({ device: { position: 100, at: T(0) } });
  assert.deepEqual([s.position, s.known], [100, true]);
  const still = placeKnown(s, { position: 4200, at: T(30) });
  assert.deepEqual([still.position, still.go, still.back], [4200, true, null]);
  s = placeMoved(s, 120, T(10));
  const moved = placeKnown(s, { position: 4200, at: T(30) });
  assert.deepEqual([moved.position, moved.back, placeToSend(moved)], [4200, 120, null]);
  const mine = placeKnown(s, { position: 90, at: T(5) });
  assert.deepEqual([mine.position, mine.go, placeToSend(mine).position], [120, false, 120]);
});

test("read here without a connection, further on elsewhere meanwhile: this place stands, the other is a tap away", () => {
  // Heard of at T(0); read on the phone at T(30) up to 4200; here at T(40), offline.
  const device = { position: 120, at: T(40), heard: T(0), unsent: true };
  const s = placeKnown(openPlace({ device }), { position: 4200, at: T(30) });
  assert.deepEqual([s.position, s.go, s.back, placeToSend(s).position, s.heard], [120, false, 4200, 120, T(30)]);
  // While the document is closed nothing of it goes.
  assert.equal(placeMayGo(device, { position: 4200, at: T(30) }), false);
  assert.equal(placeMayGo({ ...device, heard: undefined }, { position: 4200, at: T(30) }), false, "never heard of any");
  assert.equal(placeMayGo(device, { position: 80, at: T(0) }), true, "the one this device knew");
  assert.equal(placeMayGo(device, null), true);
  // What was sent is what the server has, and what this device has heard of.
  const sent = placeSent(s, placeToSend(s), { position: 120, at: T(40) });
  assert.deepEqual([sent.unsent, sent.heard], [false, T(40)]);
});

test("a tab left open can't take back the place reached on the phone", () => {
  let s = placeShown(placeKnown(openPlace(), { position: 100, at: T(0) }));
  // hidden, shown again two hours later: ask again
  assert.equal(placeToSend(s), null);
  s = placeKnown(s, { position: 4200, at: T(59) });
  assert.deepEqual([s.position, s.go, placeToSend(s)], [4200, true, null]);
});

test("what this device has and the server doesn't goes there when it can", () => {
  const s = placeKnown(openPlace({ device: { position: 77, at: T(3) } }), null);
  assert.deepEqual(placeToSend(s), { position: 77, at: T(3), seconds: 0 });
  const older = placeKnown(openPlace({ device: { position: 77, at: T(3) } }), { position: 5, at: T(1) });
  assert.equal(placeToSend(older).position, 77);
});

test("moving while a save is on its way: the last place still goes; the answer can bring a newer one", () => {
  let s = placeMoved(openPlace({ device: { position: 1, at: T(0) } }), 10, T(1));
  const sent = placeToSend(s);
  s = placeMoved(s, 20, T(2));
  s = placeSent(s, sent, { position: 10, at: T(1) });
  assert.equal(placeToSend(s).position, 20);
  s = placeSent(s, placeToSend(s), { position: 900, at: T(40) });
  assert.deepEqual([s.position, s.go, placeToSend(s)], [900, true, null]);
});

test("the way back: the place where reading stopped, not the last stop of a search", () => {
  let s = openPlace({ device: { position: 500, at: T(0) } });
  s = placeMoved(s, 9000, T(1), "jump");
  s = placeMoved(s, 12000, T(2), "jump");
  assert.equal(s.back, 500);
  s = placeMoved(placeMoved(placeMoved(s, 12100, T(3)), 12200, T(4)), 12300, T(5));
  assert.equal(s.back, 500, "it stays while reading on");
  s = placeMoved(s, 100, T(6), "jump");
  assert.equal(s.back, 12300, "but this is where they read now");
  assert.equal(placeBackDone(s).back, null);
});

test("time read is sent in whole seconds, and by itself when nobody moved", () => {
  let s = placeKnown(openPlace(), { position: 5, at: T(0) });
  s = placeRead(s, 3.4);
  assert.equal(placeToSend(s), null);
  s = placeRead(s, 4);
  const sent = placeToSend(s);
  assert.deepEqual(sent, { position: null, at: null, seconds: 7 });
  assert.ok(Math.abs(placeSent(s, sent, null).seconds - 0.4) < 1e-9);
});

test("a clock that runs behind the stored stamp still moves on", () => {
  const s = placeMoved(openPlace({ device: { position: 5, at: T(30) } }), 6, T(1));
  assert.ok(s.at > T(30));
});

test("the server's numbers", () => {
  assert.deepEqual(placeFromSession({ lastWordIndex: 12, lastPage: 3, positionAt: T(0) }, "epub", packPosition), { position: 3000012, at: T(0) });
  assert.deepEqual(placeFromSession({ lastWordIndex: 12, lastPage: 3, lastOpenedAt: T(0) }, "text", packPosition), { position: 12, at: T(0) });
  assert.equal(placeFromSession({ lastWordIndex: null, positionAt: null }, "text", packPosition), null);
  assert.equal(placeFromSession(null, "text", packPosition), null);
});
