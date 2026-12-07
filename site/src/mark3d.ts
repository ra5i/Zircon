// The Zircon mark as a lit WebGL object. The four pieces fly in and lock together, then the object
// sways, leans toward the mouse and can be turned with a finger. The flat SVG in the page stays as the
// fallback when WebGL is missing; it is hidden once the first frame is on screen.
import {
  ACESFilmicToneMapping,
  CanvasTexture,
  Color,
  ExtrudeGeometry,
  Group,
  Mesh,
  MeshBasicMaterial,
  MeshPhysicalMaterial,
  PerspectiveCamera,
  PlaneGeometry,
  PMREMGenerator,
  Scene,
  Shape,
  SRGBColorSpace,
  Vector2,
  WebGLRenderer,
} from "three";
import { RoomEnvironment } from "three/examples/jsm/environments/RoomEnvironment.js";

// The same quads as assets/brand/mark.svg, in its 24-unit space (y down).
const QUADS = [
  [[2.5, 5.5], [13.4, 5.5], [11.65, 12.4], [2.5, 12.4]],
  [[2.5, 14.4], [11.15, 14.4], [9.6, 20.5], [2.5, 20.5]],
  [[15.4, 3.5], [21.5, 3.5], [21.5, 9.4], [13.9, 9.4]],
  [[13.4, 11.4], [21.5, 11.4], [21.5, 18.5], [11.6, 18.5]],
];
const DEPTH = 2.2;
// The canvas is BLEED times the mark's box on each axis (see .m3-canvas), so the entrance and the
// shadow are never cut off at its edge. The camera backs off by the same factor to keep the size.
const BLEED = 1.8;
const REST = { x: 0.2, y: -0.38 }; // radians: turned enough to show the depth
const FROM = [[-7, 5], [-8, -6], [8, 7], [7, -5]]; // where each piece starts its entrance

const palette = () => {
  const dark = matchMedia("(prefers-color-scheme: dark)").matches;
  return { face: new Color(dark ? "#e8e8e4" : "#16171a"), shadow: dark ? 0.55 : 0.28 };
};

function piece(quad: number[][]): Mesh<ExtrudeGeometry, MeshPhysicalMaterial> {
  const shape = new Shape(quad.map(([x, y]) => new Vector2(x - 12, 12 - y)));
  const geometry = new ExtrudeGeometry(shape, {
    depth: DEPTH, bevelEnabled: true, bevelThickness: 0.18, bevelSize: 0.14, bevelSegments: 3, curveSegments: 1,
  });
  geometry.translate(0, 0, -DEPTH / 2);
  const material = new MeshPhysicalMaterial({ roughness: 0.32, metalness: 0.15, clearcoat: 0.6, clearcoatRoughness: 0.25 });
  return new Mesh(geometry, material);
}

/** A soft round shadow, drawn once into a small texture: cheaper and steadier than a CSS blur. */
function shadowTexture(): CanvasTexture {
  const c = document.createElement("canvas");
  c.width = c.height = 128;
  const g = c.getContext("2d")!;
  const r = g.createRadialGradient(64, 64, 0, 64, 64, 64);
  r.addColorStop(0, "rgba(0,0,0,1)");
  r.addColorStop(0.45, "rgba(0,0,0,0.45)");
  r.addColorStop(1, "rgba(0,0,0,0)");
  g.fillStyle = r;
  g.fillRect(0, 0, 128, 128);
  const t = new CanvasTexture(c);
  t.colorSpace = SRGBColorSpace;
  return t;
}

// Each piece's centre, the direction it flies when the mark is tapped apart.
const CENTRES = QUADS.map((q) => {
  const x = q.reduce((a, p) => a + p[0], 0) / q.length - 12;
  const y = 12 - q.reduce((a, p) => a + p[1], 0) / q.length;
  const len = Math.hypot(x, y) || 1;
  return [x / len, y / len];
});

/** 0 → 1 → 0: out fast, a short hold, then a spring back that slightly overshoots. */
function burstAmount(t: number): number {
  if (t < 0) return 0;
  if (t < 0.38) return 1 - (1 - t / 0.38) ** 3;
  if (t < 0.6) return 1;
  return 1 - spring(Math.min(1, (t - 0.6) / 1.1));
}

const spring = (t: number) => 1 - Math.exp(-6.5 * t) * Math.cos(7.5 * t); // settles with a small overshoot

export function mountMark(host: HTMLElement, reduced: boolean): void {
  let renderer: WebGLRenderer;
  try {
    renderer = new WebGLRenderer({ antialias: true, alpha: true, powerPreference: "low-power" });
  } catch {
    return; // no WebGL: the flat mark shows
  }
  renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
  renderer.toneMapping = ACESFilmicToneMapping;
  renderer.outputColorSpace = SRGBColorSpace;
  const canvas = renderer.domElement;
  canvas.className = "m3-canvas";

  const scene = new Scene();
  const pmrem = new PMREMGenerator(renderer);
  scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
  pmrem.dispose();

  const camera = new PerspectiveCamera(26, 1, 1, 200);
  camera.position.set(0, 0, 58 * BLEED);

  const obj = new Group();
  const pieces = QUADS.map(piece);
  pieces.forEach((p) => obj.add(p));
  scene.add(obj);

  const shadow = new Mesh(
    new PlaneGeometry(26, 7),
    new MeshBasicMaterial({ map: shadowTexture(), transparent: true, depthWrite: false }),
  );
  shadow.position.set(0, -14.5, -4);
  scene.add(shadow);

  const applyPalette = () => {
    const { face, shadow: dark } = palette();
    pieces.forEach((p) => p.material.color.copy(face));
    shadow.material.opacity = dark;
  };
  applyPalette();
  matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => { applyPalette(); draw(); });

  const resize = () => {
    const { width, height } = canvas.getBoundingClientRect();
    if (!width || !height) return;
    renderer.setSize(width, height, false);
    camera.aspect = width / height;
    camera.updateProjectionMatrix();
  };
  

  // Pose: idle sway + mouse lean + finger drag, eased each frame.
  const cur = { x: REST.x, y: REST.y };
  const lean = { x: 0, y: 0 };
  let drag = 0;
  let dragStart = -1;
  if (!reduced) {
    addEventListener("pointermove", (e) => {
      if (e.pointerType !== "mouse") return;
      lean.y = (e.clientX / innerWidth - 0.5) * 0.6;
      lean.x = (e.clientY / innerHeight - 0.5) * 0.38;
    }, { passive: true });
    host.addEventListener("pointerdown", (e) => {
      if (e.pointerType === "mouse") return;
      dragStart = e.clientX - drag / 0.008;
    });
    addEventListener("pointermove", (e) => {
      if (dragStart < 0) return;
      drag = Math.max(-0.9, Math.min(0.9, (e.clientX - dragStart) * 0.008));
    }, { passive: true });
    host.addEventListener("click", () => {
      if (entrance < 1) return;
      burstAt = performance.now();
      start();
    });
    const release = () => { dragStart = -1; drag = 0; };
    addEventListener("pointerup", release);
    addEventListener("pointercancel", release);
  }

  const pose = (s: number) => {
    const tx = REST.x + Math.sin(s / 3.7) * 0.07 + lean.x;
    const ty = REST.y + Math.sin(s / 2.6) * 0.16 + lean.y + drag;
    const k = dragStart >= 0 ? 0.3 : 0.06;
    cur.x += (tx - cur.x) * k;
    cur.y += (ty - cur.y) * k;
    obj.rotation.set(cur.x, cur.y, 0);
    obj.position.y = Math.sin(s / 1.9) * 0.35;
    // The shadow tightens and darkens as the object comes down toward it.
    const lift = 1 - obj.position.y * 0.08;
    shadow.scale.set(lift, lift, 1);
  };

  let entrance = reduced ? 1 : 0;
  let burstAt = -1;
  const burst = (now: number) => {
    const t = (now - burstAt) / 1000;
    if (t > 1.8) burstAt = -1;
    const k = burstAmount(t);
    pieces.forEach((p, i) => {
      const [dx, dy] = CENTRES[i];
      p.position.set(dx * 5.5 * k, dy * 5.5 * k, (i % 2 ? 6 : 3) * k);
      p.rotation.set(dy * 0.5 * k, -dx * 0.7 * k, (i % 2 ? 0.35 : -0.35) * k);
    });
  };
  const assemble = (s: number) => {
    pieces.forEach((p, i) => {
      const t = Math.min(1, Math.max(0, (s - 0.06 - i * 0.09) / 1.15));
      const k = spring(t);
      const [fx, fy] = FROM[i];
      p.position.set(fx * (1 - k), fy * (1 - k), 22 * (1 - k));
      p.rotation.z = (i % 2 ? 0.45 : -0.45) * (1 - k);
      p.material.opacity = Math.min(1, t * 3);
      p.material.transparent = t < 0.34;
    });
    entrance = Math.min(1, (s - 0.06 - 3 * 0.09) / 1.15);
  };

  const draw = () => renderer.render(scene, camera);

  const t0 = performance.now();
  let shown = false;
  let frame = 0;
  let visible = true;
  const tick = (now: number) => {
    const s = (now - t0) / 1000;
    if (entrance < 1) assemble(s);
    else if (burstAt >= 0) burst(now);
    pose(s);
    draw();
    if (!shown) {
      shown = true;
      host.classList.add("ready");
    }
    frame = !reduced && visible && !document.hidden ? requestAnimationFrame(tick) : 0;
  };
  const start = () => { if (!frame && visible && !document.hidden) frame = requestAnimationFrame(tick); };

  if (reduced) assemble(10);
  host.prepend(canvas);
  new ResizeObserver(() => { resize(); draw(); }).observe(canvas);
  resize();
  // Nothing runs while the mark is off screen or the tab is hidden.
  new IntersectionObserver(([entry]) => { visible = entry.isIntersecting; start(); }).observe(host);
  document.addEventListener("visibilitychange", start);
  start();
}
