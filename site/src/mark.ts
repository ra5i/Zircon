// The app's mark animation (app/Sources/Components.swift, Mark): the four quads slide in from
// either side, then the right pair rises and falls slowly, as it does in the app while busy.
const ease = "cubic-bezier(0.2, 0.8, 0.2, 1)";

export function animateMark(svg: SVGSVGElement, reduced: boolean): void {
  const pieces = Array.from(svg.querySelectorAll<SVGPathElement>("path"));
  if (reduced) return;
  pieces.forEach((piece, i) => {
    const right = i >= 2;
    piece.animate(
      [{ transform: `translateX(${right ? 3 : -3}px)`, opacity: 0 }, { transform: "translateX(0)", opacity: 1 }],
      { duration: 900, delay: 60 + i * 70, easing: ease, fill: "backwards" },
    );
  });
  const bob = () =>
    pieces.slice(2).map((piece, i) =>
      piece.animate(
        [{ transform: "translateY(0)" }, { transform: "translateY(-1.1px)" }, { transform: "translateY(0)" }],
        { duration: 2600, delay: i * 120, iterations: Infinity, easing: "ease-in-out" },
      ),
    );
  let running: Animation[] = [];
  setTimeout(() => (running = bob()), 1300);
  // Pause when the tab is hidden; nothing should animate that nobody sees.
  document.addEventListener("visibilitychange", () => running.forEach((a) => (document.hidden ? a.pause() : a.play())));
}
