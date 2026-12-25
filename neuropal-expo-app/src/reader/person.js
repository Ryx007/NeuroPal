// Answers come late: by then somebody else can be signed in, and what the server
// said about one person's documents must not become another's.
import { phone } from "../store/phone";

/** Asked before a request, answered after it: are the things that are open here still the same person's? */
export function samePerson() {
  const who = phone.who();
  return () => phone.who() === who;
}

/** `work(same)`, one run at a time; somebody else's run is not waited for. */
export function oneAtATime(work) {
  let running = null; // { same, done }
  return () => {
    if (running?.same()) return running.done;
    const mine = { same: samePerson() };
    mine.done = work(mine.same).finally(() => {
      if (running === mine) running = null;
    });
    running = mine;
    return mine.done;
  };
}

let signOuts = 0;
/** At a sign-out, before the copies of the documents are cleared away. */
export const endCopying = () => {
  signOuts += 1;
};
/** Copies are only for who is signed in: true until the next sign-out. */
export function signedInStill() {
  const since = signOuts;
  return () => signOuts === since;
}
