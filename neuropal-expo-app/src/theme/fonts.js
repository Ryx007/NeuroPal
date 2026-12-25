// The faces of each skin, by what they are for. Screens ask for palette.fonts.<role>
// (body, bodyMedium, bodySemi, bodyBold, displaySemi, mono) and never name a file.

const CLASSIC_FONTS = {
  displaySemi: "SpaceGrotesk_600SemiBold",
  body: "Inter_400Regular",
  bodyMedium: "Inter_500Medium",
  bodySemi: "Inter_600SemiBold",
  bodyBold: "Inter_700Bold",
  mono: "JetBrainsMono_400Regular",
};

// Signal's "Headings" setting. React Native can't set a variable font's width, so
// each is a cut of its own.
const SIGNAL_HEADINGS = { Wide: "Archivo_700Bold", Condensed: "ArchivoCondensed_800", Grotesk: "SpaceGrotesk_600SemiBold" };

export function fontsFor(skin, headings) {
  if (skin !== "signal") return CLASSIC_FONTS;
  return {
    displaySemi: SIGNAL_HEADINGS[headings] || SIGNAL_HEADINGS.Wide,
    body: "AtkinsonNext_400",
    bodyMedium: "AtkinsonNext_500",
    bodySemi: "AtkinsonNext_600",
    bodyBold: "AtkinsonNext_700",
    mono: "AtkinsonMono_400",
  };
}

// What App.js loads, one file per face: a font package's own entry would put every
// weight it has into the app.
export const FONT_ASSETS = {
  Inter_400Regular: require("@expo-google-fonts/inter/400Regular/Inter_400Regular.ttf"),
  Inter_500Medium: require("@expo-google-fonts/inter/500Medium/Inter_500Medium.ttf"),
  Inter_600SemiBold: require("@expo-google-fonts/inter/600SemiBold/Inter_600SemiBold.ttf"),
  Inter_700Bold: require("@expo-google-fonts/inter/700Bold/Inter_700Bold.ttf"),
  SpaceGrotesk_600SemiBold: require("@expo-google-fonts/space-grotesk/600SemiBold/SpaceGrotesk_600SemiBold.ttf"),
  JetBrainsMono_400Regular: require("@expo-google-fonts/jetbrains-mono/400Regular/JetBrainsMono_400Regular.ttf"),
  Archivo_700Bold: require("../../assets/fonts/Archivo-Bold.ttf"),
  ArchivoCondensed_800: require("../../assets/fonts/Archivo-Condensed-ExtraBold.ttf"),
  AtkinsonNext_400: require("../../assets/fonts/AtkinsonHyperlegibleNext-400.ttf"),
  AtkinsonNext_500: require("../../assets/fonts/AtkinsonHyperlegibleNext-500.ttf"),
  AtkinsonNext_600: require("../../assets/fonts/AtkinsonHyperlegibleNext-600.ttf"),
  AtkinsonNext_700: require("../../assets/fonts/AtkinsonHyperlegibleNext-700.ttf"),
  AtkinsonMono_400: require("../../assets/fonts/AtkinsonHyperlegibleMono-400.ttf"),
  // Faces in the reader's list of fonts; the page itself brings its own.
  AtkinsonHyperlegible_400Regular: require("@expo-google-fonts/atkinson-hyperlegible/400Regular/AtkinsonHyperlegible_400Regular.ttf"),
  Lora_400Regular: require("@expo-google-fonts/lora/400Regular/Lora_400Regular.ttf"),
};
