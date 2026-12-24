import { useState } from "react";
import { View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { Button, Choices, Field, IconButton, Panel, Rows, Section, T, Toggle, withAlpha } from "../components/primitives";
import { Screen } from "../components/Screen";
import Toast, { undoToast } from "../components/toast";
import { setHome } from "../store/slices/lookSlice";
import { useLayout } from "../theme/layout";
import { usePalette } from "../theme/ThemeProvider";
import { HOME_SIZES, HOME_TILES, effectiveTiles, homeForSkin, interpretHome, moveTile, patchTile } from "../theme/tokens";

// Arrange Home: which parts it shows, in which order and size, and rules for
// weekdays and weekends ("reading first on weekdays"). A tap applies at once.

const SIZES = { S: "Small", M: "Medium", L: "Large" };
const WHEN = { first: "first", last: "last", hide: "hidden" };

export function HomeArrangeScreen() {
  const dispatch = useDispatch();
  const { phone } = useLayout();
  const look = useSelector((s) => s.look);
  const home = homeForSkin(look.home, look.skin);
  const [open, setOpen] = useState(null); // the tile whose settings show

  const save = (next, said) => {
    dispatch(setHome(next));
    if (said) undoToast(said, () => dispatch(setHome(home)));
  };

  return (
    <Screen title="Arrange Home" back width={960}>
      <View style={{ flexDirection: phone ? "column" : "row", gap: phone ? 0 : 40 }}>
        <View style={{ flex: phone ? undefined : 3 }}>
          <Rows>
            {home.tiles.map((t, i) => {
              const name = HOME_TILES[t.id].name;
              const rule = home.rules.find((r) => r.tile === t.id);
              const showing = open === t.id;
              return (
                <View key={t.id} style={{ paddingVertical: 4 }}>
                  <View style={{ flexDirection: "row", alignItems: "center", minHeight: 56 }}>
                    <View style={{ flex: 1 }}>
                      <T as="body" tone={t.hidden ? "dim" : undefined}>
                        {name}
                      </T>
                      <T as="note">{[t.hidden ? "Hidden" : SIZES[t.size], rule ? `${WHEN[rule.act]} on ${rule.scope.toLowerCase()}` : null].filter(Boolean).join(", ")}</T>
                    </View>
                    <IconButton icon="arrow-upward" size={20} label={`Move ${name} up`} disabled={i === 0} onPress={() => save(moveTile(home, t.id, -1))} />
                    <IconButton icon="arrow-downward" size={20} label={`Move ${name} down`} disabled={i === home.tiles.length - 1} onPress={() => save(moveTile(home, t.id, 1))} />
                    <IconButton icon={showing ? "expand-less" : "expand-more"} label={`Size of ${name}, and whether it shows`} selected={showing} onPress={() => setOpen(showing ? null : t.id)} />
                  </View>
                  {showing ? (
                    <View style={{ paddingBottom: 12, gap: 8 }}>
                      <Choices label={`Size of ${name}`} hideLabel value={t.size} options={HOME_SIZES.map((v) => ({ value: v, label: SIZES[v] }))} onChange={(size) => save(patchTile(home, t.id, { size, hidden: false }))} />
                      <Toggle title="On Home" value={!t.hidden} onChange={(on) => save(patchTile(home, t.id, { hidden: !on }))} />
                      {rule ? <Button kind="plain" label={`Forget the rule for ${rule.scope.toLowerCase()}`} onPress={() => save({ ...home, rules: home.rules.filter((r) => r !== rule) }, "Rule removed")} /> : null}
                    </View>
                  ) : null}
                </View>
              );
            })}
          </Rows>
          <AskPal home={home} onSave={save} />
        </View>
        {phone ? null : (
          <View style={{ flex: 2 }}>
            <Preview home={home} />
          </View>
        )}
      </View>
    </Screen>
  );
}

function AskPal({ home, onSave }) {
  const [text, setText] = useState("");
  const [error, setError] = useState(null);
  const [idea, setIdea] = useState(null);
  const ask = () => {
    if (!text.trim()) return;
    const r = interpretHome(text, home);
    setError(r.error || null);
    setIdea(r.error ? null : r);
  };
  return (
    <Section title="Or say it">
      <View style={{ gap: 16 }}>
        <Field
          label="How should Home be?"
          hideLabel
          value={text}
          onChangeText={(t) => {
            setText(t);
            setError(null);
          }}
          onSubmitEditing={ask}
          maxLength={200}
          returnKeyType="go"
          placeholder="Reading first on weekdays"
          error={error}
          trailing={<IconButton icon="arrow-forward" label="Show it" disabled={!text.trim()} onPress={ask} />}
        />
        {idea ? (
          <Panel>
            <Preview home={idea.next} />
            <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 16 }}>
              <Button
                label="Keep it"
                onPress={() => {
                  onSave(idea.next, "Home is rearranged");
                  setIdea(null);
                  setText("");
                }}
              />
              <Button
                kind="quiet"
                label="Leave it"
                onPress={() => {
                  setIdea(null);
                  Toast.hide();
                }}
              />
            </View>
          </Panel>
        ) : null}
      </View>
    </Section>
  );
}

// Home as it is today, in blocks.
function Preview({ home }) {
  const palette = usePalette();
  const tiles = effectiveTiles(home, new Date());
  return (
    <View accessible accessibilityLabel={`Today: ${tiles.map((t) => HOME_TILES[t.id].name).join(", ")}`} style={{ gap: 6 }}>
      <T as="note">Today</T>
      {tiles.map((t) => (
        <View key={t.id} style={{ minHeight: { S: 30, M: 48, L: 72 }[t.size], justifyContent: "center", paddingHorizontal: 12, borderRadius: 8, backgroundColor: withAlpha(palette.outline, 0.18) }}>
          <T as="note" style={{ color: palette.onSurface }}>
            {HOME_TILES[t.id].name}
          </T>
        </View>
      ))}
    </View>
  );
}
