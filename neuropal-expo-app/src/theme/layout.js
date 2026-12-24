import { useWindowDimensions } from "react-native";

// Widths by the window (docs/DESIGN.md, "Measures"): a phone has one column and
// a bar below, a tablet a rail with two columns where there is something for
// both, a desktop a sidebar. A phone lying down keeps its bars slim.

export const BAR = 64;
export const BAR_SLIM = 52;
export const RAIL = 80;
export const SIDEBAR = 224;

export function useLayout() {
  const { width, height, fontScale } = useWindowDimensions();
  const phone = width < 700;
  const desktop = width >= 1100;
  const short = height < 480;
  return {
    width,
    height,
    phone,
    desktop,
    short,
    // big letters (Android's font size, up to 200 %): rows become columns
    big: fontScale >= 1.35,
    edge: phone ? 20 : 32,
    side: phone ? 0 : desktop ? SIDEBAR : RAIL, // what the rail takes from the width
    bar: phone ? (short ? BAR_SLIM : BAR) : 0,
  };
}
