import { useIsFocused } from "@react-navigation/native";
import { useId } from "react";
import { StyleSheet, View } from "react-native";
import Svg, { Defs, Line, LinearGradient, Path, Pattern, Rect, Stop } from "react-native-svg";

import { useLayout } from "../../theme/layout";
import { usePalette, useTheme } from "../../theme/ThemeProvider";
import { withAlpha } from "../primitives";
import { SignalField } from "./SignalField";

// Signal's living field (Chladni figures, two-slit fringes) or its grid, in a
// strip of its own at the top of Home, never behind words. It rests while the
// person is overwhelmed and when motion is off.
// Classic has none.
const SPEED = { Still: 0, Calm: 0.35, Lively: 1, Wild: 1.9 };

export function FieldStrip({ calm = false }) {
  const focused = useIsFocused();
  const palette = usePalette();
  const { motionLevel } = useTheme();
  const { short } = useLayout();
  const id = useId().replace(/[^a-zA-Z0-9_-]/g, "");
  if (palette.skin !== "signal" || palette.field === "None") return null;
  const living = palette.field === "Chladni" || palette.field === "Interference";
  return (
    <View pointerEvents="none" importantForAccessibility="no-hide-descendants" aria-hidden style={{ height: short ? 40 : 88, marginBottom: 16, borderRadius: palette.shape.radiusMedium, overflow: "hidden", backgroundColor: palette.surfaceLowest }}>
      {/* Android takes the drawing surface away with the page and a new one comes
          back empty, so the field starts anew each time Home is in front. */}
      {living && focused ? <SignalField mode={palette.field} accent={palette.accentFill} background={palette.surfaceLowest} speed={calm ? 0 : SPEED[motionLevel] ?? 1} amplitude={palette.dark ? 0.62 : 0.42} /> : null}
      <Svg style={StyleSheet.absoluteFill} width="100%" height="100%">
        <Defs>
          <Pattern id={`grid-${id}`} width={23} height={23} patternUnits="userSpaceOnUse">
            <Line x1={0} y1={0.5} x2={23} y2={0.5} stroke={withAlpha(palette.grid, living ? palette.gridAlpha : palette.gridAlpha * 2.6)} strokeWidth={1} />
            <Line x1={0.5} y1={0} x2={0.5} y2={23} stroke={withAlpha(palette.grid, living ? palette.gridAlpha : palette.gridAlpha * 2.6)} strokeWidth={1} />
          </Pattern>
          <Pattern id={`scan-${id}`} width={4} height={3} patternUnits="userSpaceOnUse">
            <Rect x={0} y={0} width={4} height={1} fill="rgba(0,0,0,0.35)" />
          </Pattern>
          <LinearGradient id={`fade-${id}`} x1="0" y1="0" x2="0" y2="1">
            <Stop offset="0.6" stopColor={palette.surface} stopOpacity="0" />
            <Stop offset="1" stopColor={palette.surface} stopOpacity="0.5" />
          </LinearGradient>
        </Defs>
        <Rect width="100%" height="100%" fill={`url(#grid-${id})`} />
        {palette.texture === "Scanlines" ? <Rect width="100%" height="100%" fill={`url(#scan-${id})`} opacity={0.5} /> : null}
        <Rect width="100%" height="100%" fill={`url(#fade-${id})`} />
      </Svg>
    </View>
  );
}

/** The strip in a preview of a look: a few lines that stand for the field. */
export function FieldPicture({ height }) {
  const palette = usePalette();
  if (palette.skin !== "signal" || palette.field === "None") return null;
  const line = { stroke: palette.accentFill, strokeWidth: 1.2, fill: "none" };
  return (
    <Svg width="100%" height={height} viewBox="0 0 120 14" preserveAspectRatio="xMidYMid slice" style={{ borderRadius: 3, backgroundColor: palette.surfaceLowest }}>
      {palette.field === "Chladni" ? [0, 1, 2].map((i) => <Path key={i} {...line} d={`M ${i * 5 - 10} 7 q 10 -14 20 0 t 20 0 t 20 0 t 20 0 t 20 0 t 20 0 t 20 0`} opacity={1 - i * 0.25} />) : null}
      {palette.field === "Interference" ? Array.from({ length: 24 }, (_, i) => <Rect key={i} x={i * 5} width={5} height={14} fill={palette.accentFill} opacity={Math.cos(i * 0.9) ** 2 * Math.exp(-(((i - 11.5) / 8) ** 2))} />) : null}
      {palette.field === "Grid" ? Array.from({ length: 12 }, (_, i) => <Line key={i} x1={i * 11} x2={i * 11} y1={0} y2={14} stroke={palette.control} strokeWidth={0.8} />) : null}
    </Svg>
  );
}
