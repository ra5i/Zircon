// The Zircon mark as a solid object. Each of the four pieces is a stack of thin layers spaced along
// Z, so it reads as extruded when the object turns (plain CSS 3D, no WebGL). On load the pieces fly
// in from depth and lock together; then the object sways, leans toward the mouse, can be dragged with
// a finger, and springs back. popMark() pushes the pieces apart for a moment (used after a copy).

const NS = "http://www.w3.org/2000/svg";
const PATHS = [
  "M2.5 5.5H13.4L11.65 12.4H2.5Z",
  "M2.5 14.4H11.15L9.6 20.5H2.5Z",
  "M15.4 3.5H21.5V9.4H13.9Z",
  "M13.4 11.4H21.5V18.5H11.6Z",
];
const LAYERS = 22;
const STEP = 0.7; // px between layers: thin enough that the sides read as one smooth surface

let pieces: HTMLElement[] = [];
let still = false;

export function mountMark(host: HTMLElement, reduced: boolean): void {
  still = reduced;
  host.textContent = "";
  const obj = document.createElement("div");
  obj.className = "m3-obj";
  host.append(obj);

  // One shared gradient lights every front face; its highlight slides as the object turns.
  const defs = document.createElementNS(NS, "svg");
  defs.setAttribute("class", "m3-defs");
  defs.innerHTML =
    '<defs><linearGradient id="m3-sheen" gradientUnits="userSpaceOnUse" x1="2" y1="3" x2="22" y2="21">' +
    '<stop offset="0" class="s0"/><stop offset="0.45" class="s1"/><stop offset="1" class="s0"/></linearGradient></defs>';
  host.append(defs);
  const sheen = defs.querySelector("linearGradient")!;

  pieces = PATHS.map((d) => {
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
    return piece;
  });

  // Resting pose, turned enough to show the depth.
  const rest = { x: 12, y: -22 };
  if (reduced) {
    obj.style.transform = `rotateX(${rest.x}deg) rotateY(${rest.y}deg)`;
    return;
  }

  // Entrance: each piece comes from a different direction out of depth, slightly overshooting.
  const from = [[-40, -30], [-50, 40], [50, -40], [40, 30]];
  pieces.forEach((piece, i) => {
    piece.animate(
      [
        { transform: `translate3d(${from[i][0]}px, ${from[i][1]}px, 220px) rotateZ(${i % 2 ? 25 : -25}deg)`, opacity: 0 },
        { transform: "none", opacity: 1 },
      ],
      { duration: 1150, delay: 120 + i * 95, easing: "cubic-bezier(0.2, 1.2, 0.3, 1)", fill: "backwards" },
    );
  });

  // Pose: idle sway + mouse lean + finger drag + a little turn as the page scrolls, eased each frame.
  const cur = { x: 34, y: -58 };
  const lean = { x: 0, y: 0 };
  let drag = 0;
  let dragStart = -1;
  const t0 = performance.now();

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
  const tick = (now: number) => {
    const s = (now - t0) / 1000;
    const scroll = Math.min(scrollY, 400) * 0.05;
    const tx = rest.x + Math.sin(s / 3.7) * 4 + lean.x + scroll;
    const ty = rest.y + Math.sin(s / 2.6) * 9 + lean.y + drag;
    const k = dragStart >= 0 ? 0.35 : 0.07;
    cur.x += (tx - cur.x) * k;
    cur.y += (ty - cur.y) * k;
    obj.style.transform = `rotateX(${cur.x.toFixed(2)}deg) rotateY(${cur.y.toFixed(2)}deg)`;
    const shift = (cur.y + 22) * 0.35 - (cur.x - 12) * 0.2;
    sheen.setAttribute("x1", (2 + shift).toFixed(2));
    sheen.setAttribute("x2", (22 + shift).toFixed(2));
    frame = visible && !document.hidden ? requestAnimationFrame(tick) : 0;
  };
  const start = () => { if (!frame && visible && !document.hidden) frame = requestAnimationFrame(tick); };
  // Nothing runs while the mark is off screen or the tab is hidden.
  new IntersectionObserver(([entry]) => { visible = entry.isIntersecting; start(); }).observe(host);
  document.addEventListener("visibilitychange", start);
  start();
}

/** The pieces spring apart along their own diagonals and snap back. */
export function popMark(): void {
  if (still) return;
  const out = [[-5, -4], [-5, 4], [5, -4], [5, 4]];
  pieces.forEach((piece, i) => {
    piece.animate(
      [
        { transform: "none" },
        { transform: `translate3d(${out[i][0]}px, ${out[i][1]}px, 26px)`, offset: 0.35 },
        { transform: "none" },
      ],
      { duration: 700, delay: i * 40, easing: "cubic-bezier(0.3, 0.7, 0.2, 1)" },
    );
  });
}
