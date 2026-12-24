import { memo } from "react";
import { Platform, Text, View } from "react-native";

import { MathView } from "../MathView";
import { blockMathOf, latexToUnicode, tokenizeMathParagraph } from "../../utils/math";
import { withAlpha } from "../primitives";

// What typed text in a note looks like when it isn't being written: a small part
// of Markdown, and maths the way the reader shows it ($$…$$ set, $…$ in line).
// Lines stay the lines they were typed as.

export const MarkdownBlocks = memo(function MarkdownBlocks({ markdown, palette, fontSize = 15 }) {
  return (
    <View>
      {String(markdown || "")
        .split(/\n{2,}/)
        .map((block, i) => (
          <PreviewBlock key={i} block={block.trim()} palette={palette} fontSize={fontSize} />
        ))}
    </View>
  );
});

function PreviewBlock({ block, palette, fontSize }) {
  if (!block) return null;

  // display math → KaTeX (same component the reader uses)
  const latex = blockMathOf(block.replace(/\n/g, " ")) || blockMathOf(block);
  if (latex) {
    return (
      <View style={{ marginVertical: 8 }}>
        <MathView latex={latex} color={palette.onSurface} fontSize={fontSize + 2} />
      </View>
    );
  }

  // fenced code
  if (/^```/.test(block)) {
    const body = block.replace(/^```[a-z]*\n?/, "").replace(/\n?```$/, "");
    return (
      <View
        style={{
          backgroundColor: palette.surfaceLowest,
          borderRadius: 10,
          padding: 12,
          marginVertical: 6,
        }}
      >
        <Text style={{ color: palette.onSurface, fontFamily: palette.fonts.mono, fontSize: fontSize - 2 }}>
          {body}
        </Text>
      </View>
    );
  }

  // heading
  const h = block.match(/^(#{1,3})\s+(.*)$/s);
  if (h) {
    const level = h[1].length;
    return (
      <Text
        style={{
          color: palette.onSurface,
          fontFamily: palette.fonts.display,
          fontSize: level === 1 ? fontSize + 11 : level === 2 ? fontSize + 6 : fontSize + 2,
          marginTop: 14,
          marginBottom: 4,
        }}
      >
        {h[2]}
      </Text>
    );
  }

  // bullet list block
  if (/^[-*]\s/.test(block)) {
    return (
      <View style={{ marginVertical: 4, gap: 4 }}>
        {block.split("\n").map((line, i) => (
          <View key={i} style={{ flexDirection: "row" }}>
            <Text style={{ color: palette.accent, marginRight: 8 }}>•</Text>
            <InlineText text={line.replace(/^[-*]\s+/, "")} palette={palette} fontSize={fontSize} />
          </View>
        ))}
      </View>
    );
  }

  const quote = /^>\s?/.test(block);
  return (
    <View style={[{ marginVertical: 4 }, quote ? { paddingLeft: 12, borderLeftWidth: 3, borderLeftColor: palette.outlineVariant } : null]}>
      {block.split("\n").map((line, i) => (
        <InlineText key={i} text={quote ? line.replace(/^>\s?/, "") : line} palette={palette} fontSize={fontSize} />
      ))}
    </View>
  );
}

// Inline rendering: $…$ via the reader's tokenizer (gold prettified unicode),
// then **bold** / *italic* / `code` as styled spans.
function InlineText({ text, palette, fontSize }) {
  const tokens = tokenizeMathParagraph(text);
  return (
    <Text
      style={{
        color: palette.onSurface,
        fontFamily: palette.fonts.body,
        fontSize,
        lineHeight: Math.round(fontSize * 1.5),
        flexShrink: 1,
      }}
    >
      {tokens.map((tok, i) => {
        if (tok.latex) {
          return (
            <Text
              key={i}
              style={{
                color: palette.tertiary,
                fontFamily: Platform.OS === "web" ? "Georgia, serif" : "serif",
              }}
            >
              {latexToUnicode(tok.latex)}{" "}
            </Text>
          );
        }
        return <StyledSpans key={i} text={`${tok.display} `} palette={palette} />;
      })}
    </Text>
  );
}

function StyledSpans({ text, palette }) {
  // split on **bold**, *italic*, `code` — order matters (** before *)
  const parts = text.split(/(\*\*[^*]+\*\*|\*[^*\n]+\*|`[^`]+`)/g);
  return parts.map((part, i) => {
    if (/^\*\*[^*]+\*\*$/.test(part)) {
      return (
        <Text key={i} style={{ fontFamily: palette.fonts.bodySemi }}>
          {part.slice(2, -2)}
        </Text>
      );
    }
    if (/^\*[^*\n]+\*$/.test(part)) {
      return (
        <Text key={i} style={{ fontStyle: "italic" }}>
          {part.slice(1, -1)}
        </Text>
      );
    }
    if (/^`[^`]+`$/.test(part)) {
      return (
        <Text
          key={i}
          style={{
            fontFamily: palette.fonts.mono,
            backgroundColor: withAlpha(palette.onSurfaceVariant, 0.15),
          }}
        >
          {part.slice(1, -1)}
        </Text>
      );
    }
    return <Text key={i}>{part}</Text>;
  });
}
