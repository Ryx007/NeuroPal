// The words of one EPUB chapter, counted exactly as the reading page counts
// them in the browser (packages/reader/page/frame.js tokenize): runs of
// non-space per text node inside <body>, one word per picture (img, a whole
// svg) or equation (a whole math), nothing from script, style, noscript or
// template. Runs in the unpack child process, so
// the reader knows every chapter's length before opening it, and the book can
// be searched without loading it.
//
// One pass over the string, no regular expression that can backtrack.

const NAMED = {
    amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: '\u00a0', ensp: '\u2002', emsp: '\u2003', thinsp: '\u2009',
    shy: '\u00ad', zwnj: '\u200c', zwj: '\u200d', ndash: '–', mdash: '—', hellip: '…', bull: '•', middot: '·', prime: '′', Prime: '″',
    lsquo: '‘', rsquo: '’', sbquo: '‚', ldquo: '“', rdquo: '”', bdquo: '„', laquo: '«', raquo: '»', lsaquo: '‹', rsaquo: '›',
    copy: '©', reg: '®', trade: '™', deg: '°', plusmn: '±', times: '×', divide: '÷', minus: '−', micro: 'µ', para: '¶', sect: '§', dagger: '†', Dagger: '‡',
    euro: '€', pound: '£', yen: '¥', cent: '¢', frac12: '½', frac14: '¼', frac34: '¾', sup1: '¹', sup2: '²', sup3: '³', ordf: 'ª', ordm: 'º', iexcl: '¡', iquest: '¿',
    Agrave: 'À', Aacute: 'Á', Acirc: 'Â', Atilde: 'Ã', Auml: 'Ä', Aring: 'Å', AElig: 'Æ', Ccedil: 'Ç', Egrave: 'È', Eacute: 'É', Ecirc: 'Ê', Euml: 'Ë',
    Igrave: 'Ì', Iacute: 'Í', Icirc: 'Î', Iuml: 'Ï', Ntilde: 'Ñ', Ograve: 'Ò', Oacute: 'Ó', Ocirc: 'Ô', Otilde: 'Õ', Ouml: 'Ö', Oslash: 'Ø', Ugrave: 'Ù', Uacute: 'Ú', Ucirc: 'Û', Uuml: 'Ü', szlig: 'ß',
    agrave: 'à', aacute: 'á', acirc: 'â', atilde: 'ã', auml: 'ä', aring: 'å', aelig: 'æ', ccedil: 'ç', egrave: 'è', eacute: 'é', ecirc: 'ê', euml: 'ë',
    igrave: 'ì', iacute: 'í', icirc: 'î', iuml: 'ï', ntilde: 'ñ', ograve: 'ò', oacute: 'ó', ocirc: 'ô', otilde: 'õ', ouml: 'ö', oslash: 'ø', ugrave: 'ù', uacute: 'ú', ucirc: 'û', uuml: 'ü', yuml: 'ÿ', oelig: 'œ', OElig: 'Œ', scaron: 'š', Scaron: 'Š',
    alpha: 'α', beta: 'β', gamma: 'γ', delta: 'δ', epsilon: 'ε', zeta: 'ζ', eta: 'η', theta: 'θ', iota: 'ι', kappa: 'κ', lambda: 'λ', mu: 'μ', nu: 'ν', xi: 'ξ', pi: 'π', rho: 'ρ', sigma: 'σ', tau: 'τ', phi: 'φ', chi: 'χ', psi: 'ψ', omega: 'ω',
    Gamma: 'Γ', Delta: 'Δ', Theta: 'Θ', Lambda: 'Λ', Pi: 'Π', Sigma: 'Σ', Phi: 'Φ', Psi: 'Ψ', Omega: 'Ω', infin: '∞', part: '∂', nabla: '∇', sum: '∑', prod: '∏', int: '∫', radic: '√', asymp: '≈', ne: '≠', equiv: '≡', le: '≤', ge: '≥', rarr: '→', larr: '←', harr: '↔', lang: '⟨', rang: '⟩',
};

function decode(text) {
    if (!text.includes('&')) return text;
    return text.replace(/&(?:#(\d{1,7})|#[xX]([0-9a-fA-F]{1,6})|([A-Za-z][A-Za-z0-9]{1,31}));/g, (all, dec, hex, name) => {
        if (name) return Object.prototype.hasOwnProperty.call(NAMED, name) ? NAMED[name] : all;
        const n = dec ? parseInt(dec, 10) : parseInt(hex, 16);
        return n > 0 && n <= 0x10ffff && !(n >= 0xd800 && n <= 0xdfff) ? String.fromCodePoint(n) : '\ufffd';
    });
}

// The end of a tag that starts at `lt`, minding quoted attribute values.
function tagEnd(s, lt) {
    let quote = '';
    for (let i = lt + 1; i < s.length; i++) {
        const c = s[i];
        if (quote) {
            if (c === quote) quote = '';
        } else if (c === '"' || c === "'") quote = c;
        else if (c === '>') return i;
    }
    return -1;
}

const attribute = (tag, name) => {
    const m = tag.match(new RegExp(`\\s${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)')`, 'i'));
    return m ? decode(m[1] ?? m[2]) : null;
};

const SILENT = new Set(['script', 'style', 'noscript', 'template']);
const ONE_WORD = { svg: '[image]', math: '[equation]' };

// Where the element that started with a tag ending at `from` is closed (its
// own kind can be inside it: an svg in an svg).
function closing(s, name, from) {
    const re = new RegExp(`<(/?)(?:[A-Za-z][\\w.-]*:)?${name}(?=[\\s/>])`, 'gi');
    re.lastIndex = from;
    let depth = 1;
    for (let m = re.exec(s); m; m = re.exec(s)) {
        const gt = tagEnd(s, m.index);
        if (gt < 0) return s.length;
        if (m[1]) depth -= 1;
        else if (s[gt - 1] !== '/') depth += 1;
        if (depth === 0) return gt + 1;
        re.lastIndex = gt + 1;
    }
    return s.length;
}

/**
 * @param {string} xhtml
 * @param {Set<string>} [wanted] ids to locate (contents entries, printed pages)
 * @returns {{ words: string[], anchors: Record<string, number>, image: string|null }}
 *   anchors: id → the first word at or after that element
 *   image: src of the chapter's first picture
 */
function chapterWords(xhtml, wanted = new Set()) {
    const s = String(xhtml);
    const words = [];
    const anchors = {};
    let image = null;
    const body = /<body\b/i.exec(s);
    let i = 0;
    if (body) {
        const e = tagEnd(s, body.index);
        const id = e > 0 ? attribute(s.slice(body.index, e + 1), 'id') : null;
        if (id && wanted.has(id)) anchors[id] = 0;
        i = e > 0 ? e + 1 : s.length;
    }
    const text = (from, to) => {
        const found = decode(s.slice(from, to)).match(/\S+/g);
        if (found) for (const w of found) words.push(w);
    };
    while (i < s.length) {
        const lt = s.indexOf('<', i);
        if (lt < 0) {
            text(i, s.length);
            break;
        }
        const next = s[lt + 1];
        if (!next || !/[A-Za-z/!?]/.test(next)) {
            // a bare "<" is text
            text(i, lt + 1);
            i = lt + 1;
            continue;
        }
        if (lt > i) text(i, lt);
        if (s.startsWith('<!--', lt)) {
            const e = s.indexOf('-->', lt + 4);
            i = e < 0 ? s.length : e + 3;
            continue;
        }
        const gt = next === '!' || next === '?' ? s.indexOf('>', lt) : tagEnd(s, lt);
        if (gt < 0) break;
        i = gt + 1;
        if (next === '!' || next === '?') continue;
        const tag = s.slice(lt, gt + 1);
        // (<m:math>, <svg:svg>: the prefix says nothing)
        const name = (/^<\/?([A-Za-z][^\s/>]*)/.exec(tag) || [])[1]?.toLowerCase().replace(/^(?:m|mml|svg):/, '');
        if (next === '/') {
            if (name === 'body') break;
            continue;
        }
        if (wanted.size) {
            for (const key of name === 'a' ? ['id', 'name'] : ['id']) {
                const id = attribute(tag, key);
                if (id && wanted.has(id) && anchors[id] === undefined) anchors[id] = words.length;
            }
        }
        if (name === 'img') {
            const src = attribute(tag, 'src');
            if (!image && src) image = src;
            words.push(/math/i.test(attribute(tag, 'class') || '') ? '[equation]' : '[image]');
            continue;
        }
        if (ONE_WORD[name]) {
            words.push(name === 'svg' && /math/i.test(attribute(tag, 'class') || '') ? '[equation]' : ONE_WORD[name]);
            if (tag.endsWith('/>')) continue;
            const end = closing(s, name, i);
            if (name === 'svg' && !image) {
                // a cover drawn as <svg><image xlink:href="cover.jpg"/></svg>
                const at = s.slice(i, end).search(/<(?:svg:)?image[\s/>]/i);
                if (at >= 0) {
                    const t = s.slice(i + at, tagEnd(s, i + at) + 1);
                    image = attribute(t, 'xlink:href') || attribute(t, 'href');
                }
            }
            i = end;
            continue;
        }
        if (SILENT.has(name) && !tag.endsWith('/>')) {
            const close = new RegExp(`</${name}\\s*>`, 'ig');
            close.lastIndex = i;
            const m = close.exec(s);
            i = m ? m.index + m[0].length : s.length;
        }
    }
    return { words, anchors, image };
}

module.exports = { chapterWords, decode };
