// Sileo and Zebra buttons: a ripple from where the finger lands, a light that passes over the
// button, and a small press, before the link opens the package manager.
export function setupButtons(reduced: boolean): void {
  if (reduced) return;
  document.querySelectorAll<HTMLAnchorElement>(".get .button").forEach((button) => {
    button.addEventListener("pointerdown", (e) => {
      const box = button.getBoundingClientRect();
      const dot = document.createElement("span");
      dot.className = "ripple";
      dot.style.left = `${e.clientX - box.left}px`;
      dot.style.top = `${e.clientY - box.top}px`;
      button.append(dot);
      const size = Math.hypot(box.width, box.height) / 6;
      dot.animate([{ transform: "scale(0)", opacity: 0.28 }, { transform: `scale(${size})`, opacity: 0 }],
        { duration: 650, easing: "cubic-bezier(0.2, 0.8, 0.2, 1)" }).onfinish = () => dot.remove();
    });
    button.addEventListener("click", () => {
      button.classList.remove("go");
      void button.offsetWidth;
      button.classList.add("go");
      button.animate([{ transform: "scale(1)" }, { transform: "scale(0.96)" }, { transform: "scale(1.02)" }, { transform: "scale(1)" }],
        { duration: 450, easing: "cubic-bezier(0.3, 0.7, 0.2, 1)" });
    });
  });
}
