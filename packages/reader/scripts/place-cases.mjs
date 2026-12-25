// What the Dart and Swift ports of src/place.js are checked against: runs of
// events with the state after each one and what would be sent.
import { packPosition } from "../src/index.js";
import { openPlace, placeBackDone, placeFromSession, placeKnown, placeMayGo, placeMoved, placeRead, placeSent, placeShown, placeToSend } from "../src/place.js";

let seed = 9;
const rnd = (n) => (seed = (seed * 48271) % 2147483647) % n;
const T = (min) => new Date(Date.UTC(2026, 11, 24, 12, min)).toISOString();
const place = () => ({ position: rnd(9) * 100, at: T(rnd(40)) });

export function buildPlaceCases() {
  seed = 9;
  const runs = [];
  for (let r = 0; r < 60; r++) {
    const device = rnd(2) ? { ...place(), ...(rnd(3) ? { heard: T(rnd(40)) } : {}), ...(rnd(3) ? {} : { unsent: true }) } : null;
    let s = openPlace({ device });
    let onItsWay = null;
    const steps = [{ do: "open", device, state: s, send: placeToSend(s) }];
    for (let k = 0; k < 9; k++) {
      const e = ["known", "known", "moved", "moved", "moved", "read", "send", "sent", "shown", "backDone"][rnd(10)];
      const step = { do: e };
      if (e === "known") s = placeKnown(s, (step.server = rnd(4) ? place() : null));
      else if (e === "moved") {
        Object.assign(step, { position: rnd(9) * 100, now: T(rnd(50)), how: ["turn", "voice", "jump", "scroll"][rnd(4)] });
        s = placeMoved(s, step.position, step.now, step.how);
      } else if (e === "read") s = placeRead(s, (step.seconds = rnd(12)));
      else if (e === "send") onItsWay = placeToSend(s);
      else if (e === "sent") {
        if (!onItsWay) continue;
        step.sent = onItsWay;
        step.answer = rnd(3) ? { position: onItsWay.position ?? 0, at: onItsWay.at } : rnd(2) ? place() : null;
        if (step.answer && !step.answer.at) step.answer = null;
        s = placeSent(s, step.sent, step.answer);
        onItsWay = null;
      } else if (e === "shown") s = placeShown(s);
      else s = placeBackDone(s);
      steps.push({ ...step, state: s, send: placeToSend(s) });
    }
    runs.push(steps);
  }
  const sessions = [
    [{ lastWordIndex: 12, lastPage: 3, positionAt: T(0) }, "epub"],
    [{ lastWordIndex: 12, lastPage: 3, positionAt: "2026-12-24T12:00:00Z" }, "text"],
    [{ lastWordIndex: 12.7, lastPage: null, lastOpenedAt: T(1) }, "epub"],
    [{ lastWordIndex: null, positionAt: T(0) }, "text"],
    [{ lastWordIndex: 4, positionAt: null, lastOpenedAt: null }, "text"],
    [null, "text"],
  ].map(([session, kind]) => ({ session, kind, out: placeFromSession(session, kind, packPosition) }));
  const mayGo = [
    [{ position: 100, at: T(20), heard: T(5) }, null],
    [{ position: 100, at: T(20), heard: T(5) }, { position: 900, at: T(5) }],
    [{ position: 100, at: T(20), heard: T(5) }, { position: 900, at: T(9) }],
    [{ position: 100, at: T(20), heard: T(5) }, { position: 100, at: T(9) }],
    [{ position: 100, at: T(20) }, { position: 900, at: T(9) }],
    [{ position: 100, at: T(20) }, { position: 0, at: null }],
  ].map(([kept, server]) => ({ kept, server, out: placeMayGo(kept, server) }));
  return { runs, sessions, mayGo };
}
