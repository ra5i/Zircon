import { popMark } from "./mark3d";

// Copy the source address. On success: the label rolls to "Copied", a light sweeps across the
// address, small quads cut like the mark's pieces burst from the button, and the 3D mark pops.
export function setupCopy(reduced: boolean): void {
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
    field.classList.remove("swept");
    void field.offsetWidth; // restart the sweep if it is already running
    field.classList.add("swept");
    navigator.vibrate?.(12);
    if (!reduced) {
      burst(button);
      popMark();
    }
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

const SHAPES = [
  "polygon(0 0, 100% 0, 84% 100%, 0 100%)",
  "polygon(16% 0, 100% 0, 100% 100%, 0 100%)",
];

function burst(from: HTMLElement): void {
  const box = from.getBoundingClientRect();
  const cx = box.left + box.width / 2;
  const cy = box.top + box.height / 2;
  for (let i = 0; i < 14; i++) {
    const bit = document.createElement("span");
    bit.className = "bit";
    if (i % 3 === 0) bit.classList.add("ok");
    bit.style.left = `${cx}px`;
    bit.style.top = `${cy}px`;
    bit.style.clipPath = SHAPES[i % 2];
    document.body.append(bit);
    const angle = (i / 14) * Math.PI * 2 + Math.random() * 0.4;
    const dist = 38 + Math.random() * 46;
    const dx = Math.cos(angle) * dist;
    const dy = Math.sin(angle) * dist - 10;
    const spin = (Math.random() - 0.5) * 540;
    bit.animate(
      [
        { transform: "translate(-50%, -50%) scale(0.4)", opacity: 1 },
        { transform: `translate(calc(-50% + ${dx * 0.7}px), calc(-50% + ${dy * 0.7}px)) rotateX(${spin}deg) rotateZ(${spin / 2}deg) scale(1)`, opacity: 1, offset: 0.55 },
        { transform: `translate(calc(-50% + ${dx}px), calc(-50% + ${dy + 18}px)) rotateX(${spin * 1.4}deg) rotateZ(${spin}deg) scale(0.6)`, opacity: 0 },
      ],
      { duration: 820 + Math.random() * 260, easing: "cubic-bezier(0.15, 0.7, 0.3, 1)" },
    ).onfinish = () => bit.remove();
  }
}
