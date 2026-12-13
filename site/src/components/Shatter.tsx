import { useEffect, useRef } from "react";
import { ACESFilmicToneMapping, Color, DirectionalLight, ExtrudeGeometry, Group, Mesh, MeshPhysicalMaterial, PerspectiveCamera, PMREMGenerator, Scene, Shape, Vector2, WebGLRenderer } from "three";
import { RoomEnvironment } from "three/examples/jsm/environments/RoomEnvironment.js";
import { calm, gsap, ScrollTrigger } from "../motion";

type P = [number, number];
const QUADS: P[][] = [
  [[2.5, 5.5], [13.4, 5.5], [11.65, 12.4], [2.5, 12.4]],
  [[2.5, 14.4], [11.15, 14.4], [9.6, 20.5], [2.5, 20.5]],
  [[15.4, 3.5], [21.5, 3.5], [21.5, 9.4], [13.9, 9.4]],
  [[13.4, 11.4], [21.5, 11.4], [21.5, 18.5], [11.6, 18.5]],
];
const HIT: P = [1.2, 0.6];
const N = 150;
const DT = 1 / 60;
const FLOOR = -13.5;

let seed = 7;
const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;

function cut(poly: P[], a: P, b: P): P[] {
  const nx = b[0] - a[0], ny = b[1] - a[1], c = (nx * (a[0] + b[0]) + ny * (a[1] + b[1])) / 2;
  const out: P[] = [];
  poly.forEach((p, i) => {
    const q = poly[(i + 1) % poly.length];
    const dp = p[0] * nx + p[1] * ny - c, dq = q[0] * nx + q[1] * ny - c;
    if (dp <= 0) out.push(p);
    if (dp * dq < 0) {
      const t = dp / (dp - dq);
      out.push([p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t]);
    }
  });
  return out;
}

function shards(): P[][] {
  return QUADS.flatMap((raw) => {
    const q = raw.map(([x, y]): P => [x - 12, 12 - y]);
    const xs = q.map((p) => p[0]), ys = q.map((p) => p[1]);
    const x0 = Math.min(...xs), w = Math.max(...xs) - x0, y0 = Math.min(...ys), h = Math.max(...ys) - y0;
    const cols = 3, rows = 2;
    const pts: P[] = [];
    for (let i = 0; i < cols; i++)
      for (let j = 0; j < rows; j++) pts.push([x0 + ((i + 0.15 + rnd() * 0.7) * w) / cols, y0 + ((j + 0.15 + rnd() * 0.7) * h) / rows]);
    return pts.map((a) => pts.reduce((poly, b) => (a === b || !poly.length ? poly : cut(poly, a, b)), q)).filter((p) => p.length > 2);
  });
}

function sim(cx: number, cy: number, r: number) {
  const dx = cx - HIT[0], dy = cy - HIT[1], d = Math.hypot(dx, dy) || 1;
  const push = 24 / (d + 3);
  const p = [cx, cy, 0], a = [0, 0, 0];
  const v = [(dx / d) * push + (rnd() - 0.5) * 1.5, (dy / d) * push * 0.4 + rnd(), push * 0.5 + rnd() * 2];
  const s = [(rnd() - 0.5) * 4, (rnd() - 0.5) * 4, (rnd() - 0.5) * 3];
  const wait = Math.round(d * 2.6 + rnd() * 6);
  const frames = new Float32Array(N * 6);
  for (let f = 0; f < N; f++) {
    frames.set([...p, ...a], f * 6);
    if (f < wait) continue;
    v[1] -= 30 * DT;
    for (let k = 0; k < 3; k++) { p[k] += v[k] * DT; a[k] += s[k] * DT; }
    if (p[1] < FLOOR + r) {
      p[1] = FLOOR + r;
      v[1] = Math.abs(v[1]) > 2 ? -v[1] * 0.3 : 0;
      v[0] *= 0.82; v[2] *= 0.82;
      for (let k = 0; k < 3; k++) s[k] *= 0.7;
      a[0] += (Math.round(a[0] / Math.PI) * Math.PI - a[0]) * 0.12;
      a[1] += (Math.round(a[1] / Math.PI) * Math.PI - a[1]) * 0.12;
    }
  }
  return frames;
}

export default function Shatter() {
  const host = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const el = host.current!;
    let gl: WebGLRenderer;
    try {
      gl = new WebGLRenderer({ antialias: true, alpha: true });
    } catch {
      el.innerHTML = '<img src="./favicon.svg" alt="" style="width:60%;margin:auto;height:100%">';
      return;
    }
    seed = 7;
    gl.setPixelRatio(Math.min(devicePixelRatio, 2));
    gl.toneMapping = ACESFilmicToneMapping;
    el.appendChild(gl.domElement);
    const scene = new Scene();
    const pm = new PMREMGenerator(gl);
    scene.environment = pm.fromScene(new RoomEnvironment(), 0.04).texture;
    pm.dispose();
    const sun = new DirectionalLight(0xffffff, 1.6);
    sun.position.set(-8, 12, 14);
    scene.add(sun);
    const cam = new PerspectiveCamera(28, 1, 1, 300);
    const dark = matchMedia("(prefers-color-scheme: dark)");
    const mat = new MeshPhysicalMaterial({ roughness: 0.3, metalness: 0.2, clearcoat: 0.7, clearcoatRoughness: 0.2 });
    const paint = () => mat.color.copy(new Color(dark.matches ? "#e6e6e2" : "#1b1c20"));
    paint();
    const obj = new Group();
    scene.add(obj);

    const bits = shards().map((poly) => {
      const cx = poly.reduce((n, p) => n + p[0], 0) / poly.length;
      const cy = poly.reduce((n, p) => n + p[1], 0) / poly.length;
      const geo = new ExtrudeGeometry(new Shape(poly.map(([x, y]) => new Vector2(x - cx, y - cy))), { depth: 1.4, bevelEnabled: false });
      geo.translate(0, 0, -0.7);
      const mesh = new Mesh(geo, mat);
      const r = Math.sqrt(Math.max(...poly.map(([x, y]) => (x - cx) ** 2 + (y - cy) ** 2))) * 0.5;
      obj.add(mesh);
      return { mesh, geo, frames: sim(cx, cy, r) };
    });

    const auto = { t: 0 }, scroll = { t: 0 }, look = { x: 0, y: 0 };
    let last = -1, dirty = true;
    const draw = () => {
      const t = Math.min(1, Math.max(auto.t, scroll.t));
      const ry = -0.32 + look.x, rx = 0.14 + look.y;
      if (!dirty && t === last && Math.abs(obj.rotation.y - ry) < 0.001 && Math.abs(obj.rotation.x - rx) < 0.001) return;
      dirty = false;
      last = t;
      obj.rotation.y += (ry - obj.rotation.y) * 0.08;
      obj.rotation.x += (rx - obj.rotation.x) * 0.08;
      const at = t * (N - 1), i = Math.floor(at), j = Math.min(N - 1, i + 1), k = at - i;
      const gap = Math.min(1, t * 14);
      bits.forEach(({ mesh, frames }) => {
        const v = (n: number) => frames[i * 6 + n] * (1 - k) + frames[j * 6 + n] * k;
        mesh.position.set(v(0), v(1), v(2));
        mesh.rotation.set(v(3), v(4), v(5));
        mesh.scale.set(1 - 0.05 * gap, 1 - 0.05 * gap, 1);
      });
      gl.render(scene, cam);
    };

    const size = () => {
      const { width: w, height: h } = el.getBoundingClientRect();
      if (!w || !h) return;
      gl.setSize(w, h, false);
      gl.domElement.style.cssText = "width:100%;height:100%;display:block";
      cam.aspect = w / h;
      const tall = Math.max(34, 33 / cam.aspect);
      cam.position.set(0, -3, tall / (2 * Math.tan((14 * Math.PI) / 180)));
      cam.updateProjectionMatrix();
      dirty = true;
    };
    const ro = new ResizeObserver(size);
    ro.observe(el);
    size();

    let tl: gsap.core.Timeline | undefined;
    const smash = () => {
      tl?.kill();
      tl = gsap.timeline()
        .to(auto, { t: 0.035, duration: 0.5, ease: "power2.in" })
        .to(obj.position, { x: 0.25, duration: 0.04, repeat: 7, yoyo: true }, "<0.2")
        .to(auto, { t: 1, duration: 2.4, ease: "none" })
        .to(auto, { t: 0, duration: 1.5, ease: "expo.inOut" }, "+=0.9");
    };
    let st: ScrollTrigger | undefined;
    let wait: gsap.core.Tween | undefined;
    if (!calm) {
      wait = gsap.delayedCall(1, smash);
      st = ScrollTrigger.create({
        trigger: el.closest("section")!,
        start: "top top",
        end: "bottom 25%",
        onUpdate: (s) => gsap.to(scroll, { t: s.progress, duration: 0.6, ease: "power2.out", overwrite: true }),
      });
    }
    const move = (e: globalThis.PointerEvent) => {
      if (calm || e.pointerType !== "mouse") return;
      look.x = (e.clientX / innerWidth - 0.5) * 0.5;
      look.y = (e.clientY / innerHeight - 0.5) * 0.3;
    };
    const tap = () => !calm && smash();
    addEventListener("pointermove", move);
    el.addEventListener("click", tap);
    dark.addEventListener("change", () => { paint(); dirty = true; });

    let seen = true;
    const io = new IntersectionObserver(([x]) => { seen = x.isIntersecting; dirty = true; });
    io.observe(el);
    const tick = () => { if (seen) draw(); };
    gsap.ticker.add(tick);

    return () => {
      gsap.ticker.remove(tick);
      tl?.kill(); wait?.kill(); st?.kill(); ro.disconnect(); io.disconnect();
      removeEventListener("pointermove", move);
      el.removeEventListener("click", tap);
      bits.forEach((b) => b.geo.dispose());
      mat.dispose();
      gl.dispose();
      gl.domElement.remove();
    };
  }, []);

  return <div ref={host} aria-hidden className="h-full w-full cursor-pointer" />;
}
