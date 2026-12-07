// Copy the source address; the button label changes to "Copied" for a moment.
export function setupCopy(_reduced: boolean): void {
  const button = document.getElementById("copy-source") as HTMLButtonElement | null;
  const field = document.getElementById("source-url");
  const status = document.getElementById("copy-status");
  if (!button || !field || !status) return;

  let timer = 0;
  button.hidden = false;
  button.addEventListener("click", async () => {
    const text = field.textContent!.trim();
    let copied = false;
    try {
      await navigator.clipboard.writeText(text);
      copied = true;
    } catch {
      copied = legacyCopy(field);
    }
    if (!copied) {
      status.textContent = "Couldn't copy. Select the address and copy it.";
      return;
    }
    status.textContent = "Source address copied.";
    button.classList.add("done");
    clearTimeout(timer);
    timer = window.setTimeout(() => {
      button.classList.remove("done");
      status.textContent = "";
    }, 1800);
  });
}

/** Older browsers, or ones that refuse the async clipboard: copy the selected text. */
function legacyCopy(field: HTMLElement): boolean {
  const range = document.createRange();
  range.selectNodeContents(field);
  const selection = getSelection();
  selection?.removeAllRanges();
  selection?.addRange(range);
  let ok = false;
  try { ok = document.execCommand("copy"); } catch { ok = false; }
  selection?.removeAllRanges();
  return ok;
}
