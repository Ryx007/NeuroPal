import { useEffect, useState } from "react";
import { View } from "react-native";
import { useDispatch } from "react-redux";

import { askForAlarms } from "../../services/alarms";
import { getCurrentCoords } from "../../services/locationAnchors";
import { TEXT_MAX, addAnchor, removeAnchor, restoreDayItem, updateAnchor } from "../../store/slices/homeSlice";
import { Button, Choices, Field, T, Toggle } from "../primitives";
import { Sheet } from "../Sheet";
import { undoToast } from "../toast";
import { TimeField } from "./TimeField";

// Make or change an anchor: something that happens at a set time every day.
// Saving one that rings asks for the alarms, the first time.

const KINDS = [
  { value: "medication", label: "Medication", icon: "medication" },
  { value: "free-breakfast", label: "Break", icon: "free-breakfast" },
  { value: "school", label: "Study", icon: "school" },
  { value: "directions-walk", label: "Move", icon: "directions-walk" },
  { value: "flag", label: "Other", icon: "flag" },
];

const fresh = (anchor) => ({
  title: anchor?.title || "",
  subtitle: anchor?.subtitle || "",
  time: { hour: anchor?.time?.hour ?? new Date().getHours(), minute: anchor?.time?.minute ?? 0 },
  icon: KINDS.some((k) => k.value === anchor?.icon) ? anchor.icon : anchor ? anchor.icon || "flag" : "flag",
  location: anchor?.location || null,
});

export function AnchorEditor({ open, anchor, onClose }) {
  const dispatch = useDispatch();
  const [draft, setDraft] = useState(() => fresh(anchor));
  const [before, setBefore] = useState(draft);
  const [missing, setMissing] = useState(false);
  const [place, setPlace] = useState(null); // null | "asking" | an error's words

  useEffect(() => {
    if (!open) return;
    const next = fresh(anchor);
    setDraft(next);
    setBefore(next);
    setMissing(false);
    setPlace(null);
  }, [open, anchor]);

  const set = (patch) => setDraft((d) => ({ ...d, ...patch }));
  const changed = JSON.stringify(draft) !== JSON.stringify(before);

  const save = () => {
    if (!draft.title.trim()) {
      setMissing(true);
      return;
    }
    const fields = { title: draft.title, subtitle: draft.subtitle, hour: draft.time.hour, minute: draft.time.minute, icon: draft.icon, location: draft.location };
    dispatch(anchor ? updateAnchor({ id: anchor.id, ...fields }) : addAnchor(fields));
    onClose();
    askForAlarms();
  };
  const remove = () => {
    dispatch(removeAnchor(anchor.id));
    onClose();
    undoToast(`“${anchor.title}” deleted`, () => dispatch(restoreDayItem({ section: "anchors", item: anchor })));
  };
  const setHere = async (on) => {
    if (!on) {
      set({ location: null });
      return;
    }
    setPlace("asking");
    try {
      set({ location: { ...(await getCurrentCoords()), radius: 150 } });
      setPlace(null);
    } catch (error) {
      setPlace(error?.message || "The phone couldn’t say where it is.");
    }
  };

  return (
    <Sheet
      open={open}
      onClose={onClose}
      unsaved={changed}
      title={anchor ? "Edit anchor" : "New anchor"}
      footer={
        <>
          <Button label="Save" onPress={save} />
          {anchor ? <Button kind="plain" tone="error" label="Delete" accessibilityLabel={`Delete ${anchor.title}`} onPress={remove} style={{ marginLeft: "auto" }} /> : null}
        </>
      }
    >
      <View style={{ gap: 24 }}>
        <Field label="What" value={draft.title} onChangeText={(title) => set({ title })} maxLength={TEXT_MAX.anchorTitle} placeholder="Lunch, meds, a walk" error={missing && !draft.title.trim() ? "Give it a name first." : null} returnKeyType="next" />
        <TimeField label="When, every day" value={draft.time} onChange={(time) => set({ time })} />
        <Choices label="Kind" value={draft.icon} options={KINDS} onChange={(icon) => set({ icon })} />
        <Field label="Note" value={draft.subtitle} onChangeText={(subtitle) => set({ subtitle })} maxLength={TEXT_MAX.anchorSubtitle} placeholder="Optional" />
        <View>
          <Toggle title="Also at this place" note="Reminds you when you open NeuroPal within 150 m of where you are now." value={Boolean(draft.location)} onChange={setHere} />
          {place === "asking" ? <T as="note">Finding where you are…</T> : place ? <T as="note" tone="error" accessibilityLiveRegion="polite">{place}</T> : null}
        </View>
        {draft.icon === "medication" ? <T as="note">The alarm says “Medication” and the time, never the name.</T> : null}
      </View>
    </Sheet>
  );
}
