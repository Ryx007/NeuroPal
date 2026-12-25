import AsyncStorage from "@react-native-async-storage/async-storage";

import Toast from "../components/toast";
import { fileStore } from "../services/fileStore";
import { appStore } from "./index";
import { createPersistence } from "./persist";

// This app's storage (store/persist.js): one per app, shared by the start-up,
// the sign-in and the export.

const list = (names) => (names.length > 1 ? `${names.slice(0, -1).join(", ")} and ${names.at(-1)}` : names[0]);

function tell({ kind, names }) {
  if (kind === "full") {
    Toast.show({ type: "error", text1: "This phone couldn’t save the last changes", text2: "Its storage may be full. NeuroPal keeps trying while it’s open.", visibilityTime: 10000 });
  } else {
    Toast.show({ type: "error", text1: `Couldn’t read ${list(names)}`, text2: "It’s kept aside on this phone. Everything else is here.", visibilityTime: 10000 });
  }
}

export const phone = createPersistence({ store: appStore, kv: AsyncStorage, files: fileStore, tell });
