import { useIsFocused, useNavigation } from "@react-navigation/native";
import { useCallback, useEffect, useRef, useState } from "react";
import { View } from "react-native";

import { CrisisAnswer } from "../components/calm/HelpLines";
import { Button, Field, IconButton, Row, Rows, Section, T } from "../components/primitives";
import { Screen } from "../components/Screen";
import Toast, { undoToast } from "../components/toast";
import { VIZ_TEMPLATES } from "../data/vizTemplates";
import { USE_MOCK, deleteSimulationApi, generateVizApi, listSimulationsApi, saveSimulationApi } from "../services/network";

// Physics to turn knobs on: the checked simulations that come with the app, and
// new ones from a description. What the server recognises as one of ours opens
// ours; what the AI writes is kept at once and marked as unchecked.

export function VisualizerScreen() {
  const navigation = useNavigation();
  const here = useIsFocused();
  const looking = useRef(here);
  looking.current = here;
  const [wish, setWish] = useState("");
  const [making, setMaking] = useState(false);
  const [error, setError] = useState(null);
  const [crisis, setCrisis] = useState(false);
  const [mine, setMine] = useState([]);

  const load = useCallback(async () => {
    try {
      // Older versions also kept bookmarks of the ready ones; those are all below.
      setMine((await listSimulationsApi()).filter((s) => s.kind === "ai"));
    } catch {
      // the line above the bar says that the server is away
    }
  }, []);
  useEffect(() => {
    if (here) load();
  }, [here, load]);

  const make = async () => {
    const text = wish.trim();
    if (!text || making) return;
    setMaking(true);
    setError(null);
    setCrisis(false);
    try {
      const answer = await generateVizApi(text);
      if (answer.crisis) {
        setCrisis(true);
        return;
      }
      let params = { template: answer.template };
      if (!VIZ_TEMPLATES.some((t) => t.id === answer.template)) {
        const spec = { title: answer.title, blurb: answer.blurb, sliders: answer.sliders, drawJs: answer.drawJs };
        const kept = await saveSimulationApi({ title: spec.title, kind: "ai", spec }).then(
          () => true,
          () => false
        );
        params = { title: spec.title, spec, kept };
        load();
      }
      setWish("");
      const open = () => navigation.navigate("Sim", params);
      // It takes a while; whoever has gone on isn't pulled back.
      if (looking.current) open();
      else Toast.show({ type: "success", text1: "Your simulation is ready", action: { label: "Open", onPress: open }, visibilityTime: 10000 });
    } catch (e) {
      setError(e.message);
    } finally {
      setMaking(false);
    }
  };

  const remove = async (sim) => {
    setMine((list) => list.filter((s) => s !== sim));
    try {
      await deleteSimulationApi(sim._id);
    } catch (e) {
      Toast.show({ type: "error", text1: "It’s still there", text2: e.message });
      load();
      return;
    }
    undoToast(`“${sim.title}” deleted`, async () => {
      await saveSimulationApi({ title: sim.title, kind: "ai", spec: sim.spec }).catch((e) => Toast.show({ type: "error", text1: "It couldn’t be brought back", text2: e.message }));
      load();
    });
  };

  return (
    <Screen title="Visualizer" back>
      {USE_MOCK ? null : (
        <View style={{ marginTop: 8, gap: 12 }}>
          <Field
            label="What would you like to see?"
            value={wish}
            onChangeText={(t) => {
              setWish(t);
              setError(null);
              setCrisis(false);
            }}
            onSubmitEditing={make}
            returnKeyType="go"
            maxLength={500}
            placeholder="A capacitor charging through a resistor"
            error={error}
            helper={making ? "Writing it. This can take a minute; you can go on meanwhile." : undefined}
          />
          {crisis ? <CrisisAnswer /> : <Button label={making ? "Making it…" : "Make it"} busy={making} disabled={!wish.trim()} onPress={make} />}
        </View>
      )}
      {mine.length ? (
        <Section title="Yours">
          <Rows>
            {mine.map((sim) => (
              <Row key={sim._id} title={sim.title} note="Made by AI, not checked" onPress={() => navigation.navigate("Sim", { title: sim.title, spec: sim.spec || {}, kept: true })} right={<IconButton icon="delete-outline" size={22} label={`Delete ${sim.title}`} onPress={() => remove(sim)} />} />
            ))}
          </Rows>
        </Section>
      ) : null}
      <Section title="Ready to turn">
        <T as="note">Checked physics, also without a connection.</T>
        <Rows>
          {VIZ_TEMPLATES.map((t) => (
            <Row key={t.id} icon={t.icon} title={t.title} note={t.blurb} onPress={() => navigation.navigate("Sim", { template: t.id })} />
          ))}
        </Rows>
      </Section>
    </Screen>
  );
}
