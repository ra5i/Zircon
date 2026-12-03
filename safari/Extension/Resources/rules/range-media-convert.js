// Media Queries Level 4 range syntax -> Level 3 min-/max- features.
// Safari before 16.4 parses "(width >= 768px)" as "not all". This converts a
// media query list to the equivalent classic form, or returns null when it
// contains no range feature or one it cannot convert exactly.
// Shared by the content script (CSSOM) and the page-world matchMedia shim.
(function (root) {
  "use strict";
  const FEATURES = new Set(["width", "height", "aspect-ratio", "resolution", "device-width", "device-height"]);
  // Strict comparisons are converted to inclusive ones shifted by 0.01px,
  // finer than any device pixel (the same margin authors use by hand).
  const EPS = 0.01;

  // Value to {n, unit}; length units folded to px (rem/em are the initial
  // font size, 16px, in media queries). calc(a ± b) with lengths is folded too.
  function value(text) {
    text = text.trim();
    const calc = /^calc\((.*)\)$/i.exec(text);
    if (calc) {
      const parts = calc[1].match(/[+-]?\s*[\d.]+[a-z%]*/gi);
      if (!parts || parts.join("").replace(/\s+/g, "") !== calc[1].replace(/\s+/g, "")) return null;
      let sum = 0;
      for (const p of parts) { const v = value(p.replace(/\s+/g, "")); if (!v || v.unit !== "px") return null; sum += v.n; }
      return { n: sum, unit: "px" };
    }
    const m = /^([+-]?(?:\d+\.?\d*|\.\d+))(px|rem|em|dppx|dpi|x)?$/i.exec(text);
    if (!m) {
      const r = /^(\d+)\s*\/\s*(\d+)$/.exec(text);          // ratio
      return r ? { ratio: [r[1], r[2]] } : null;
    }
    const n = parseFloat(m[1]), u = (m[2] || "").toLowerCase();
    if (u === "rem" || u === "em") return { n: n * 16, unit: "px" };
    return { n, unit: u };
  }
  const fmt = (v, shift) => {
    if (v.ratio) return shift ? null : v.ratio[0] + "/" + v.ratio[1];
    const n = Math.round((v.n + shift) * 1000) / 1000;
    return n + v.unit;
  };
  function bound(feature, op, v) {        // feature op value
    const strict = op === "<" || op === ">";
    if (strict && v.ratio) return null;
    if (op === "=") return "(" + feature + ": " + fmt(v, 0) + ")";
    const shift = strict ? (v.unit === "px" ? EPS : null) : 0;
    if (shift === null) return null;
    const out = op[0] === ">" ? "(min-" + feature + ": " + fmt(v, shift) + ")" : "(max-" + feature + ": " + fmt(v, -shift) + ")";
    return out.includes("null") ? null : out;
  }
  const flip = { "<": ">", "<=": ">=", ">": "<", ">=": "<=", "=": "=" };
  const OP = "(<=|>=|<|>|=)";
  const VAL = "(calc\\([^()]*\\)|[^\\s()<>=]+(?:\\s*/\\s*\\d+)?)";
  const reFV = new RegExp("^\\s*([a-z-]+)\\s*" + OP + "\\s*" + VAL + "\\s*$", "i");
  const reVF = new RegExp("^\\s*" + VAL + "\\s*" + OP + "\\s*([a-z-]+)\\s*$", "i");
  const reVFV = new RegExp("^\\s*" + VAL + "\\s*(<=|<)\\s*([a-z-]+)\\s*(<=|<)\\s*" + VAL + "\\s*$|^\\s*" + VAL + "\\s*(>=|>)\\s*([a-z-]+)\\s*(>=|>)\\s*" + VAL + "\\s*$", "i");

  function convertFeature(inner) {        // contents of one (...) group
    let m;
    if ((m = reVFV.exec(inner))) {
      const [a, op1, f, op2, b] = m[1] !== undefined ? m.slice(1, 6) : m.slice(6, 11);
      if (!FEATURES.has(f.toLowerCase())) return null;
      const va = value(a), vb = value(b);
      if (!va || !vb) return null;
      const lo = bound(f, flip[op1], va), hi = bound(f, op2, vb);
      return lo && hi ? lo + " and " + hi : null;
    }
    if ((m = reFV.exec(inner)) && FEATURES.has(m[1].toLowerCase())) {
      const v = value(m[3]); return v ? bound(m[1], m[2], v) : null;
    }
    if ((m = reVF.exec(inner)) && FEATURES.has(m[3].toLowerCase())) {
      const v = value(m[1]); return v ? bound(m[3], flip[m[2]], v) : null;
    }
    return undefined;                     // not a range feature
  }

  // Converts a whole media query list. Parenthesised groups are scanned with
  // depth tracking so calc() and nested groups stay intact.
  function convert(query) {
    if (!/[<>=]/.test(query)) return null;
    let out = "", changed = false, i = 0;
    while (i < query.length) {
      const c = query[i];
      if (c !== "(") { out += c; i++; continue; }
      let depth = 0, j = i;
      for (; j < query.length; j++) {
        if (query[j] === "(") depth++;
        else if (query[j] === ")" && --depth === 0) break;
      }
      if (j >= query.length) return null;
      const inner = query.slice(i + 1, j);
      const r = /[<>=]/.test(inner) && !/^\s*(calc|min|max|clamp)\(/i.test(inner) ? convertFeature(inner) : undefined;
      if (r === null) return null;
      if (r === undefined) {
        // A group like "((width>=1px) and (height>=1px))" or "not (...)".
        if (/\(/.test(inner) && /[<>=]/.test(inner)) {
          const nested = convert(inner);
          if (nested === null) return null;
          out += "(" + nested + ")"; changed = true;
        } else out += query.slice(i, j + 1);
      } else { out += r; changed = true; }
      i = j + 1;
    }
    return changed ? out.replace(/\s+/g, " ").trim() : null;
  }

  root.zirconRangeMedia = { convert };
})(typeof globalThis !== "undefined" ? globalThis : this);
