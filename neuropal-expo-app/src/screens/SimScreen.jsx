import { useIsFocused, useRoute } from "@react-navigation/native";
import { useMemo, useState } from "react";
import { View } from "react-native";

import { Button, Icon, T } from "../components/primitives";
import { Screen } from "../components/Screen";
import Toast from "../components/toast";
import { VizView } from "../components/VizView";
import { VIZ_TEMPLATES, buildVizPage } from "../data/vizTemplates";
import { saveSimulationApi } from "../services/network";
import { useLayout } from "../theme/layout";
import { usePalette, useTheme } from "../theme/ThemeProvider";

/** One simulation: `template` (one that came with the app) or `spec` (made by AI). */
export function SimScreen() {
  const { template, title, spec, kept = true } = useRoute().params || {};
  const here = useIsFocused();
  const palette = usePalette();
  const { motionLevel } = useTheme();
  const { edge } = useLayout();
  const [saved, setSaved] = useState(null); // the spec whose saving worked after all
  const ready = VIZ_TEMPLATES.find((t) => t.id === template) || null;
  const made = ready ? null : spec;
  const html = useMemo(() => {
    if (ready) return buildVizPage(ready.spec, palette, motionLevel === "Still");
    return made ? buildVizPage({ ...made, script: made.drawJs }, palette, motionLevel === "Still") : null;
  }, [ready, made, palette, motionLevel]);

  const keep = async () => {
    try {
      await saveSimulationApi({ title, kind: "ai", spec: made });
      setSaved(made);
    } catch (error) {
      Toast.show({ type: "error", text1: "It isn’t saved", text2: error.message });
    }
  };

  return (
    <Screen title={ready?.title || title} back scroll={false} bleed>
      {made ? (
        <View style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", columnGap: 8, paddingHorizontal: edge, paddingBottom: 8 }}>
          <Icon name="error-outline" size={18} />
          <T as="note" style={{ flexShrink: 1 }}>
            Made by AI: the physics isn’t checked.
          </T>
          {kept || saved === made ? null : <Button kind="plain" label="Save" onPress={keep} />}
        </View>
      ) : null}
      {/* It stops when you leave. */}
      {here && html ? <VizView html={html} color={palette.surface} /> : null}
    </Screen>
  );
}
