import { useCallback, useEffect, useRef, useState } from "react";
import { Image, StyleSheet, View } from "react-native";
import { Gesture, GestureDetector } from "react-native-gesture-handler";
import Animated, { useAnimatedStyle, useSharedValue, withTiming } from "react-native-reanimated";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { scheduleOnRN } from "react-native-worklets";

import { usePalette, useTheme } from "../../theme/ThemeProvider";
import { Button, IconButton, T, withAlpha } from "../primitives";
import { useReader, useReading } from "./useReader";

// The document's own pages, as pictures: one at a time, swiped like the text,
// with pinch, double tap and buttons to look closer. Only the page in view and
// its neighbours exist: every picture costs the server a rendering. Looking at
// them never moves the reading place.

const CLOSEST = 5;

export function OriginalPages({ top }) {
  const n = useReading((s) => s.original);
  return n === null ? null : <Pages n={n} top={top} />;
}

function Pages({ n, top }) {
  const r = useReader();
  const palette = usePalette();
  const insets = useSafeAreaInsets();
  const { motionLevel } = useTheme();
  const still = motionLevel === "Still";
  const total = r.originals;
  const [box, setBox] = useState({ width: 0, height: 0 });
  const [closer, setCloser] = useState(1); // what the buttons know
  const scale = useSharedValue(1);
  const x = useSharedValue(0);
  const y = useSharedValue(0);
  const from = useSharedValue({ scale: 1, x: 0, y: 0 });
  const pull = useSharedValue(0);

  const reset = useCallback(() => {
    scale.set(1);
    x.set(0);
    y.set(0);
    pull.set(0);
    setCloser(1);
  }, [scale, x, y, pull]);
  useEffect(reset, [n, reset]);

  // Zoom around a point (from the middle): what is under the finger stays there.
  const zoom = (to, px = 0, py = 0) => {
    "worklet";
    const next = Math.min(CLOSEST, Math.max(1, to));
    const k = next / scale.get();
    const reach = (size) => (size * (next - 1)) / 2;
    const hold = (v, most) => Math.min(most, Math.max(-most, v));
    x.set(hold(px - (px - x.get()) * k, reach(box.width)));
    y.set(hold(py - (py - y.get()) * k, reach(box.height)));
    scale.set(next);
  };
  const press = (to) => {
    zoom(to);
    setCloser(Math.min(CLOSEST, Math.max(1, to)));
  };
  const turn = (dir) => r.showOriginal(n + dir);

  const pinch = Gesture.Pinch()
    .onStart(() => from.set({ scale: scale.get(), x: x.get(), y: y.get() }))
    .onUpdate((e) => zoom(from.get().scale * e.scale, e.focalX - box.width / 2, e.focalY - box.height / 2))
    .onEnd(() => scheduleOnRN(setCloser, scale.get()));
  const pan = Gesture.Pan()
    .minDistance(8)
    .maxPointers(1)
    .onStart(() => from.set({ scale: scale.get(), x: x.get(), y: y.get() }))
    .onUpdate((e) => {
      if (scale.get() <= 1) {
        const edge = (n <= 1 && e.translationX > 0) || (n >= total && e.translationX < 0);
        pull.set(edge ? e.translationX / 4 : e.translationX);
        return;
      }
      const most = (size) => (size * (scale.get() - 1)) / 2;
      x.set(Math.min(most(box.width), Math.max(-most(box.width), from.get().x + e.translationX)));
      y.set(Math.min(most(box.height), Math.max(-most(box.height), from.get().y + e.translationY)));
    })
    .onEnd((e) => {
      if (scale.get() > 1) return;
      const dir = e.translationX < 0 ? 1 : -1;
      const there = n + dir >= 1 && n + dir <= total;
      if (there && (Math.abs(e.translationX) > box.width * 0.2 || Math.abs(e.velocityX) > 600)) {
        if (still) scheduleOnRN(turn, dir);
        else pull.set(withTiming(-dir * box.width, { duration: 180 }, (done) => done && scheduleOnRN(turn, dir)));
      } else pull.set(still ? 0 : withTiming(0, { duration: 160 }));
    });
  const twice = Gesture.Tap()
    .numberOfTaps(2)
    .onEnd((e) => {
      const to = scale.get() > 1 ? 1 : 2.5;
      zoom(to, e.x - box.width / 2, e.y - box.height / 2);
      scheduleOnRN(setCloser, to);
    });

  const strip = useAnimatedStyle(() => ({ transform: [{ translateX: pull.get() }] }));
  const near = useAnimatedStyle(() => ({ transform: [{ translateX: x.get() }, { translateY: y.get() }, { scale: scale.get() }] }));

  return (
    <View style={[StyleSheet.absoluteFill, { backgroundColor: palette.surfaceHigh, paddingTop: top }]}>
      <GestureDetector gesture={Gesture.Race(twice, Gesture.Simultaneous(pinch, pan))}>
        <View style={{ flex: 1, overflow: "hidden" }} onLayout={(e) => setBox({ width: e.nativeEvent.layout.width, height: e.nativeEvent.layout.height })}>
          {box.width ? (
            <Animated.View style={[{ flex: 1 }, strip]}>
              {[n - 1, n, n + 1]
                .filter((k) => k >= 1 && k <= total)
                .map((k) => (
                  <Animated.View key={k} aria-hidden={k !== n} importantForAccessibility={k === n ? "auto" : "no-hide-descendants"} style={[StyleSheet.absoluteFill, { left: (k - n) * box.width, width: box.width }, k === n ? near : null]}>
                    <Picture n={k} total={total} later={k !== n} />
                  </Animated.View>
                ))}
            </Animated.View>
          ) : null}
        </View>
      </GestureDetector>
      <View
        style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", justifyContent: "center", columnGap: 4, paddingHorizontal: 8, paddingTop: 4, paddingBottom: insets.bottom + 4, backgroundColor: palette.surfaceContainer, borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: withAlpha(palette.outline, 0.5) }}
      >
        <IconButton icon="chevron-left" label="Previous page" disabled={n <= 1} onPress={() => turn(-1)} />
        <T as="note" accessibilityLiveRegion="polite" style={{ minWidth: 96, textAlign: "center", color: palette.onSurface }}>{`Page ${n} of ${total}`}</T>
        <IconButton icon="chevron-right" label="Next page" disabled={n >= total} onPress={() => turn(1)} />
        <IconButton icon="zoom-out" label="Smaller" disabled={closer <= 1} onPress={() => press(closer / 1.5)} />
        <IconButton icon="zoom-in" label="Larger" disabled={closer >= CLOSEST} onPress={() => press(closer * 1.5)} />
        <BackToText n={n} />
        <IconButton icon="headphones" label="Listen from this page" onPress={() => r.listen()} />
      </View>
    </View>
  );
}

/** Back to the text where it was left; on another page, also a way to read on from there. */
function BackToText({ n }) {
  const r = useReader();
  const book = useReading((s) => s.book);
  const here = useReading((s) => s.position >= 0 && r.pageHere());
  if (!book) return null;
  return (
    <>
      {here !== n ? <Button kind="quiet" label={`Read from page ${n}`} onPress={() => r.readOriginal()} /> : null}
      <IconButton icon="notes" label="Flowing text" onPress={() => r.hideOriginal()} />
    </>
  );
}

const TRIES = 3;

function Picture({ n, total, later }) {
  const r = useReader();
  const [uri, setUri] = useState(null);
  const [failed, setFailed] = useState(false);
  const tries = useRef(0);
  const timer = useRef(null);

  const load = useCallback(
    (ms, fresh) => {
      clearTimeout(timer.current);
      timer.current = setTimeout(() => {
        r.originalUrl(n, fresh).then(
          // (another address each time, or the failure is remembered)
          (url) => setUri(tries.current ? `${url}${url.includes("?") ? "&" : "?"}try=${tries.current}` : url),
          () => setFailed(true)
        );
      }, ms);
    },
    [r, n]
  );
  useEffect(() => {
    // The page in view first, its neighbours when it has had a head start.
    load(later ? 400 : 0, false);
    return () => clearTimeout(timer.current);
  }, [load]); // eslint-disable-line react-hooks/exhaustive-deps

  const missed = () => {
    tries.current += 1;
    // Busy (503), or the ticket ran out: again in a moment, with a new one.
    if (tries.current <= TRIES) load(1200 * tries.current, true);
    else setFailed(true);
  };
  if (failed) {
    return (
      <View style={{ flex: 1, alignItems: "center", justifyContent: "center", gap: 12, padding: 24 }}>
        <T>This page couldn’t be loaded.</T>
        <Button
          kind="quiet"
          icon="refresh"
          label="Try again"
          onPress={() => {
            tries.current = 1;
            setFailed(false);
            load(0, true);
          }}
        />
      </View>
    );
  }
  return uri ? <Image source={{ uri }} onError={missed} resizeMode="contain" accessibilityLabel={`Page ${n} of ${total}, a picture`} style={{ flex: 1 }} /> : null;
}
