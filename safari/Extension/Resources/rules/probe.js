// Fixture-only rule: marks the document so a local test page can confirm the
// extension's content script runs, and checks whether a page-world script
// from the extension can run under the page's CSP.
(function () {
  "use strict";
  if (document.documentElement.hasAttribute("data-zircon-safari")) return;
  document.documentElement.setAttribute("data-zircon-safari", "0.1.0");
  const s = document.createElement("script");
  s.src = browser.runtime.getURL("rules/probe-page.js");
  s.async = false;
  (document.head || document.documentElement).appendChild(s);
  s.remove();
})();
