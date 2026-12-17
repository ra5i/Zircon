import { KeyboardEvent, PointerEvent, useEffect, useLayoutEffect, useRef, useState } from "react";
import { seg } from "../glass";
import { calm, gsap } from "../motion";
import type { Paintable } from "../glassbar";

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
    const el = box.current!, c3 = cv.current!, gl = seg(c3);
    if (!gl) return setFlat(true);
    const mask = document.createElement("canvas"), c = mask.getContext("2d", { alpha: false })!;
    const dark = matchMedia("(prefers-color-scheme: dark)");
    const o = s.current;
    let dpr = 1, cy = 0, half = 0, wide: number[] = [];
    const setup = () => {
      const W = el.offsetWidth + PAD * 2, H = el.offsetHeight + PAD * 2, all = tabs();
      dpr = Math.min(devicePixelRatio, 3);
      c3.width = mask.width = Math.round(W * dpr);
      c3.height = mask.height = Math.round(H * dpr);
      c3.style.width = `${W}px`;
      c3.style.height = `${H}px`;
      cy = H / 2;
      half = all[0].offsetHeight / 2;
      wide = all.map((b) => b.offsetWidth);
      const font = getComputedStyle(all[0]);
      c.setTransform(dpr, 0, 0, dpr, 0, 0);
      c.fillStyle = "#000";
      c.fillRect(0, 0, W, H);
      c.fillStyle = "#fff";
      c.font = `500 ${font.fontSize} ${font.fontFamily}`;
      c.textAlign = "center";
      c.textBaseline = "middle";
      all.forEach((b) => c.fillText(b.textContent!, PAD + 1 + b.offsetLeft + b.offsetWidth / 2, cy + 0.5));
      gl.text(mask);
      const css = getComputedStyle(document.documentElement);
      const rgb = (n: string) => css.getPropertyValue(n).trim().split(/\s+/).map(Number);
      const bg = rgb("--bg"), card = rgb("--card"), fg = rgb("--fg"), dim = rgb("--dim");
      const mix = (t: number) => bg.map((v, i) => v + (fg[i] - v) * t);
      gl.look([bg, mix(0.07), dark.matches ? mix(0.13) : card, fg, dim],
        [(W / 2) * dpr, cy * dpr, (el.offsetWidth / 2) * dpr, (el.offsetHeight / 2) * dpr], dpr);
    };
    let queued = 0;
    const render = () => {
      queued = 0;
      const x = PAD + 1 + (o.l + o.r) / 2, w = o.r - o.l;
      const stretch = Math.max(0, w - wide[now.current]);
      const h = half * (1 + 0.22 * o.lift - Math.min(0.2, stretch / 700));
      gl.draw([x * dpr, cy * dpr, (w / 2) * (1 + 0.04 * o.lift) * dpr, h * dpr], [x * dpr, cy * dpr, (w / 2) * dpr, half * dpr], o.lift);
    };
    o.paint = () => { queued ||= requestAnimationFrame(render); };
    (c3 as Paintable).paint = (g, x, y, w, h) => {
      const css = getComputedStyle(document.documentElement);
      const rgb = (n: string, t = 1) => `rgba(${css.getPropertyValue(n).trim().split(/\s+/).join(",")},${t})`;
      const all = tabs(), font = getComputedStyle(all[0]), mid = y + h / 2;
      const pill = (l: number, wide: number, tall: number, color: string) => {
        const r = tall / 2;
        g.beginPath();
        g.arc(l + r, mid, r, Math.PI / 2, Math.PI * 1.5);
        g.arc(l + wide - r, mid, r, -Math.PI / 2, Math.PI / 2);
        g.closePath();
        g.fillStyle = color;
        g.fill();
      };
      pill(x + PAD, w - PAD * 2, h - PAD * 2, rgb("--fg", 0.07));
      pill(x + PAD + 1 + o.l, o.r - o.l, half * 2, rgb("--fg", 0.09));
      g.font = `500 ${font.fontSize} ${font.fontFamily}`;
      g.textAlign = "center";
      g.textBaseline = "middle";
      all.forEach((t, i) => {
        g.fillStyle = rgb(i === now.current ? "--fg" : "--dim");
        g.fillText(t.textContent!, x + PAD + 1 + t.offsetLeft + t.offsetWidth / 2, mid);
      });
      g.textAlign = "left";
      g.textBaseline = "alphabetic";
    };
    const fit = () => {
      setup();
      const [x, w] = goal(now.current);
      o.l = x - w / 2;
      o.r = x + w / 2;
      render();
    };
    const theme = () => { setup(); render(); };
    const lost = () => setFlat(true);
    const ro = new ResizeObserver(fit);
    ro.observe(el);
    fit();
    document.fonts.ready.then(fit);
    dark.addEventListener("change", theme);
    c3.addEventListener("webglcontextlost", lost);
    return () => {
      cancelAnimationFrame(queued);
      o.paint = () => {};
      ro.disconnect();
      dark.removeEventListener("change", theme);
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
      <div ref={box} role="tablist" onKeyDown={key} onPointerDown={down} onPointerMove={slide} onPointerUp={drop} onPointerCancel={drop} className="relative my-2 flex w-max select-none gap-1 rounded-full border border-transparent p-1">
        {!flat && <canvas ref={cv} aria-hidden className="pointer-events-none absolute left-[-9px] top-[-9px]" />}
        {list.map((t, i) => (
          <button key={t} id={`tab-${i}`} role="tab" aria-selected={at === i} aria-controls="panel" tabIndex={at === i ? 0 : -1} onClick={() => pick(i)} style={{ touchAction: at === i ? "none" : "auto" }}
            className={`relative z-10 whitespace-nowrap rounded-full px-2.5 py-2.5 text-[13px] font-medium md:px-6 md:text-sm ${flat ? (at === i ? "bg-card text-fg" : "text-dim") : "text-transparent"}`}>
            {t}
          </button>
        ))}
      </div>
    </div>
  );
}
