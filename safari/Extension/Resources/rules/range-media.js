// Rule ZS-0001: media query range syntax on engines that predate it.
// Applies only when the engine parses "(width >= 0px)" as "not all". Each
// @media rule the engine rejected is matched with its source text (same
// pre-order position) and its media list is rewritten in place to the
// classic min-/max- form, so rule order and the cascade are unchanged.
// A sheet whose rule count does not line up with its source is left alone.
// Stylesheet text comes from the page's own CSSOM (<style>) or from the
// browser cache (<link>, cache-first); nothing is sent anywhere.
(function () {
  "use strict";
  if (window.__zirconRangeMedia) return;
  window.__zirconRangeMedia = true;
  if (matchMedia("(width >= 0px)").media !== "not all") return;   // engine supports it
  const { convert } = globalThis.zirconRangeMedia;

  // matchMedia() calls made by the page's own scripts run in the page world.
  for (const f of ["rules/range-media-convert.js", "rules/range-media-page.js"]) {
    const s = document.createElement("script");
    s.src = browser.runtime.getURL(f); s.async = false;
    (document.head || document.documentElement).appendChild(s);
    s.addEventListener("load", () => s.remove(), { once: true });
  }

  const done = new WeakSet();

  function stripCommentsAndStrings(css) {
    return css.replace(/\/\*[\s\S]*?\*\//g, "").replace(/"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'/g, '""');
  }
  function sourceQueries(css) {
    const out = [], re = /@media\s*([^{;]*)\{/gi;
    let m; const text = stripCommentsAndStrings(css);
    while ((m = re.exec(text))) out.push(m[1].trim());
    return out;
  }
  function mediaRules(list, out) {
    for (const r of list) {
      if (r.type === CSSRule.MEDIA_RULE) out.push(r);
      if (r.cssRules) mediaRules(r.cssRules, out);
    }
    return out;
  }
  function apply(sheet, css) {
    let rules;
    try { rules = mediaRules(sheet.cssRules, []); } catch (e) { return 0; }
    const src = sourceQueries(css);
    if (src.length !== rules.length) return 0;
    let fixed = 0;
    for (let i = 0; i < rules.length; i++) {
      if (rules[i].media.mediaText !== "not all") continue;
      const q = convert(src[i]);
      if (!q) continue;
      rules[i].media.mediaText = q;
      if (rules[i].media.mediaText !== "not all") fixed++;
    }
    return fixed;
  }
  function sourceOf(sheet) {
    const node = sheet.ownerNode;
    if (!node) return Promise.resolve(null);
    if (node.tagName === "STYLE") return Promise.resolve(node.textContent);
    if (!sheet.href) return Promise.resolve(null);
    return fetch(sheet.href, { cache: "force-cache", credentials: "omit", mode: "cors" })
      .then((r) => (r.ok ? r.text() : null)).catch(() => null);
  }
  function process(sheet) {
    if (done.has(sheet)) return;
    done.add(sheet);
    let hasRejected = false;
    try { hasRejected = mediaRules(sheet.cssRules, []).some((r) => r.media.mediaText === "not all"); } catch (e) { return; }
    if (!hasRejected) return;
    sourceOf(sheet).then((css) => { if (css && /@media[^{]*[<>=]/.test(css)) apply(sheet, css); });
  }
  function scan() { for (const s of document.styleSheets) process(s); }

  // New <link>/<style> elements: wait for each to load, then process it.
  function watch(node) {
    if (node.nodeType !== 1) return;
    if (node.tagName === "STYLE") { if (node.sheet) process(node.sheet); }
    else if (node.tagName === "LINK" && /\bstylesheet\b/i.test(node.rel)) {
      if (node.sheet) process(node.sheet);
      node.addEventListener("load", () => node.sheet && process(node.sheet), { once: true });
    }
  }
  const observe = (target) => new MutationObserver((records) => {
    for (const r of records) for (const n of r.addedNodes) watch(n);
  }).observe(target, { childList: true });

  document.addEventListener("DOMContentLoaded", () => { scan(); if (document.body) observe(document.body); });
  window.addEventListener("load", scan);
  if (document.head) observe(document.head);
  else new MutationObserver((_, o) => { if (document.head) { o.disconnect(); observe(document.head); scan(); } })
    .observe(document.documentElement, { childList: true });
})();
