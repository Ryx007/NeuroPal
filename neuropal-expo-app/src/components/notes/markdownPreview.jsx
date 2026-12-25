import { memo } from "react";
import { Platform, Text, View } from "react-native";

import { blockMathOf, latexToUnicode } from "../../utils/math";
import { MathView } from "../MathView";
import { withAlpha } from "../primitives";

// What typed text in a note looks like when it isn't being written: a small part
// of Markdown, and maths the way the reader shows it ($$…$$ set, $…$ in line).
// A line stays the line it was typed as.

export const MarkdownBlocks = memo(function MarkdownBlocks({ markdown, palette, fontSize = 15 }) {
  // Code and set maths may go over several lines; everything else is one each.
  const parts = String(markdown || "").split(/(```[\s\S]*?```|\$\$[\s\S]+?\$\$)/);
  return (
    <View>
      {parts.map((part, i) => {
        if (part.startsWith("```")) return <Code key={i} text={part.replace(/^```[a-z]*\n?/, "").replace(/\n?```$/, "")} palette={palette} fontSize={fontSize} />;
        const latex = blockMathOf(part);
        if (latex) return <MathView key={i} latex={latex} color={palette.onSurface} fontSize={fontSize + 2} />;
        return part
          .replace(/^\n|\n$/g, "")
          .split("\n")
          .map((line, j) => <Line key={`${i}-${j}`} line={line} palette={palette} fontSize={fontSize} />);
      })}
    </View>
  );
});

function Code({ text, palette, fontSize }) {
  return (
    <View style={{ marginVertical: 6, padding: 10, borderRadius: 8, backgroundColor: withAlpha(palette.onSurface, 0.08) }}>
      <Text style={{ color: palette.onSurface, fontFamily: palette.fonts.mono, fontSize: fontSize - 1 }}>{text}</Text>
    </View>
  );
}

function Line({ line, palette, fontSize }) {
  if (!line.trim()) return <View style={{ height: fontSize * 0.7 }} />;
  const heading = /^(#{1,3})\s+(.*)$/.exec(line);
  if (heading) {
    return (
      <Text accessibilityRole="header" style={{ marginTop: 6, color: palette.onSurface, fontFamily: palette.fonts.displaySemi, fontSize: fontSize + [9, 5, 2][heading[1].length - 1] }}>
        {heading[2]}
      </Text>
    );
  }
  const item = /^\s*([-*]|\d+[.)])\s+(.*)$/.exec(line);
  if (item) {
    return (
      <View style={{ flexDirection: "row", gap: 8 }}>
        <Words text={/\d/.test(item[1]) ? item[1] : "•"} palette={palette} fontSize={fontSize} />
        <Words text={item[2]} palette={palette} fontSize={fontSize} />
      </View>
    );
  }
  const quote = /^>\s?(.*)$/.exec(line);
  if (quote) {
    return (
      <View style={{ paddingLeft: 12, borderLeftWidth: 3, borderLeftColor: palette.outlineVariant }}>
        <Words text={quote[1]} palette={palette} fontSize={fontSize} />
      </View>
    );
  }
  return <Words text={line} palette={palette} fontSize={fontSize} />;
}

function Words({ text, palette, fontSize }) {
  return (
    <Text style={{ flexShrink: 1, color: palette.onSurface, fontFamily: palette.fonts.body, fontSize, lineHeight: Math.round(fontSize * 1.5) }}>
      {text.split(/(\$[^$\n]+\$|\*\*[^*]+\*\*|\*[^*\s][^*]*\*|`[^`]+`)/).map((part, i) => {
        const inside = (n) => part.slice(n, -n);
        if (/^\$.+\$$/.test(part)) {
          return (
            <Text key={i} style={{ fontFamily: Platform.OS === "web" ? "Georgia, serif" : "serif" }}>
              {latexToUnicode(inside(1).trim())}
            </Text>
          );
        }
        if (/^\*\*.+\*\*$/.test(part)) {
          return (
            <Text key={i} style={{ fontFamily: palette.fonts.bodyBold }}>
              {inside(2)}
            </Text>
          );
        }
        if (/^\*.+\*$/.test(part)) {
          return (
            <Text key={i} style={{ fontStyle: "italic" }}>
              {inside(1)}
            </Text>
          );
        }
        if (/^`.+`$/.test(part)) {
          return (
            <Text key={i} style={{ fontFamily: palette.fonts.mono, backgroundColor: withAlpha(palette.onSurface, 0.1) }}>
              {inside(1)}
            </Text>
          );
        }
        return part;
      })}
    </Text>
  );
}
