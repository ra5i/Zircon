// Development-only (never shipped): injects errors-page.js first thing and
// relays its reports to the background page.
(function () {
  const s = document.createElement("script");
  s.src = browser.runtime.getURL("rules/errors-page.js"); s.async = false;
  (document.head || document.documentElement).appendChild(s);
  window.addEventListener("message", (e) => {
    if (e.source === window && e.data && e.data.__zirconDiagError)
      browser.runtime.sendMessage({ zirconDiag: Object.assign({ host: location.hostname, path: location.pathname }, e.data.__zirconDiagError) });
  });
})();
