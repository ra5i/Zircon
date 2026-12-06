// The copy button morphs into a check for a moment after a successful copy.
export function setupCopy(): void {
  const button = document.getElementById("copy-source") as HTMLButtonElement | null;
  const field = document.getElementById("source-url") as HTMLInputElement | null;
  const status = document.getElementById("copy-status");
  if (!button || !field || !status) return;
  field.addEventListener("focus", () => field.select());
  if (!(navigator.clipboard && window.isSecureContext)) return;

  const label = button.querySelector(".label")!;
  let timer = 0;
  button.hidden = false;
  button.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(field.value);
      status.textContent = "Source address copied.";
      button.classList.add("done");
      label.textContent = "Copied";
      clearTimeout(timer);
      timer = window.setTimeout(() => {
        button.classList.remove("done");
        label.textContent = "Copy";
        status.textContent = "";
      }, 1800);
    } catch {
      status.textContent = "Couldn't copy. Select the address and copy it.";
      field.focus();
      field.select();
    }
  });
}
