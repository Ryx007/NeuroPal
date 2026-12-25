import { memo, useMemo } from "react";
import { StyleSheet, Text, View } from "react-native";
import Svg, { Circle, ClipPath, Defs, G, Polyline, Rect } from "react-native-svg";

import { usePalette } from "../theme/ThemeProvider";
import { COVER_ART_HEIGHT, COVER_HEIGHT, COVER_WIDTH, coverFor } from "../theme/tokens";
import { coverTitle } from "./coverTitle";
import { withAlpha } from "./primitives";

// The cover of a document that has none of its own: its title on a coloured
// jacket under an interference pattern, all of it following from the title, so
// the same document looks the same everywhere (docs/DESIGN.md, "Covers").
//
//   <Cover title={doc.title} author={doc.subtitle} width={96} />
//
// `picture` (an <Image/>) goes in its place where the server has a cover. Always
// decorative: the row or card it stands in says the title.
export const Cover = memo(function Cover({ title, author, width, picture = null, style }) {
  const palette = usePalette();
  const art = useMemo(() => coverFor(title), [title]);
  const words = useMemo(() => coverTitle(title, Boolean(author)), [title, author]);
  const height = Math.round((width * COVER_HEIGHT) / COVER_WIDTH);
  const k = width / COVER_WIDTH;
  const small = width < 90; // too narrow for words anyone could read
  const clip = `np-cover-${art.jacket}-${width}`;

  return (
    <View
      accessible={false}
      importantForAccessibility="no-hide-descendants"
      accessibilityElementsHidden
      aria-hidden
      style={[{ width, height, borderRadius: 6, overflow: "hidden", backgroundColor: art.background, borderWidth: palette.dark ? 0 : StyleSheet.hairlineWidth, borderColor: withAlpha("#000000", 0.25) }, style]}
    >
      {picture || (
        <>
          <Svg width={width} height={height} viewBox={`0 0 ${COVER_WIDTH} ${COVER_HEIGHT}`} style={StyleSheet.absoluteFill}>
            <Defs>
              <ClipPath id={clip}>
                <Rect x={0} y={0} width={COVER_WIDTH} height={small ? COVER_HEIGHT : COVER_ART_HEIGHT} />
              </ClipPath>
            </Defs>
            <G clipPath={`url(#${clip})`} stroke={art.ink} strokeOpacity={0.55} fill="none">
              {art.circles.map(([cx, cy, r, w], i) => (
                <Circle key={`c${i}`} cx={cx} cy={cy} r={r} strokeWidth={w} />
              ))}
              {art.lines.map((l, i) => (
                <Polyline key={`l${i}`} points={l.points.join(" ")} strokeWidth={l.width} />
              ))}
            </G>
          </Svg>
          {small ? null : (
            <View style={{ position: "absolute", left: 14 * k, right: 14 * k, top: (COVER_ART_HEIGHT + 12) * k, bottom: 12 * k, justifyContent: "space-between" }}>
              <Text allowFontScaling={false} numberOfLines={words.lines} style={{ color: art.ink, fontFamily: palette.fonts.displaySemi, fontSize: words.size * k, lineHeight: words.size * 1.2 * k }}>
                {words.text}
              </Text>
              {author ? (
                <Text allowFontScaling={false} numberOfLines={1} style={{ color: art.ink, fontFamily: palette.fonts.body, fontSize: 13 * k, lineHeight: 17 * k }}>
                  {author}
                </Text>
              ) : null}
            </View>
          )}
        </>
      )}
    </View>
  );
});
