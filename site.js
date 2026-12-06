(function () {
  const button = document.getElementById("copy-source");
  const field = document.getElementById("source-url");
  const status = document.getElementById("copy-status");
  if (!button || !field || !status) return;
  if (!(navigator.clipboard && window.isSecureContext)) return;

  button.hidden = false;
  button.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(field.value);
      status.textContent = "Source URL copied.";
    } catch (error) {
      status.textContent = "Couldn't copy. Select the address above and copy it.";
      field.focus();
      field.select();
    }
  });
  field.addEventListener("focus", () => field.select());
})();
