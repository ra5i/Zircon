browser.runtime.onMessage.addListener((m) => {
  if (m && m.zirconDiag) fetch("http://127.0.0.1:8766/", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(m.zirconDiag) });
});
