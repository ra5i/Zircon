(function () {
  const button = document.getElementById("copy-source");
  const field = document.getElementById("source-url");
  const status = document.getElementById("copy-status");
  if (!button || !field || !status) return;
  field.addEventListener("focus", () => field.select());
  if (!(navigator.clipboard && window.isSecureContext)) return;

  const label = button.querySelector(".label");
  let timer;
  button.hidden = false;
  button.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(field.value);
      status.textContent = "Source URL copied.";
      button.classList.add("done");
      label.textContent = "Copied";
      clearTimeout(timer);
      timer = setTimeout(() => {
        button.classList.remove("done");
        label.textContent = "Copy";
      }, 1800);
    } catch (error) {
      status.textContent = "Couldn't copy. Select the address above and copy it.";
      field.focus();
      field.select();
    }
  });
})();
