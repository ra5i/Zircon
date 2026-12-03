// Development-only (never shipped): forwards uncaught script errors' message
// and source location (origin + path, no query) to the diagnostic content script.
(function () {
  const loc = (u) => { try { const x = new URL(u); return x.origin + x.pathname; } catch (e) { return ""; } };
  const send = (kind, msg, src, line, col) =>
    window.postMessage({ __zirconDiagError: { kind, msg: String(msg).slice(0, 300), src: loc(src || ""), line, col } }, "*");
  window.addEventListener("error", (e) => send("error", e.message, e.filename, e.lineno, e.colno), true);
  window.addEventListener("unhandledrejection", (e) => send("rejection", e.reason && (e.reason.stack || e.reason.message) || e.reason, "", 0, 0));
})();
