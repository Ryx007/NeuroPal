// Maths in typed text (notes, answers). A paragraph that is all one display
// equation, $$…$$ or \[…\], is drawn by KaTeX (MathView); $…$ in a line becomes
// plain characters. The reader's documents have their own rules (reader-core/text.js).

export function blockMathOf(paragraph) {
  if (!paragraph || paragraph.length < 4) return null;
  const m = paragraph.match(
    /^\s*(?:\$\$([\s\S]+?)\$\$|\\\[([\s\S]+?)\\\]|\$([^$]+)\$)\s*$/
  );
  return m ? (m[1] || m[2] || m[3]).trim() : null;
}

// Compact unicode prettifier for INLINE math display (display blocks get
// real KaTeX via MathView; inline spans must stay RN <Text> so karaoke and
// selection keep working). Lossy by design — readable, not typeset.
const U_GREEK = {
  alpha: "α", beta: "β", gamma: "γ", delta: "δ", epsilon: "ε",
  varepsilon: "ε", zeta: "ζ", eta: "η", theta: "θ", vartheta: "ϑ",
  iota: "ι", kappa: "κ", lambda: "λ", mu: "μ", nu: "ν", xi: "ξ", pi: "π",
  rho: "ρ", sigma: "σ", tau: "τ", upsilon: "υ", phi: "φ", varphi: "φ",
  chi: "χ", psi: "ψ", omega: "ω", Gamma: "Γ", Delta: "Δ", Theta: "Θ",
  Lambda: "Λ", Xi: "Ξ", Pi: "Π", Sigma: "Σ", Phi: "Φ", Psi: "Ψ", Omega: "Ω",
};
const U_SYM = {
  hbar: "ℏ", infty: "∞", partial: "∂", nabla: "∇", pm: "±", mp: "∓",
  times: "×", cdot: "·", approx: "≈", simeq: "≃", sim: "∼", propto: "∝",
  equiv: "≡", neq: "≠", leq: "≤", geq: "≥", ll: "≪", gg: "≫", int: "∫",
  oint: "∮", sum: "∑", prod: "∏", otimes: "⊗", oplus: "⊕", dagger: "†",
  dag: "†", ast: "∗", star: "⋆", perp: "⊥", rightarrow: "→", to: "→",
  Rightarrow: "⇒", leftrightarrow: "↔", langle: "⟨", rangle: "⟩",
  ell: "ℓ", prime: "′", degree: "°", circ: "∘", bullet: "•", ldots: "…",
  cdots: "⋯", dots: "…", exp: "exp", ln: "ln", log: "log", sin: "sin",
  cos: "cos", tan: "tan", sinh: "sinh", cosh: "cosh", tanh: "tanh",
  quad: " ", qquad: " ",
};
const U_SUP = { "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹", "+": "⁺", "-": "⁻", n: "ⁿ", i: "ⁱ" };
const U_SUB = { "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉", "+": "₊", "-": "₋", a: "ₐ", e: "ₑ", i: "ᵢ", j: "ⱼ", k: "ₖ", m: "ₘ", n: "ₙ", o: "ₒ", p: "ₚ", r: "ᵣ", s: "ₛ", t: "ₜ", u: "ᵤ", x: "ₓ" };

const mapChars = (str, table) =>
  [...str].every((c) => table[c]) ? [...str].map((c) => table[c]).join("") : null;

export function latexToUnicode(latex) {
  let s = String(latex || "").trim();

  // fractions → a/b (recursive-enough via repeated pass on innermost groups)
  for (let i = 0; i < 4 && /\\[dt]?frac/.test(s); i++) {
    s = s.replace(/\\[dt]?frac\{([^{}]*)\}\{([^{}]*)\}/g, "$1/$2");
  }
  s = s.replace(/\\sqrt\{([^{}]*)\}/g, "√($1)").replace(/\\sqrt/g, "√");

  // physics-package Dirac macros (\ket, \bra, \braket)
  s = s
    .replace(/\\braket\{([^{}|]*)\|([^{}]*)\}/g, "⟨$1|$2⟩")
    .replace(/\\ket\{([^{}]*)\}/g, "|$1⟩")
    .replace(/\\bra\{([^{}]*)\}/g, "⟨$1|");

  // accents / wrappers that keep their argument
  s = s
    .replace(/\\(?:hat|widehat)\{([^{}])\}/g, "$1\u0302")
    .replace(/\\(?:hat|widehat)\s+([A-Za-z])/g, "$1\u0302")
    .replace(/\\tilde\s+([A-Za-z])/g, "$1\u0303")
    .replace(/\\bar\s+([A-Za-z])/g, "$1\u0304")
    .replace(/\\vec\s+([A-Za-z])/g, "$1")
    .replace(/\\(?:tilde|widetilde)\{([^{}])\}/g, "$1\u0303")
    .replace(/\\bar\{([^{}])\}/g, "$1\u0304")
    .replace(/\\vec\{([^{}])\}/g, "$1")
    .replace(/\\dot\{([^{}])\}/g, "$1\u0307")
    .replace(/\\(?:mathrm|mathbf|mathcal|mathbb|mathit|text|boldsymbol|operatorname)\{([^{}]*)\}/g, "$1")
    .replace(/\\left(?![a-zA-Z])|\\right(?![a-zA-Z])/g, "")
    .replace(/\\[,;!:]/g, " ");

  // super/subscripts (unicode where the whole group maps, else keep marker)
  s = s
    .replace(/\^\{?\\dagger\}?|\^\{?\\dag\}?/g, "†")
    .replace(/\^\{([^{}]*)\}/g, (_, g) => mapChars(g, U_SUP) || "^(" + g + ")")
    .replace(/\^(\S)/g, (_, c) => U_SUP[c] || "^" + c)
    .replace(/_\{([^{}]*)\}/g, (_, g) => mapChars(g, U_SUB) || "_(" + g + ")")
    .replace(/_(\S)/g, (_, c) => U_SUB[c] || "_" + c);

  // symbols + greek by name
  s = s.replace(/\\([a-zA-Z]+)/g, (_, name) => U_GREEK[name] ?? U_SYM[name] ?? name);

  return s.replace(/[{}]/g, "").replace(/\s+/g, " ").trim() || "▢";
}
