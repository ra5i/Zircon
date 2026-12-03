// Page-world part of ZS-0001: window.matchMedia() accepts range syntax the
// engine rejects by converting the query first. Installed only on engines
// that reject range syntax; other queries pass through unchanged.
(function () {
  "use strict";
  const native = window.matchMedia;
  if (!native || native.call(window, "(width >= 0px)").media !== "not all" || native.__zircon) return;
  const { convert } = window.zirconRangeMedia || {};
  if (!convert) return;
  const wrapped = function matchMedia(query) {
    const q = String(query), c = /[<>=]/.test(q) ? convert(q) : null;
    return native.call(this, c || q);
  };
  Object.defineProperty(wrapped, "__zircon", { value: true });
  Object.defineProperty(window, "matchMedia", { value: wrapped, writable: true, configurable: true, enumerable: true });
})();
