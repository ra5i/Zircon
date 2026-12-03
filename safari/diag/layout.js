// Development-only diagnostic (never shipped): records layout geometry of the
// current page — viewport sizes and the elements extending past the viewport,
// identified by tag, id and class only. No text, values, URLs' query strings,
// cookies or storage are read.
(function () {
  "use strict";
  function id(el) {
    return el.tagName.toLowerCase() + (el.id ? "#" + el.id : "") +
      (typeof el.className === "string" && el.className ? "." + el.className.trim().split(/\s+/).slice(0, 4).join(".") : "");
  }
  function report() {
    const vw = document.documentElement.clientWidth, out = [];
    for (const el of document.querySelectorAll("body *")) {
      const r = el.getBoundingClientRect();
      if (r.width > 0 && r.right > vw + 1) { const cs = getComputedStyle(el); out.push([id(el), Math.round(r.left), Math.round(r.width), cs.position, cs.display, cs.width]); }
    }
    const widest = out.sort((a, b) => b[2] - a[2]).slice(0, 25);
    const chain = [];
    const deepest = [...document.querySelectorAll("body *")].filter(el => { const cs = getComputedStyle(el); return cs.position !== "fixed" && el.getBoundingClientRect().right > vw + 1; })
      .sort((a, b) => b.getBoundingClientRect().width - a.getBoundingClientRect().width)[0];
    for (let e = deepest; e && e !== document.documentElement; e = e.parentElement) {
      const cs = getComputedStyle(e);
      chain.push([id(e), Math.round(e.getBoundingClientRect().width), cs.display, cs.minWidth, cs.width, cs.maxWidth, cs.gridTemplateColumns, cs.flex, cs.containerType || "", cs.overflowX]);
    }
    const menus = [...document.querySelectorAll("header nav, .HeaderMenu, [class*=HeaderMenu]")].slice(0, 6).map(m => [id(m), getComputedStyle(m).display, getComputedStyle(m).position, Math.round(m.getBoundingClientRect().width)]);
    browser.runtime.sendMessage({ zirconDiag: {
      host: location.hostname, path: location.pathname,
      innerWidth: window.innerWidth, clientWidth: document.documentElement.clientWidth, scrollWidth: document.documentElement.scrollWidth,
      bodyWidth: Math.round(document.body.getBoundingClientRect().width), dpr: devicePixelRatio,
      overflow: widest.slice(0, 3), chain, menus } });
  }
  window.addEventListener("load", () => setTimeout(report, 1500));
})();
