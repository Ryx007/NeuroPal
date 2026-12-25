import { useCallback, useEffect, useId, useLayoutEffect, useMemo, useRef, useState } from "react";
import { Platform, Text, View } from "react-native";
import { Gesture, GestureDetector } from "react-native-gesture-handler";
import Animated, { Easing, useAnimatedReaction, useAnimatedStyle, useSharedValue, withSpring, withTiming } from "react-native-reanimated";
import { scheduleOnRN } from "react-native-worklets";

import { announce } from "../../services/announce";
import { usePalette, useTheme } from "../../theme/ThemeProvider";
import { hapticCommit, hapticTick } from "../motion/haptics";
import { StateGlyph } from "./StateGlyph";
import { LEVEL_STEP, REGION_EDGES, STATE_REGIONS, clamp01, levelFor, regionOf, stateTint, toValue } from "./stateScale";

// "How are you right now?" as a slider: one 0–100 track in three equal
// regions (okay / a bit off / overwhelmed). Drag the knob or tap
// anywhere on the track; when you let go, the region the knob rests in
// becomes your state (the same setNervousState the buttons dispatch) and the
// exact level is saved too. Screen readers adjust it in steps of 5 and the
// arrow keys move it on the web: the knob moves at once and the level saves
// a second after the last step (or when focus leaves, on the web), so you can
// step through to 70–100 without the calming steps opening at 67 on the way.
// onCommit(state, level, { viaSteps }) says how the change was made; Home
// opens the calming steps only for a drag or tap. The knob runs on the UI
// thread (gesture-handler Pan/Tap + Reanimated), so dragging stays smooth
// even when JS is busy.

// How the knob moves at each motion level: a spring, a glide, or not at all, and
// how much it grows under the finger.
const spring = (bounce) => ({ damping: 18 / bounce, stiffness: 240, mass: 0.7 });
const MOVES = {
  Still: { on: false, settle: null, glide: 0, lift: 1 },
  Calm: { on: true, settle: null, glide: 380, lift: 1 },
  Lively: { on: true, settle: spring(1), glide: 0, lift: 1.12 },
  Wild: { on: true, settle: spring(1.7), glide: 0, lift: 1.15 },
};

const KNOB = 32;
const INSET = KNOB / 2; // the track starts and ends under the knob's centre
const HEIGHT = 48;
const LINE_Y = HEIGHT / 2; // centre line of the track
const BUBBLE_TOP = -26; // the value, above the finger while it moves
const EDGES = [0, REGION_EDGES[0], REGION_EDGES[1], 1];
// "activate" = a screen-reader double tap. Without it TalkBack taps the
// track's centre, which saved "Bit off · 50".
const A11Y_ACTIONS = [{ name: "increment" }, { name: "decrement" }, { name: "activate" }];
const KEY_STEPS = { ArrowRight: LEVEL_STEP, ArrowUp: LEVEL_STEP, ArrowLeft: -LEVEL_STEP, ArrowDown: -LEVEL_STEP, PageUp: 10, PageDown: -10 };
const STEP_SAVE_MS = 1000; // keys / screen reader: save this long after the last step
// Warns before use (WCAG 3.2.2): only a drag or tap opens the calming steps.
const HINT = "Saves a second after your last change. Dragging or tapping into Overwhelmed opens the calming steps.";
const DIM = 0.55; // regions the knob isn't in (never fainter: the track keeps its shape)
const calmEase = Easing.out(Easing.cubic);

function svgId(raw, prefix) {
  return `${prefix}-${raw.replace(/[^a-zA-Z0-9_-]/g, "")}`;
}

// One region's stretch of the track. Brightest while the knob is in it. The
// fade only starts when the active region actually changes (a timing set
// inside the style itself would restart on every drag frame and lag).
function Band({ index, left, width, top, height, radius, color, pos, engaged, instant }) {
  const opacity = useSharedValue(DIM);
  useAnimatedReaction(
    () => (engaged.get() > 0.5 && regionOf(pos.get()) === index ? 1 : DIM),
    (target, prev) => {
      if (target === prev) return;
      opacity.set(instant || prev === null ? target : withTiming(target, { duration: 160 }));
    },
    [index, instant]
  );
  const style = useAnimatedStyle(() => ({ opacity: opacity.get() }));
  return (
    <Animated.View
      pointerEvents="none"
      style={[{ position: "absolute", left, top, width, height, borderRadius: radius, backgroundColor: color }, style]}
    />
  );
}

function Knob({ region, tint }) {
  const palette = usePalette();
  return (
    <View
      style={{
        width: KNOB,
        height: KNOB,
        borderRadius: KNOB / 2,
        alignItems: "center",
        justifyContent: "center",
        borderWidth: 2.5,
        borderColor: region ? tint : palette.control,
        backgroundColor: palette.surfaceHighest,
      }}
    >
      {region ? <StateGlyph shape={region.shape} color={tint} size={12} /> : <View style={{ width: 6, height: 6, borderRadius: 3, backgroundColor: palette.onSurfaceVariant }} />}
    </View>
  );
}

// `label` is the slider's own name: the words under it are buttons that say the
// same (CheckIn.jsx).
export function StateSlider({ nervous, level, onCommit, label = "How you are, from okay to overwhelmed", style }) {
  // The gesture worklets reach the latest handlers through a ref (see `api`
  // below), which React Compiler can't prove safe, so this one component
  // opts out of auto-memoisation; the gesture itself is memoised by hand.
  "use no memo";
  const palette = usePalette();
  const { motionLevel } = useTheme();
  const committed = levelFor(nervous, level); // null = no check-in yet
  const hintId = svgId(useId(), "slh");

  const pos = useSharedValue(committed ?? 0.5);
  const engaged = useSharedValue(committed == null ? 0 : 1);
  const width = useSharedValue(0);
  const bubbleW = useSharedValue(0);
  const lift = useSharedValue(0);
  const dragging = useSharedValue(0);
  const lastRegion = useSharedValue(committed == null ? -1 : regionOf(committed));
  const lastValue = useSharedValue(-1);

  const [w, setW] = useState(0);
  const [live, setLive] = useState(null); // {v, r} while a finger is dragging
  const [stepped, setStepped] = useState(null); // {v, r} after key / screen-reader steps, until they save
  const [focusRing, setFocusRing] = useState(false);
  const justCommitted = useRef(committed); // the level this slider last saved
  const stored = useRef(committed); // the store's level, kept current even mid-drag
  const pending = useRef(null); // { lv, timer }: steps not saved yet
  const valueRef = useRef(committed == null ? null : toValue(committed));

  const { on: animOn, settle, glide: calm, lift: liftTo } = MOVES[motionLevel] || MOVES.Lively;

  // Move the knob (keys, screen reader, buttons, store changes).
  const glide = (target) => {
    if (settle) pos.set(withSpring(target, settle));
    else if (calm) pos.set(withTiming(target, { duration: calm, easing: calmEase }));
    else pos.set(target);
  };
  const engage = (on) => {
    const to = on ? 1 : 0;
    engaged.set(animOn ? withTiming(to, { duration: calm || 200 }) : to);
  };

  // Steps not saved yet are dropped (a drag, a tap or the store took over).
  const dropSteps = () => {
    const p = pending.current;
    if (!p) return;
    clearTimeout(p.timer);
    pending.current = null;
    setStepped(null);
  };

  // Follow the store: a state button, another screen or a cleared state.
  useEffect(() => {
    stored.current = committed;
    if (justCommitted.current === committed) return; // our own save coming back
    // A check-in made elsewhere wins over steps that haven't saved yet.
    dropSteps();
    valueRef.current = committed == null ? null : toValue(committed);
    if (dragging.get() === 1) return; // the drag decides; a cancelled one goes back to stored.current
    justCommitted.current = committed;
    glide(committed ?? 0.5);
    engage(committed != null);
    lastRegion.set(committed == null ? -1 : regionOf(committed));
  }, [committed]); // eslint-disable-line react-hooks/exhaustive-deps

  // `how.viaSteps`: keys or a screen reader made it, not a drag or a tap.
  const commitLevel = (lv, how) => {
    dropSteps();
    const snapped = toValue(lv) / 100;
    justCommitted.current = snapped;
    valueRef.current = toValue(snapped);
    hapticCommit();
    if (onCommit) onCommit(STATE_REGIONS[regionOf(snapped)].id, snapped, how || { viaSteps: false });
  };
  // Keyboard and screen reader: the knob moves now; the level saves after a
  // pause (STEP_SAVE_MS), on blur (web) or when the slider goes away.
  const stepTo = (v) => {
    const lv = Math.max(0, Math.min(100, Math.round(v))) / 100;
    glide(lv);
    engage(true);
    lastRegion.set(regionOf(lv));
    valueRef.current = toValue(lv);
    setStepped({ v: toValue(lv), r: regionOf(lv) });
    if (pending.current) clearTimeout(pending.current.timer);
    pending.current = { lv, timer: setTimeout(() => api.current.flush(), STEP_SAVE_MS) };
  };
  const stepBy = (delta) => stepTo((valueRef.current ?? 50) + delta);
  const flushSteps = () => {
    const p = pending.current;
    if (!p) return;
    clearTimeout(p.timer);
    pending.current = null;
    setStepped(null);
    // Stepped away and back again: nothing to save.
    if (stored.current != null && toValue(stored.current) === toValue(p.lv)) return;
    commitLevel(p.lv, { viaSteps: true });
  };

  // UI-thread → JS bridge with a stable identity, so the gesture below is
  // built once and never holds stale props.
  const api = useRef({});
  useLayoutEffect(() => {
    api.current = {
      commit: commitLevel,
      flush: flushSteps,
      begin: dropSteps, // a drag started: it replaces any unsaved steps
      live: (v, r) => setLive({ v, r }),
      end: () => setLive(null),
      tick: hapticTick,
      // A cancelled drag: back to what the store holds now (it may have
      // changed mid-drag, e.g. a widget or Pal sheet check-in).
      revert: () => {
        const s = stored.current;
        justCommitted.current = s;
        valueRef.current = s == null ? null : toValue(s);
        glide(s ?? 0.5);
        engage(s != null);
        lastRegion.set(s == null ? -1 : regionOf(s));
      },
    };
  });
  // Steps still waiting when the slider unmounts are saved, not lost.
  useEffect(() => () => api.current.flush?.(), []);
  const toJS = useCallback((name, a, b) => {
    const fn = api.current[name];
    if (fn) fn(a, b);
  }, []);

  const gesture = useMemo(() => {
    const posFromX = (x) => {
      "worklet";
      const span = width.get() - KNOB;
      return span > 0 ? clamp01((x - INSET) / span) : 0.5;
    };
    const follow = (p) => {
      "worklet";
      const r = regionOf(p);
      if (r !== lastRegion.get()) {
        lastRegion.set(r);
        scheduleOnRN(toJS, "tick");
      }
      const v = toValue(p);
      if (v !== lastValue.get()) {
        lastValue.set(v);
        scheduleOnRN(toJS, "live", v, r);
      }
    };
    const raise = () => {
      "worklet";
      if (liftTo > 1) lift.set(withTiming(1, { duration: 110 }));
    };
    const lower = () => {
      "worklet";
      if (liftTo > 1) lift.set(settle ? withSpring(0, settle) : withTiming(0, { duration: 140 }));
    };
    // Activates after 3 px, before the drawer's left-edge swipe (5 px), so a
    // drag that starts near 0 moves the knob instead of opening the drawer.
    const pan = Gesture.Pan()
      .activeOffsetX([-3, 3])
      .failOffsetY([-12, 12])
      .onBegin(() => {
        "worklet";
        raise();
      })
      .onStart((e) => {
        "worklet";
        scheduleOnRN(toJS, "begin");
        dragging.set(1);
        engaged.set(animOn ? withTiming(1, { duration: 160 }) : 1);
        const p = posFromX(e.x);
        pos.set(p);
        follow(p);
      })
      .onUpdate((e) => {
        "worklet";
        const p = posFromX(e.x);
        pos.set(p);
        follow(p);
      })
      .onEnd((e, success) => {
        "worklet";
        if (success) scheduleOnRN(toJS, "commit", pos.get());
        else scheduleOnRN(toJS, "revert");
      })
      .onFinalize(() => {
        "worklet";
        lower();
        if (dragging.get() === 1) {
          dragging.set(0);
          lastValue.set(-1);
          scheduleOnRN(toJS, "end");
        }
      });
    // Tap anywhere on the track: the knob jumps there and it saves.
    const tap = Gesture.Tap()
      .maxDistance(12)
      .maxDuration(1500)
      .onBegin(() => {
        "worklet";
        raise();
      })
      .onEnd((e, success) => {
        "worklet";
        if (!success) return;
        const p = toValue(posFromX(e.x)) / 100;
        lastRegion.set(regionOf(p));
        engaged.set(animOn ? withTiming(1, { duration: 160 }) : 1);
        pos.set(settle ? withSpring(p, settle) : calm ? withTiming(p, { duration: calm, easing: calmEase }) : p);
        scheduleOnRN(toJS, "commit", p);
      })
      .onFinalize(() => {
        "worklet";
        lower();
      });
    return Gesture.Race(pan, tap);
  }, [toJS, settle, calm, liftTo, animOn, pos, engaged, width, lift, dragging, lastRegion, lastValue]);

  const knobStyle = useAnimatedStyle(() => ({
    transform: [{ translateX: pos.get() * Math.max(0, width.get() - KNOB) }, { scale: 1 + (liftTo - 1) * lift.get() }],
  }));
  const bubbleStyle = useAnimatedStyle(() => {
    const W = width.get();
    const bw = bubbleW.get();
    const cx = INSET + pos.get() * Math.max(0, W - KNOB);
    const x = Math.min(Math.max(0, cx - bw / 2), Math.max(0, W - bw));
    return { opacity: bw > 0 ? 1 : 0, transform: [{ translateX: x }] };
  });

  const shown = live || stepped || (committed != null ? { v: toValue(committed), r: regionOf(committed) } : null);
  const region = shown ? STATE_REGIONS[shown.r] : null;
  const tint = region ? stateTint(palette, region.id) : palette.outline;
  const moving = live || stepped;
  const a11yText = region ? `${region.word}, ${shown.v}` : "Not checked in today";
  const a11yNow = shown ? shown.v : 50;

  const onA11yAction = (e) => {
    const name = e.nativeEvent.actionName;
    if (name === "increment") stepBy(LEVEL_STEP);
    else if (name === "decrement") stepBy(-LEVEL_STEP);
    // A double tap is not a tap on the track: say where it is, save nothing.
    else if (name === "activate") announce(`${a11yText}. Swipe up or down to change.`);
  };
  const onKeyDown = (e) => {
    const key = e.key ?? e.nativeEvent?.key;
    let next = null;
    if (key in KEY_STEPS) next = (valueRef.current ?? 50) + KEY_STEPS[key];
    else if (key === "Home") next = 0;
    else if (key === "End") next = 100;
    if (next == null) return;
    if (e.preventDefault) e.preventDefault();
    setFocusRing(true);
    stepTo(next);
  };
  const webProps =
    Platform.OS === "web"
      ? {
          focusable: true,
          "aria-valuemin": 0,
          "aria-valuemax": 100,
          "aria-valuenow": a11yNow,
          "aria-valuetext": a11yText,
          "aria-describedby": hintId,
          onKeyDown,
          onFocus: (e) => {
            let visible = true;
            try {
              const t = e?.nativeEvent?.target;
              if (t && typeof t.matches === "function") visible = t.matches(":focus-visible");
            } catch (err) {
              visible = true;
            }
            setFocusRing(visible);
          },
          onBlur: () => {
            setFocusRing(false);
            flushSteps();
          },
        }
      : null;

  const span = Math.max(0, w - KNOB);
  const bandH = 8;
  const gap = 3;
  const bandTop = LINE_Y - bandH / 2;

  return (
    <View style={style}>
      <GestureDetector gesture={gesture} touchAction="pan-y" userSelect="none">
        <Animated.View
          onLayout={(e) => {
            const lw = e.nativeEvent.layout.width;
            width.set(lw);
            setW(lw);
          }}
          accessible
          accessibilityRole="adjustable"
          accessibilityLabel={label}
          accessibilityHint={HINT}
          // Words only on native: with a range too, Android adds "50 percent"
          // (also before any check-in) and says the number twice.
          accessibilityValue={{ text: a11yText }}
          accessibilityActions={A11Y_ACTIONS}
          onAccessibilityAction={onA11yAction}
          {...webProps}
          style={[{ height: HEIGHT }, Platform.OS === "web" ? { cursor: "pointer", outlineStyle: "none" } : null]}
        >
          {focusRing ? (
            <View pointerEvents="none" style={{ position: "absolute", left: -4, right: -4, top: 0, bottom: 0, borderRadius: 16, borderWidth: 2, borderColor: palette.accentText }} />
          ) : null}
          {w > 0
            ? STATE_REGIONS.map((r, i) => {
                const x0 = INSET + EDGES[i] * span + (i ? gap / 2 : 0);
                const x1 = INSET + EDGES[i + 1] * span - (i < 2 ? gap / 2 : 0);
                return <Band key={r.id} index={i} left={x0} width={Math.max(0, x1 - x0)} top={bandTop} height={bandH} radius={bandH / 2} color={stateTint(palette, r.id)} pos={pos} engaged={engaged} instant={!animOn} />;
              })
            : null}
          {/* 1 px rule under the track: its full extent stays ≥ 3:1 whatever the
              regions' fill (WCAG 1.4.11). */}
          {w > 0 ? <View pointerEvents="none" style={{ position: "absolute", left: INSET, top: bandTop + bandH + 3, width: span, height: 1, backgroundColor: palette.outline }} /> : null}
          <Animated.View pointerEvents="none" onLayout={(e) => bubbleW.set(e.nativeEvent.layout.width)} style={[{ position: "absolute", left: 0, top: BUBBLE_TOP }, bubbleStyle]}>
            {moving && region ? (
              <Text numberOfLines={1} style={{ paddingHorizontal: 10, paddingVertical: 3, borderRadius: 12, overflow: "hidden", backgroundColor: palette.surfaceHighest, color: palette.onSurface, fontFamily: palette.fonts.bodySemi, fontSize: 14, lineHeight: 20 }}>
                {region.word}
              </Text>
            ) : null}
          </Animated.View>
          <Animated.View pointerEvents="none" style={[{ position: "absolute", left: 0, top: LINE_Y - KNOB / 2, width: KNOB, height: KNOB }, knobStyle]}>
            <Knob region={region} tint={tint} />
          </Animated.View>
        </Animated.View>
      </GestureDetector>
      {/* The web drops accessibilityHint: the same words as a description. */}
      {Platform.OS === "web" ? (
        <Text id={hintId} style={{ display: "none" }}>
          {HINT}
        </Text>
      ) : null}
    </View>
  );
}
