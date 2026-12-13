import { useEffect, useRef } from "react";
import { glass } from "../glass";
import { calm } from "../motion";

const WORDS = ["Select", "Patch", "Install"];
const STONES = [
  [0.16, 0.2, 0.3, 205], [0.82, 0.14, 0.2, 34], [0.7, 0.52, 0.36, 214],
  [0.2, 0.74, 0.24, 16], [0.9, 0.86, 0.28, 88], [0.46, 0.94, 0.16, 38],
];

function stone(c: CanvasRenderingContext2D, x: number, y: number, r: number, h: number, turn: number) {
  const pt = (i: number, k: number) => [x + Math.cos(turn + (i * Math.PI) / 4) * r * k, y + Math.sin(turn + (i * Math.PI) / 4) * r * k * 0.92];
  const fill = (pts: number[][], l: number) => {
    c.beginPath();
    pts.forEach(([a, b], i) => (i ? c.lineTo(a, b) : c.moveTo(a, b)));
    c.closePath();
    c.fillStyle = `hsl(${h} 72% ${l}%)`;
    c.fill();
  };
  for (let i = 0; i < 8; i++) {
    const l = 38 + 24 * Math.sin(i * 1.9 + turn * 3);
    fill([pt(i, 1), pt(i + 1, 1), pt(i + 0.5, 0.62)], l + 14);
    fill([pt(i, 1), pt(i + 0.5, 0.62), pt(i - 0.5, 0.62)], l);
  }
  fill(Array.from({ length: 8 }, (_, i) => pt(i + 0.5, 0.62)), 56);
}

export function Liquid() {
  const root = useRef<HTMLElement>(null);
  const ref = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const cv = ref.current!, draw = glass(cv);
    if (!draw) return;
    const scene = document.createElement("canvas"), c = scene.getContext("2d", { alpha: false })!;
    const boxes = new Float32Array(16), radii = new Float32Array(4);
    let W = 0, H = 0, dpr = 1, id = 0, seen = false, held = false;
    let x = 0, y = 0, tx = 0, ty = 0, vx = 0, vy = 0, idle = 0;
    let start: { x: number; y: number; t: number } | null = null;

    const size = () => {
      dpr = Math.min(devicePixelRatio, 1.6);
      W = cv.width = scene.width = Math.round(cv.clientWidth * dpr);
      H = cv.height = scene.height = Math.round(cv.clientHeight * dpr);
      x = tx = W * 0.5;
      y = ty = H * 0.45;
    };

    const frame = (ms: number) => {
      const t = calm ? 3 : ms / 1000;
      const r = root.current!.getBoundingClientRect();
      const pr = (innerHeight - r.top) / (innerHeight + r.height);
      c.fillStyle = "#0b1622";
      c.fillRect(0, 0, W, H);
      const m = Math.min(W, H);
      STONES.forEach(([sx, sy, sr, h], i) =>
        stone(c, sx * W + Math.sin(t * 0.3 + i) * m * 0.02, sy * H + (0.5 - pr) * m * (0.1 + sr * 0.7), sr * m, h, t * 0.05 * (i % 2 ? 1 : -1) + i));
      const fs = Math.min(W * 0.3, H * 0.22);
      c.font = `600 ${fs}px "Geist Variable", system-ui`;
      c.textBaseline = "middle";
      c.fillStyle = "#f4f3ef";
      WORDS.forEach((w, i) => {
        const s = `${w}  ${w}  ${w}  ${w}  ${w}  `, one = c.measureText(`${w}  `).width;
        const off = (((pr * W * 1.1 + t * 18 * dpr) % one) + one) % one;
        c.fillText(s, i % 2 ? off - one : -off, H * (0.22 + i * 0.27));
      });

      const a = Math.min(W * 0.24, H * 0.14);
      if (!held && (idle += 1) > 90 && !calm) {
        tx = W * (0.5 + 0.22 * Math.sin(t * 0.45));
        ty = H * (0.48 + 0.2 * Math.sin(t * 0.31));
      }
      vx = (vx + (tx - x) * 0.09) * 0.72;
      vy = (vy + (ty - y) * 0.09) * 0.72;
      x += vx;
      y += vy;
      const sq = Math.max(-0.22, Math.min(0.22, (Math.abs(vx) - Math.abs(vy)) / (a * 0.9)));
      const set = (i: number, cx: number, cy: number, hw: number, hh: number, rr: number) => {
        boxes.set([cx, cy, hw, hh], i * 4);
        radii[i] = rr;
      };
      set(0, x, y, a * (1 + sq), a * (1 - sq), a * (1 - Math.abs(sq)));
      const k = t * 0.7;
      set(1, x + Math.cos(k) * a * (1.35 + 0.45 * Math.sin(t * 0.9)), y + Math.sin(k) * a * (1.35 + 0.45 * Math.sin(t * 0.9)), a * 0.34, a * 0.34, a * 0.34);
      set(2, W * 0.5 + Math.sin(t * 0.22) * W * 0.18, H * 0.8 + Math.cos(t * 0.35) * H * 0.04, a * 1.35, a * 0.42, a * 0.42);
      set(3, W * (0.78 + 0.05 * Math.sin(t * 0.5)), H * (0.26 + 0.07 * Math.cos(t * 0.4)), a * 0.5, a * 0.5, a * 0.26);
      draw(scene, boxes, radii, dpr);
      if (seen && !calm) id = requestAnimationFrame(frame);
    };
    const paint = () => {
      cancelAnimationFrame(id);
      id = requestAnimationFrame(frame);
    };

    const at = (cx: number, cy: number) => {
      const r = cv.getBoundingClientRect();
      return [(cx - r.left) * dpr, (cy - r.top) * dpr];
    };
    const near = (cx: number, cy: number, reach: number) => {
      const [a, b] = at(cx, cy);
      return Math.hypot(a - x, b - y) < Math.min(W * 0.24, H * 0.14) * reach;
    };
    const aim = (cx: number, cy: number) => {
      [tx, ty] = at(cx, cy);
      idle = -150;
      if (calm) paint();
    };
    const down = (e: PointerEvent) => {
      if (e.pointerType === "touch" || !near(e.clientX, e.clientY, 1.3)) return;
      held = true;
      cv.setPointerCapture(e.pointerId);
    };
    const move = (e: PointerEvent) => e.pointerType === "mouse" && aim(e.clientX, e.clientY);
    const up = () => {
      held = false;
      start = null;
    };
    const grab = (e: TouchEvent) => {
      const p = e.touches[0];
      held = false;
      start = near(p.clientX, p.clientY, 1) ? { x: p.clientX, y: p.clientY, t: e.timeStamp } : null;
    };
    const drag = (e: TouchEvent) => {
      const p = e.touches[0];
      if (start) {
        held = Math.abs(p.clientX - start.x) > Math.abs(p.clientY - start.y) || e.timeStamp - start.t > 150;
        start = null;
      }
      if (!held) return;
      e.preventDefault();
      aim(p.clientX, p.clientY);
    };

    size();
    const io = new IntersectionObserver(([e]) => {
      seen = e.isIntersecting;
      if (seen) paint();
    });
    io.observe(cv);
    const ro = new ResizeObserver(() => {
      if (Math.round(cv.clientWidth * dpr) !== W) size();
      paint();
    });
    ro.observe(cv);
    document.fonts.ready.then(paint);
    cv.addEventListener("pointerdown", down);
    cv.addEventListener("pointermove", move);
    cv.addEventListener("pointerup", up);
    cv.addEventListener("pointercancel", up);
    cv.addEventListener("touchstart", grab, { passive: false });
    cv.addEventListener("touchmove", drag, { passive: false });
    cv.addEventListener("touchend", up);
    cv.addEventListener("touchcancel", up);
    return () => {
      cancelAnimationFrame(id);
      io.disconnect();
      ro.disconnect();
      cv.removeEventListener("pointerdown", down);
      cv.removeEventListener("pointermove", move);
      cv.removeEventListener("pointerup", up);
      cv.removeEventListener("pointercancel", up);
      cv.removeEventListener("touchstart", grab);
      cv.removeEventListener("touchmove", drag);
      cv.removeEventListener("touchend", up);
      cv.removeEventListener("touchcancel", up);
    };
  }, []);

  return (
    <section ref={root} aria-label="Select, patch, install" className="px-3 py-6 md:px-5">
      <div className="relative mx-auto h-[78vh] min-h-[460px] max-w-6xl overflow-hidden rounded-[36px] bg-[#0b1622]" style={{ height: "78svh" }}>
        <canvas ref={ref} className="block h-full w-full select-none" style={{ WebkitTouchCallout: "none" }} />
        <p className="pointer-events-none absolute inset-x-0 bottom-4 text-center text-sm text-white/70">Move the glass</p>
      </div>
    </section>
  );
}
