import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { Pressable, TextInput, View } from "react-native";
import { Gesture, GestureDetector, PointerType } from "react-native-gesture-handler";
import { useSharedValue } from "react-native-reanimated";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { scheduleOnRN, scheduleOnUI } from "react-native-worklets";
import { useDispatch } from "react-redux";

import { announce } from "../../services/announce";
import { flushNotes } from "../../services/notesSync";
import { removeNote, saveNote } from "../../store/slices/notesSlice";
import { useLayout } from "../../theme/layout";
import { usePalette } from "../../theme/ThemeProvider";
import { boxWidth, isEmpty, pageOf, reachOf, touches } from "../../utils/ink";
import { openCalm } from "../calm/calm";
import { KeyboardSafeScrollView } from "../KeyboardSafeScrollView";
import { IconButton, T, withAlpha } from "../primitives";
import { InkTiles, LiveInk, TILE } from "./Ink";
import { NoteMenu } from "./NoteMenu";
import { NoteTools, penColors } from "./NoteTools";
import { Grip, TextBox } from "./TextBox";

// One page for typing and writing by hand. The note in the store is what you
// see: every finished stroke and every letter goes there at once, the file and
// the server follow on their own (store/persist.js, services/notesSync.js).
//
// Who draws: a pen (the S Pen) always, whatever tool is chosen, but in the text
// that is being written it sets the cursor. A finger draws with a pen tool only
// until a pen has been seen on this phone; from then on it scrolls, so a resting
// hand leaves no marks. Two fingers always scroll. The mouse draws with a pen
// tool.

const UNDO_STEPS = 60;
const ERASER = 14;
const NUDGE = 24;
const PROBLEMS = {
  "too-big": "This note is too big for your server. It stays on this phone. A second note goes there again.",
  refused: "Your server didn’t take this note. It stays on this phone.",
};

let penSeen = false; // for as long as the app runs

export function NoteEditor({ note, onBack }) {
  const palette = usePalette();
  const dispatch = useDispatch();
  const insets = useSafeAreaInsets();
  const { width: windowW, height: windowH, phone, short, edge } = useLayout();
  const page = useMemo(() => pageOf(note), [note]);

  const [tool, setTool] = useState("type"); // type | pen | highlighter | eraser
  const [color, setColor] = useState("ink");
  const [own, setOwn] = useState("#4fc3f7");
  const [width, setWidth] = useState(4);
  const [penIsHere, setPenIsHere] = useState(penSeen);
  const [boxId, setBoxId] = useState(null); // the text box in hand
  const [writing, setWriting] = useState(false); // … with the keyboard
  const [shift, setShift] = useState(null); // while it is moved
  const [heights, setHeights] = useState({});
  const [past, setPast] = useState([]);
  const [future, setFuture] = useState([]);
  const [area, setArea] = useState({ width: windowW, height: windowH });
  const [shown, setShown] = useState([0, 2]); // the tiles near the window
  const [all, setAll] = useState(false); // every tile, for a picture of the page
  const [menu, setMenu] = useState(false);
  const pageRef = useRef(null);
  const list = useRef(null);
  const scrollY = useRef(0);

  // The page is as wide as the phone is upright, or as what is written on it;
  // the window shows it whole, up to half as big again.
  const reach = reachOf(page, heights);
  const pageW = Math.max(Math.min(windowW, windowH, 720), reach.right);
  const scale = Math.min(1.5, area.width / pageW);
  const left = Math.max(0, (area.width - pageW * scale) / 2);
  const pageH = Math.max(area.height / scale, reach.bottom + (area.height / scale) * 0.75);

  // ---- changing the note ---------------------------------------------------
  const latest = useRef(null);
  latest.current = { note, page };
  const put = useCallback(
    (part) => {
      const { note: n, page: p } = latest.current;
      latest.current = { note: n, page: { ...p, ...part } }; // the next stroke may come before the next picture
      dispatch(saveNote({ id: n.id, ...p, ...part }));
    },
    [dispatch]
  );
  const change = useCallback(
    (part) => {
      const before = latest.current.page;
      setPast((p) => [...p.slice(1 - UNDO_STEPS), before]);
      setFuture([]);
      put(part);
    },
    [put]
  );
  const step = (from, setFrom, setTo) => {
    if (!from.length) return;
    setFrom(from.slice(0, -1));
    setTo((t) => [...t, page]);
    setWriting(false);
    put(from.at(-1));
  };

  // Leaving: a page with nothing on it isn't kept, anything else goes out now.
  useEffect(
    () => () => {
      const { note: left_ } = latest.current;
      if (isEmpty(left_)) dispatch(removeNote(left_.id));
      flushNotes();
    },
    [dispatch]
  );

  // ---- by hand -------------------------------------------------------------
  const colors = penColors(palette, own);
  const chosen = colors.find((c) => c.id === color) || colors[0];
  const pen = tool === "highlighter" ? { color: withAlpha(chosen.color, 0.4), width: width * 3.5 } : { color: chosen.color, width };

  const uiTool = useSharedValue(tool);
  const uiPenSeen = useSharedValue(penSeen);
  const live = useSharedValue(""); // the path under the pen
  const body = useSharedValue(""); // … without its last bit
  const swell = useSharedValue(1); // pressure: 1 = the chosen thickness
  const hand = useSharedValue(null); // the pointer that draws: { id, pen, x, y, on }
  const points = useSharedValue([]);
  const pressure = useSharedValue([0, 0]);
  const count = useSharedValue(0);
  const uiScroll = useSharedValue(0);
  const field = useSharedValue(null); // the text being written, on the page: [left, top, right, bottom]
  useEffect(() => uiTool.set(tool), [tool, uiTool]);

  // The finished stroke stands on the page: the live one can go, unless the next
  // has begun already.
  const settled = useRef(0);
  const drawnAt = useRef(0);
  useLayoutEffect(() => {
    if (!settled.current) return;
    const last = settled.current;
    settled.current = 0;
    requestAnimationFrame(() =>
      scheduleOnUI((n) => {
        "worklet";
        if (count.get() === n && !hand.get()) live.set("");
      }, last)
    );
  }, [page.strokes, count, hand, live]);

  const finish = (drawn, thick, n) => {
    const round = (v) => Math.round(v * 4) / 4;
    const points_ = drawn.map(([x, y]) => [round(Math.max(0, Math.min((x - left) / scale, pageW))), round(Math.max(0, (y + scrollY.current) / scale))]);
    const stroke = { points: points_, color: pen.color, width: round(pen.width * thick) };
    settled.current = n;
    drawnAt.current = Date.now();
    change({ strokes: [...latest.current.page.strokes, stroke] });
  };
  const erasing = useRef(false);
  const erase = (x, y) => {
    const { strokes } = latest.current.page;
    const kept = strokes.filter((s) => !touches(s, (x - left) / scale, (y + scrollY.current) / scale, ERASER / scale));
    if (kept.length === strokes.length) return;
    // One pass of the eraser is one step back.
    if (erasing.current) put({ strokes: kept });
    else change({ strokes: kept });
    erasing.current = true;
  };
  const lifted = () => {
    erasing.current = false;
  };
  const sawPen = () => {
    penSeen = true;
    setPenIsHere(true);
  };
  // The gesture is made once; it calls whatever these are now.
  const calls = useRef({});
  calls.current = { finish, erase, lifted, sawPen };
  const call = useCallback((name, ...args) => calls.current[name](...args), []);

  const draw = useMemo(() => {
    const start = (x, y) => {
      "worklet";
      count.set(count.get() + 1);
      points.set([[x, y]]);
      pressure.set([0, 0]);
      swell.set(1);
      if (uiTool.get() === "eraser") {
        scheduleOnRN(call, "erase", x, y);
        return;
      }
      // Strokes that aren't on the page yet stay in the picture.
      body.set(`${live.get()} M ${x} ${y}`);
      live.set(`${body.get()} L ${x + 0.1} ${y + 0.1}`);
    };
    return Gesture.Pan()
      .manualActivation(true)
      .onTouchesDown((e, state) => {
        "worklet";
        if (hand.get()?.on) return; // a palm beside the pen
        const byPen = e.pointerType === PointerType.STYLUS;
        if (byPen && !uiPenSeen.get()) {
          uiPenSeen.set(true);
          scheduleOnRN(call, "sawPen");
        }
        const typing = uiTool.get() === "type";
        const touch = e.changedTouches[0];
        const f = field.get();
        const inText = Boolean(f && touch && touch.x >= f[0] && touch.x <= f[2] && touch.y + uiScroll.get() >= f[1] && touch.y + uiScroll.get() <= f[3]);
        const may = !inText && (byPen || (!typing && (e.pointerType === PointerType.MOUSE || !uiPenSeen.get())));
        if (!may || !touch || (!byPen && e.numberOfTouches > 1)) {
          hand.set(null);
          state.fail();
          return;
        }
        const now = byPen || e.pointerType === PointerType.MOUSE;
        hand.set({ id: touch.id, pen: byPen, x: touch.x, y: touch.y, on: now });
        if (now) {
          state.activate();
          start(touch.x, touch.y);
        } else state.begin();
      })
      .onTouchesMove((e, state) => {
        "worklet";
        const h = hand.get();
        const touch = h && e.changedTouches.find((t) => t.id === h.id);
        if (!touch) return;
        if (!h.on) {
          // A finger draws once it moves; a second one before that scrolls.
          if (Math.abs(touch.x - h.x) + Math.abs(touch.y - h.y) < 3) return;
          hand.set({ ...h, on: true });
          state.activate();
          start(h.x, h.y);
        }
        const before = points.get();
        const [px, py] = before[before.length - 1];
        if (Math.abs(touch.x - px) + Math.abs(touch.y - py) < 1) return;
        points.set([...before, [touch.x, touch.y]]);
        if (uiTool.get() === "eraser") {
          scheduleOnRN(call, "erase", touch.x, touch.y);
          return;
        }
        if (before.length > 1) body.set(`${body.get()} Q ${px} ${py} ${(px + touch.x) / 2} ${(py + touch.y) / 2}`);
        live.set(`${body.get()} L ${touch.x} ${touch.y}`);
      })
      .onTouchesUp((e, state) => {
        "worklet";
        const h = hand.get();
        if (!h || !e.changedTouches.some((t) => t.id === h.id)) return;
        if (!h.on) {
          hand.set({ ...h, on: true }); // a dot
          state.activate();
          start(h.x, h.y);
        }
        state.end();
      })
      .onUpdate((e) => {
        "worklet";
        const force = e.stylusData?.pressure;
        if (!force) return;
        const [sum, n] = pressure.get();
        pressure.set([sum + force, n + 1]);
        swell.set(Math.max(0.4, 0.55 + (0.9 * (sum + force)) / (n + 1)));
      })
      .onFinalize((_, ended) => {
        "worklet";
        const h = hand.get();
        hand.set(null);
        if (!h?.on) return;
        if (uiTool.get() === "eraser") {
          scheduleOnRN(call, "lifted");
          return;
        }
        // Android takes a finger's touch back when the pen comes: that was the palm.
        if (ended || h.pen) scheduleOnRN(call, "finish", points.get(), swell.get(), count.get());
        else live.set("");
      });
  }, [call, body, count, field, hand, live, points, pressure, swell, uiPenSeen, uiScroll, uiTool]);

  // ---- typed ---------------------------------------------------------------
  const box = page.blocks.find((b) => b.id === boxId) || null;
  useEffect(() => {
    field.set(writing && box ? [left + box.x * scale, box.y * scale, left + (box.x + boxWidth(box, pageW)) * scale, (box.y + (heights[box.id] || 48)) * scale] : null);
  }, [writing, box, heights, left, scale, pageW, field]);
  const begun = useRef(false); // the first letter of a turn at the keyboard is one step back

  const letGo = () => {
    setWriting(false);
    setBoxId(null);
    if (box && !box.content.trim()) put({ blocks: page.blocks.filter((b) => b.id !== box.id) });
  };
  const take = (id) => {
    if (id === boxId && writing) return;
    if (box && box.id !== id) letGo();
    begun.current = false;
    setBoxId(id);
    setWriting(true);
  };
  const addBox = (x, y) => {
    const id = `b-${Date.now().toString(36)}`;
    begun.current = true;
    change({ blocks: [...page.blocks, { id, type: "text", x: Math.round(Math.max(8, Math.min(x, pageW - 180))), y: Math.round(Math.max(0, y)), w: -1, content: "" }] });
    setBoxId(id);
    setWriting(true);
  };
  const tapPage = ({ nativeEvent: e }) => {
    // A browser sends a click after the pen, too.
    if (Date.now() - drawnAt.current < 400) return undefined;
    if (box) return letGo();
    if (tool !== "type") return undefined;
    // react-native-web's press has the browser's names for the place.
    const x = Number.isFinite(e.locationX) ? e.locationX : e.offsetX;
    const y = Number.isFinite(e.locationY) ? e.locationY : e.offsetY;
    return Number.isFinite(x) && Number.isFinite(y) ? addBox(x / scale - 8, y / scale - 12) : addBelow();
  };
  const addBelow = () => {
    addBox(16, reach.bottom ? reach.bottom + 24 : 16);
    requestAnimationFrame(() => list.current?.scrollTo?.({ y: Math.max(0, (reach.bottom - 80) * scale), animated: false }));
  };
  const write = (id, content) => {
    const blocks = page.blocks.map((b) => (b.id === id ? { ...b, content } : b));
    if (begun.current) put({ blocks });
    else change({ blocks });
    begun.current = true;
  };
  const moveBox = (dx, dy) => {
    setShift(null);
    if (!box || (!dx && !dy)) return;
    change({ blocks: page.blocks.map((b) => (b.id === box.id ? { ...b, x: Math.round(Math.max(0, Math.min(b.x + dx, pageW - 120))), y: Math.round(Math.max(0, b.y + dy)) } : b)) });
  };
  const removeBox = () => {
    change({ blocks: page.blocks.filter((b) => b.id !== box.id) });
    setBoxId(null);
    setWriting(false);
    announce("Text deleted. Undo brings it back.");
  };
  const pick = (next) => {
    if (box) letGo();
    setTool(next);
  };

  const onScroll = ({ nativeEvent: { contentOffset, layoutMeasurement } }) => {
    scrollY.current = contentOffset.y;
    uiScroll.set(contentOffset.y);
    const tile = TILE * scale;
    const from = Math.floor(contentOffset.y / tile) - 1;
    const to = Math.floor((contentOffset.y + layoutMeasurement.height) / tile) + 1;
    setShown((s) => (s[0] === from && s[1] === to ? s : [from, to]));
  };

  const at = (b) => ({ x: (b.x + (b.id === boxId && shift ? shift.x : 0)) * scale, y: (b.y + (b.id === boxId && shift ? shift.y : 0)) * scale });
  const tools = (
    <NoteTools
      beside={!phone}
      tool={tool}
      onTool={pick}
      colors={colors}
      color={color}
      onColor={setColor}
      own={own}
      onOwn={(hex) => {
        setOwn(hex);
        setColor("own");
      }}
      width={width}
      onWidth={setWidth}
      onUndo={past.length ? () => step(past, setPast, setFuture) : null}
      onRedo={future.length ? () => step(future, setFuture, setPast) : null}
      box={Boolean(box)}
      onAddText={addBelow}
      onMove={(x, y) => moveBox(x * NUDGE, y * NUDGE)}
      onDeleteText={removeBox}
    />
  );

  return (
    <View style={{ flex: 1, backgroundColor: palette.surface, paddingTop: insets.top, paddingBottom: insets.bottom, paddingLeft: insets.left, paddingRight: insets.right }}>
      <View style={{ flexDirection: "row", alignItems: "center", minHeight: short ? 48 : 56, paddingHorizontal: 4 }}>
        <IconButton icon="arrow-back" label="Back" onPress={onBack} />
        <TextInput
          value={note.title}
          onChangeText={(title) => put({ title })}
          maxLength={200}
          placeholder="Untitled note"
          placeholderTextColor={palette.onSurfaceVariant}
          accessibilityLabel="Title"
          style={{ flex: 1, minWidth: 0, minHeight: 48, paddingHorizontal: 4, paddingVertical: 8, color: palette.onSurface, fontFamily: palette.fonts.displaySemi, fontSize: 18 }}
        />
        <IconButton icon="more-vert" label="More: share, export, delete" onPress={() => setMenu(true)} />
        <IconButton icon="spa" label="Calm: open the calming steps" color={palette.calm} onPress={() => openCalm()} />
      </View>
      {note.problem ? (
        <T as="note" tone="error" accessibilityLiveRegion="polite" style={{ paddingHorizontal: edge, paddingBottom: 8 }}>
          {PROBLEMS[note.problem]}
        </T>
      ) : null}

      <View style={{ flex: 1, flexDirection: phone ? "column" : "row-reverse" }}>
        <GestureDetector gesture={draw} touchAction={tool === "type" || penIsHere ? "pan-y" : "none"}>
          <View collapsable={false} onLayout={(e) => setArea({ width: e.nativeEvent.layout.width, height: e.nativeEvent.layout.height })} style={{ flex: 1, overflow: "hidden", backgroundColor: palette.surface }}>
            <KeyboardSafeScrollView ref={list} style={{ flex: 1 }} onScroll={onScroll} scrollEventThrottle={16}>
              <View ref={pageRef} collapsable={false} style={{ width: pageW * scale, height: pageH * scale, marginLeft: left, backgroundColor: palette.surfaceLowest }}>
                <Pressable onPress={tapPage} tabIndex={tool === "type" ? 0 : -1} accessibilityRole={tool === "type" ? "button" : "image"} accessibilityLabel={page.strokes.length ? "The page, with handwriting" : "The page"} accessibilityHint={tool === "type" ? "Adds text" : undefined} style={{ position: "absolute", top: 0, left: 0, right: 0, bottom: 0 }} />
                <InkTiles strokes={page.strokes} from={all ? 0 : shown[0]} to={all ? Infinity : shown[1]} width={pageW} scale={scale} />
                {!page.strokes.length && !page.blocks.length ? (
                  <T as="body" tone="dim" pointerEvents="none" style={{ margin: 20 }}>
                    {tool === "type" ? "Tap anywhere to type. A pen writes at any time." : "Write or draw here."}
                  </T>
                ) : null}
                {page.blocks.map((b) => (
                  <TextBox
                    key={b.id}
                    block={b}
                    scale={scale}
                    style={{ left: at(b).x, top: at(b).y, width: boxWidth(b, pageW) * scale }}
                    inert={tool !== "type"}
                    held={b.id === boxId}
                    writing={writing && b.id === boxId}
                    onTake={() => take(b.id)}
                    onWrite={(text) => write(b.id, text)}
                    onHeight={(h) => setHeights((all_) => (Math.abs((all_[b.id] || 0) - h / scale) < 1 ? all_ : { ...all_, [b.id]: h / scale }))}
                  />
                ))}
                {box ? <Grip draw={draw} left={at(box).x} top={at(box).y} below={at(box).y + (heights[box.id] || 48) * scale} onMove={(x, y) => setShift({ x: x / scale, y: y / scale })} onDone={(x, y) => moveBox(x / scale, y / scale)} /> : null}
              </View>
            </KeyboardSafeScrollView>
            <LiveInk path={live} swell={swell} color={pen.color} width={pen.width * scale} />
          </View>
        </GestureDetector>
        {tools}
      </View>
      <NoteMenu open={menu} onClose={() => setMenu(false)} note={note} page={page} width={pageW} height={Math.max(pageW * 1.3, reach.bottom + 40)} pageRef={pageRef} onWhole={setAll} onDeleted={onBack} />
    </View>
  );
}
