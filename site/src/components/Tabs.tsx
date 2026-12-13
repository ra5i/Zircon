import { KeyboardEvent, PointerEvent, useEffect, useLayoutEffect, useRef, useState } from "react";
import { glass } from "../glass";
import { calm, gsap } from "../motion";

const PAD = 8;

export function Tabs({ list, at, pick }: { list: string[]; at: number; pick: (i: number) => void }) {
  const box = useRef<HTMLDivElement>(null);
  const cv = useRef<HTMLCanvasElement>(null);
  const [flat, setFlat] = useState(false);
  const s = useRef({ l: 0, r: 0, lift: 0, paint: () => {} });
  const drag = useRef<{ from: number; moved: boolean } | null>(null);
  const now = useRef(at);
  now.current = at;

  const tabs = () => [...box.current!.querySelectorAll("button")];
  const move = (x: number, w: number, time: number) => {
    const o = s.current, d = calm ? 0 : time, up = () => o.paint(), right = x > (o.l + o.r) / 2;
    const edge = (v: object, lead: boolean) => gsap.to(o, { ...v, duration: lead ? d * 0.8 : d, ease: lead ? "power2.out" : "power2.inOut", overwrite: "auto", onUpdate: up, onComplete: up });
    edge({ r: x + w / 2 }, right);
    edge({ l: x - w / 2 }, !right);
  };
  const lift = (v: number, time = 0.3, delay = 0) => gsap.to(s.current, { lift: calm ? 0 : v, duration: calm ? 0 : time, delay, ease: "power2.out", overwrite: "auto", onUpdate: () => s.current.paint() });
  const goal = (i: number) => {
    const b = tabs()[i];
    return [b.offsetLeft + b.offsetWidth / 2, b.offsetWidth];
  };

  useEffect(() => {
    const el = box.current!, c3 = cv.current!, draw = glass(c3);
    if (!draw) return setFlat(true);
    const scene = document.createElement("canvas"), c = scene.getContext("2d", { alpha: false })!;
    const dark = matchMedia("(prefers-color-scheme: dark)");
    const o = s.current;
    let id = 0, dpr = 1;
    const render = () => {
      id = 0;
      const W = el.offsetWidth + PAD * 2, H = el.offsetHeight + PAD * 2;
      dpr = Math.min(devicePixelRatio, 3);
      const pw = Math.round(W * dpr), ph = Math.round(H * dpr);
      if (c3.width !== pw || c3.height !== ph) {
        c3.width = scene.width = pw;
        c3.height = scene.height = ph;
        c3.style.width = `${W}px`;
        c3.style.height = `${H}px`;
      }
      const css = getComputedStyle(document.documentElement);
      const rgb = (n: string) => css.getPropertyValue(n).trim().split(/\s+/).map(Number);
      const bg = rgb("--bg"), card = rgb("--card"), fg = rgb("--fg"), dim = rgb("--dim");
      const mix = (a: number[], b: number[], t: number, al = 1) => `rgba(${a.map((v, i) => Math.round(v + (b[i] - v) * t)).join(",")},${al})`;
      const pill = (x: number, y: number, w: number, h: number) => {
        const r = h / 2;
        c.beginPath();
        c.moveTo(x + r, y);
        c.arcTo(x + w, y, x + w, y + h, r);
        c.arcTo(x + w, y + h, x, y + h, r);
        c.arcTo(x, y + h, x, y, r);
        c.arcTo(x, y, x + w, y, r);
        c.fill();
      };
      c.setTransform(dpr, 0, 0, dpr, 0, 0);
      c.fillStyle = mix(bg, bg, 0);
      c.fillRect(0, 0, W, H);
      c.fillStyle = mix(bg, fg, 0.07);
      pill(PAD, PAD, el.offsetWidth, el.offsetHeight);
      const all = tabs(), cy = H / 2, half = all[0].offsetHeight / 2, edge = PAD + 1;
      const x = (o.l + o.r) / 2, w = o.r - o.l;
      c.fillStyle = dark.matches ? mix(bg, fg, 0.2, 1 - o.lift) : mix(card, card, 0, 1 - o.lift);
      pill(edge + o.l, cy - half, w, half * 2);
      const font = getComputedStyle(all[0]);
      c.font = `500 ${font.fontSize} ${font.fontFamily}`;
      c.textAlign = "center";
      c.textBaseline = "middle";
      all.forEach((b) => {
        const mid = b.offsetLeft + b.offsetWidth / 2;
        const over = Math.max(0, 1 - Math.abs(mid - x) / b.offsetWidth);
        c.fillStyle = mix(dim, fg, over);
        c.fillText(b.textContent!, edge + mid, cy + 0.5);
      });
      const stretch = Math.max(0, w - all[now.current].offsetWidth);
      const h = half * (1 + 0.22 * o.lift - Math.min(0.2, stretch / 700));
      draw(scene, [(edge + x) * dpr, cy * dpr, (w / 2) * (1 + 0.04 * o.lift) * dpr, h * dpr], o.lift, dpr);
    };
    o.paint = () => { id ||= requestAnimationFrame(render); };
    const fit = () => {
      const [x, w] = goal(now.current);
      o.l = x - w / 2;
      o.r = x + w / 2;
      o.paint();
    };
    const lost = () => setFlat(true);
    const ro = new ResizeObserver(fit);
    ro.observe(el);
    fit();
    document.fonts.ready.then(fit);
    dark.addEventListener("change", o.paint);
    c3.addEventListener("webglcontextlost", lost);
    return () => {
      cancelAnimationFrame(id);
      id = 0;
      o.paint = () => {};
      ro.disconnect();
      dark.removeEventListener("change", o.paint);
      c3.removeEventListener("webglcontextlost", lost);
    };
  }, []);

  const first = useRef(true);
  useLayoutEffect(() => {
    const [x, w] = goal(at);
    const scroll = box.current!.parentElement!, b = tabs()[at];
    if (first.current) {
      first.current = false;
      return;
    }
    scroll.scrollTo({ left: b.offsetLeft + b.offsetWidth / 2 - scroll.clientWidth / 2, behavior: calm ? "auto" : "smooth" });
    lift(1, 0.18);
    move(x, w, 0.55);
    lift(0, 0.45, 0.45);
  }, [at]);

  const down = (e: PointerEvent) => {
    if (e.button || !tabs()[at].contains(e.target as Node)) return;
    drag.current = { from: e.clientX, moved: false };
    lift(1);
  };
  const slide = (e: PointerEvent) => {
    const d = drag.current;
    if (!d || (!d.moved && Math.abs(e.clientX - d.from) < 6)) return;
    if (!d.moved) box.current!.setPointerCapture(e.pointerId);
    d.moved = true;
    const w = goal(at)[1], r = box.current!.getBoundingClientRect();
    move(gsap.utils.clamp(w / 2 + 4, r.width - w / 2 - 4, e.clientX - r.left), w, 0.3);
  };
  const drop = (e: PointerEvent) => {
    const d = drag.current;
    if (!d) return;
    drag.current = null;
    lift(0, 0.45);
    if (!d.moved) return;
    const x = e.clientX - box.current!.getBoundingClientRect().left;
    const far = tabs().map((b) => Math.abs(b.offsetLeft + b.offsetWidth / 2 - x));
    const next = far.indexOf(Math.min(...far));
    if (next !== at) return pick(next);
    const [gx, gw] = goal(at);
    move(gx, gw, 0.5);
  };
  const key = (e: KeyboardEvent) => {
    const step = e.key === "ArrowRight" ? 1 : e.key === "ArrowLeft" ? -1 : 0;
    if (!step) return;
    e.preventDefault();
    const next = (at + step + list.length) % list.length;
    pick(next);
    tabs()[next].focus();
  };

  return (
    <div className="-mx-5 overflow-x-auto px-5 [scrollbar-width:none]">
      <div ref={box} role="tablist" onKeyDown={key} onPointerDown={down} onPointerMove={slide} onPointerUp={drop} onPointerCancel={drop} className="relative my-2 flex w-max select-none gap-1 rounded-full border border-transparent bg-fg/[0.07] p-1">
        {!flat && <canvas ref={cv} aria-hidden className="pointer-events-none absolute left-[-9px] top-[-9px]" />}
        {list.map((t, i) => (
          <button key={t} id={`tab-${i}`} role="tab" aria-selected={at === i} aria-controls="panel" tabIndex={at === i ? 0 : -1} onClick={() => pick(i)} style={{ touchAction: at === i ? "none" : "auto" }}
            className={`relative z-10 whitespace-nowrap rounded-full px-4 py-2.5 text-sm font-medium md:px-6 ${flat ? (at === i ? "bg-card text-fg" : "text-dim") : "text-transparent"}`}>
            {t}
          </button>
        ))}
      </div>
    </div>
  );
}
