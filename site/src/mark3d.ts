// The Zircon mark as a solid object. Each of the four pieces is a stack of thin layers spaced along
// Z, so it reads as extruded when the object turns (plain CSS 3D, no WebGL). It rests at a fixed
// angle, leans toward the mouse, can be dragged with a finger, and springs back. No idle motion.

const NS = "http://www.w3.org/2000/svg";
const PATHS = [
  "M2.5 5.5H13.4L11.65 12.4H2.5Z",
  "M2.5 14.4H11.15L9.6 20.5H2.5Z",
  "M15.4 3.5H21.5V9.4H13.9Z",
  "M13.4 11.4H21.5V18.5H11.6Z",
];
const LAYERS = 12;
const STEP = 1.3; // px between layers


export function mountMark(host: HTMLElement, reduced: boolean): void {
  const obj = document.createElement("div");
  obj.className = "m3-obj";

  // One shared gradient lights every front face; its highlight slides as the object turns.
  const defs = document.createElementNS(NS, "svg");
  defs.setAttribute("class", "m3-defs");
  defs.innerHTML =
    '<defs><linearGradient id="m3-sheen" gradientUnits="userSpaceOnUse" x1="2" y1="3" x2="22" y2="21">' +
    '<stop offset="0" class="s0"/><stop offset="0.45" class="s1"/><stop offset="1" class="s0"/></linearGradient></defs>';
  const sheen = defs.querySelector("linearGradient")!;

  PATHS.forEach((d) => {
    const piece = document.createElement("div");
    piece.className = "m3-piece";
    for (let i = 0; i < LAYERS; i++) {
      const svg = document.createElementNS(NS, "svg");
      svg.setAttribute("viewBox", "2 3 20 18");
      svg.style.transform = `translateZ(${(i - (LAYERS - 1)) * STEP}px)`;
      const path = document.createElementNS(NS, "path");
      path.setAttribute("d", d);
      if (i === LAYERS - 1) {
        svg.classList.add("face");
      } else {
        const t = Math.round((i / (LAYERS - 2)) * 100);
        path.style.fill = `color-mix(in oklab, var(--side-near) ${t}%, var(--side-far))`;
      }
      svg.append(path);
      piece.append(svg);
    }
    obj.append(piece);
  });

  // Resting pose, turned enough to show the depth (the static SVG in the page uses the same pose).
  const rest = { x: 12, y: -22 };
  obj.style.transform = `rotateX(${rest.x}deg) rotateY(${rest.y}deg)`;
  host.replaceChildren(obj, defs);
  if (reduced) {
    obj.style.transform = `rotateX(${rest.x}deg) rotateY(${rest.y}deg)`;
    return;
  }

  // Pose: idle sway + mouse lean + finger drag + a little turn as the page scrolls, eased each frame.
  const cur = { ...rest };
  const lean = { x: 0, y: 0 };
  let drag = 0;
  let dragStart = -1;

  addEventListener("pointermove", (e) => {
    if (e.pointerType !== "mouse") return;
    lean.y = (e.clientX / innerWidth - 0.5) * 34;
    lean.x = (e.clientY / innerHeight - 0.5) * -22;
  }, { passive: true });
  host.addEventListener("pointerdown", (e) => {
    if (e.pointerType === "mouse") return;
    dragStart = e.clientX - drag / 0.45;
  });
  addEventListener("pointermove", (e) => {
    if (dragStart < 0) return;
    drag = Math.max(-50, Math.min(50, (e.clientX - dragStart) * 0.45));
  }, { passive: true });
  const release = () => { dragStart = -1; drag = 0; };
  addEventListener("pointerup", release);
  addEventListener("pointercancel", release);

  let visible = true;
  let frame = 0;
  const tick = () => {
    const scroll = Math.min(scrollY, 400) * 0.05;
    const tx = rest.x + lean.x + scroll;
    const ty = rest.y + lean.y + drag;
    const k = dragStart >= 0 ? 0.35 : 0.07;
    cur.x += (tx - cur.x) * k;
    cur.y += (ty - cur.y) * k;
    obj.style.transform = `rotateX(${cur.x.toFixed(2)}deg) rotateY(${cur.y.toFixed(2)}deg)`;
    const shift = (cur.y + 22) * 0.35 - (cur.x - 12) * 0.2;
    sheen.setAttribute("x1", (2 + shift).toFixed(2));
    sheen.setAttribute("x2", (22 + shift).toFixed(2));
    // Stop once the pose has settled; input or scrolling starts it again.
    const settled = dragStart < 0 && Math.abs(tx - cur.x) < 0.02 && Math.abs(ty - cur.y) < 0.02;
    frame = !settled && visible && !document.hidden ? requestAnimationFrame(tick) : 0;
  };
  const start = () => { if (!frame && visible && !document.hidden) frame = requestAnimationFrame(tick); };
  // Nothing runs while the mark is off screen or the tab is hidden.
  new IntersectionObserver(([entry]) => { visible = entry.isIntersecting; start(); }).observe(host);
  document.addEventListener("visibilitychange", start);
  for (const t of ["pointermove", "pointerdown", "pointerup", "scroll"]) addEventListener(t, start, { passive: true });
  start();
}
