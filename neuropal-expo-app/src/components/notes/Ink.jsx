import { memo, useMemo } from "react";
import Animated, { useAnimatedProps } from "react-native-reanimated";
import Svg, { Path } from "react-native-svg";

import { usePalette } from "../../theme/ThemeProvider";
import { closeUp, colorOn, pathOf, tilesOf } from "../../utils/ink";

// Finished strokes are drawn in tiles of the page: Android keeps each drawing as
// one picture in memory, and a long page as a single one would be more than it
// allows. Only the tiles near the window exist, and a new stroke redraws only
// the tile it is in.

export const TILE = 800;
const ROUND = { strokeLinecap: "round", strokeLinejoin: "round", fill: "none" };

const Tile = memo(
  function Tile({ strokes, top, width, scale, paper, ink }) {
    return (
      <Svg pointerEvents="none" style={{ position: "absolute", left: 0, top: top * scale }} width={width * scale} height={TILE * scale} viewBox={`0 ${top} ${width} ${TILE}`}>
        {strokes.map((s, i) => (
          <Path key={i} d={pathOf(s)} stroke={colorOn(s.color, paper, ink)} strokeWidth={s.width} {...ROUND} />
        ))}
      </Svg>
    );
  },
  (a, b) => a.width === b.width && a.scale === b.scale && a.paper === b.paper && a.ink === b.ink && a.strokes.length === b.strokes.length && a.strokes.every((s, i) => s === b.strokes[i])
);

/** `from`…`to`: the tiles that are shown. */
export function InkTiles({ strokes, from, to, width, scale }) {
  const palette = usePalette();
  const tiles = useMemo(() => tilesOf(strokes, TILE), [strokes]);
  return [...tiles].filter(([i]) => i >= from && i <= to).map(([i, list]) => <Tile key={i} strokes={list} top={i * TILE} width={width} scale={scale} paper={palette.surfaceLowest} ink={palette.onSurface} />);
}

const LivePath = Animated.createAnimatedComponent(Path);

/** The stroke under the pen, over the window; it follows without React. */
export function LiveInk({ path, swell, color, width }) {
  const line = useAnimatedProps(() => ({ d: path.get(), strokeWidth: width * swell.get() }));
  return (
    <Svg pointerEvents="none" style={{ position: "absolute", top: 0, left: 0, right: 0, bottom: 0 }} width="100%" height="100%">
      <LivePath animatedProps={line} stroke={color} {...ROUND} />
    </Svg>
  );
}

/** A note's handwriting, small and in one colour, to find it again in the list. */
export const InkPreview = memo(function InkPreview({ page, size = 56 }) {
  const palette = usePalette();
  const some = page.strokes.slice(0, 150);
  const { left, top, side } = closeUp(some);
  return (
    <Svg width={size} height={size} viewBox={`${left} ${top} ${side} ${side}`} importantForAccessibility="no" aria-hidden style={{ backgroundColor: palette.surfaceLowest, borderRadius: palette.skin === "signal" ? 0 : 10, borderWidth: 1, borderColor: palette.outlineVariant }}>
      <Path d={some.map(pathOf).join(" ")} stroke={palette.onSurface} strokeWidth={side / 50} {...ROUND} />
    </Svg>
  );
});
