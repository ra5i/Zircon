import { KeyboardEvent, PointerEvent, useLayoutEffect, useRef, useState } from "react";
import { calm, gsap } from "../motion";

type Pkg = { n: string; v: string; d: string; i: string; tab: string; has: string[]; to: string; cta: string };

const rel = "https://github.com/ra5i/Zircon/releases/tag/";
const spot = (e: PointerEvent<HTMLElement>) => {
  const r = e.currentTarget.getBoundingClientRect();
  e.currentTarget.style.setProperty("--x", `${e.clientX - r.left}px`);
  e.currentTarget.style.setProperty("--y", `${e.clientY - r.top}px`);
};

const ICONS = ["zircon", "rc", "mcp", "shots"];

const LIST: Pkg[] = [
  { tab: "Zircon", n: "Zircon", v: "0.0.2", d: "Run newer apps on older iOS", i: "zircon", to: rel + "v0.0.2", cta: "Download", has: ["Select an app", "Patch it on the iPhone", "Install the copy"] },
  { tab: "Libraries", n: "Zircon Libraries", v: "0.0.5", d: "What patched apps need", i: "zircon", to: rel + "v0.0.2", cta: "Download", has: ["Missing system frameworks", "App profiles", "Updates on its own"] },
  { tab: "RC", n: "Zircon RC", v: "0.1.1", d: "Control your iPhone from a computer", i: "rc", to: rel + "zircon-rc-v0.1.1", cta: "Download", has: ["Screen on your Mac or PC", "Mouse and keyboard", "USB or Wi-Fi"] },
  { tab: "MCP", n: "Zircon MCP", v: "0.0.3", d: "Let your Mac inspect your iPhone", i: "mcp", to: rel + "zircon-mcp-v0.0.3", cta: "Download", has: ["Read screens and classes", "Trace method calls", "Off until you allow it"] },
  { tab: "Rapid Shots", n: "Rapid Shots", v: "1.0", d: "Screenshots with no wait", i: "shots", to: rel + "rapid-shots-v1.0", cta: "Download", has: ["One screenshot after another", "No thumbnail in the way"] },
];

export function Packages() {
  const root = useRef<HTMLElement>(null);
  const tabs = useRef<HTMLDivElement>(null);
  const pill = useRef<HTMLSpanElement>(null);
  const [at, setAt] = useState(0);
  const copy = useRef<HTMLSpanElement>(null);
  const drag = useRef<{ from: number; moved: boolean } | null>(null);
  const p = LIST[at];

  const bend = () => {
    const el = pill.current!, x = Number(gsap.getProperty(el, "x")), w = el.offsetWidth;
    copy.current!.style.width = `${tabs.current!.offsetWidth}px`;
    copy.current!.style.transformOrigin = `${x + w / 2}px 50%`;
    copy.current!.style.transform = `translateX(${-x}px) scale(1.14)`;
  };
  const lift = (up: boolean) => gsap.to(pill.current, { scaleX: up ? 1.14 : 1, scaleY: up ? 1.3 : 1, duration: calm ? 0 : 0.5, ease: up ? "expo.out" : "elastic.out(1, 0.45)" });
  const down = (e: PointerEvent) => {
    const b = tabs.current!.querySelectorAll("button")[at];
    if (e.button || !b.contains(e.target as Node)) return;
    drag.current = { from: e.clientX, moved: false };
    lift(true);
  };
  const slide = (e: PointerEvent) => {
    const d = drag.current;
    if (!d) return;
    if (!d.moved && Math.abs(e.clientX - d.from) < 6) return;
    if (!d.moved) tabs.current!.setPointerCapture(e.pointerId);
    d.moved = true;
    const w = pill.current!.offsetWidth, box = tabs.current!.getBoundingClientRect();
    gsap.to(pill.current, { x: gsap.utils.clamp(4, box.width - w - 4, e.clientX - box.left - w / 2), duration: 0.18, ease: "power2.out", onUpdate: bend, overwrite: "auto" });
  };
  const drop = (e: PointerEvent) => {
    const d = drag.current;
    if (!d) return;
    drag.current = null;
    lift(false);
    if (!d.moved) return;
    const x = e.clientX - tabs.current!.getBoundingClientRect().left;
    const all = [...tabs.current!.querySelectorAll("button")];
    const next = all.reduce((best, b, i) => Math.abs(b.offsetLeft + b.offsetWidth / 2 - x) < Math.abs(all[best].offsetLeft + all[best].offsetWidth / 2 - x) ? i : best, 0);
    if (next === at) gsap.to(pill.current, { x: all[at].offsetLeft, width: all[at].offsetWidth, duration: 0.5, ease: "expo.out", onUpdate: bend });
    else setAt(next);
  };

  useLayoutEffect(() => {
    const move = () => {
      const b = tabs.current!.querySelectorAll("button")[at];
      gsap.to(pill.current, { x: b.offsetLeft, width: b.offsetWidth, duration: calm ? 0 : 0.6, ease: "expo.out", onUpdate: bend, onComplete: bend });
      tabs.current!.parentElement!.scrollTo({ left: b.offsetLeft - 60, behavior: calm ? "auto" : "smooth" });
    };
    move();
    const ro = new ResizeObserver(move);
    ro.observe(tabs.current!);
    if (calm) return () => ro.disconnect();
    const cx = gsap.context(() => {
      gsap.fromTo(".part", { y: 26, opacity: 0 }, { y: 0, opacity: 1, duration: 0.6, ease: "expo.out", stagger: 0.05 });
      gsap.fromTo(".icon", { scale: 0.9 }, { scale: 1, duration: 0.5, ease: "expo.out" });
    }, root);
    return () => { ro.disconnect(); cx.revert(); };
  }, [at]);

  const key = (e: KeyboardEvent) => {
    const step = e.key === "ArrowRight" ? 1 : e.key === "ArrowLeft" ? -1 : 0;
    if (!step) return;
    e.preventDefault();
    const next = (at + step + LIST.length) % LIST.length;
    setAt(next);
    tabs.current!.querySelectorAll("button")[next].focus();
  };

  return (
    <section ref={root} id="packages" className="mx-auto max-w-6xl scroll-mt-20 px-5 py-14 md:py-24">
      <h2 className="mb-6 text-4xl font-semibold tracking-[-0.04em] md:mb-10 md:text-7xl">In the source</h2>
      <div className="-mx-5 overflow-x-auto px-5 [scrollbar-width:none]">
        <div ref={tabs} role="tablist" onKeyDown={key} onPointerDown={down} onPointerMove={slide} onPointerUp={drop} onPointerCancel={drop} className="relative my-2 flex w-max select-none gap-1 rounded-full border border-fg/10 bg-fg/[0.06] p-1">
          <span ref={pill} aria-hidden className="glass pointer-events-none !absolute bottom-1 left-0 top-1 z-20 overflow-hidden rounded-full !bg-card">
            <span ref={copy} className="absolute -top-1 bottom-[-4px] left-0 flex gap-1 p-1">
              {LIST.map((x) => <span key={x.tab} className="flex items-center whitespace-nowrap px-4 text-sm font-semibold md:px-6">{x.tab}</span>)}
            </span>
          </span>
          {LIST.map((x, i) => (
            <button key={x.tab} id={`tab-${i}`} role="tab" aria-selected={at === i} aria-controls="panel" tabIndex={at === i ? 0 : -1} onClick={() => setAt(i)} style={{ touchAction: at === i ? "none" : "auto" }}
              className="relative z-10 whitespace-nowrap rounded-full px-4 py-2.5 text-sm font-medium text-dim transition-colors duration-200 hover:text-fg md:px-6">
              {x.tab}
            </button>
          ))}
        </div>
      </div>
      <div id="panel" role="tabpanel" aria-labelledby={`tab-${at}`} onPointerMove={spot} className="group relative mt-4 grid min-h-[430px] content-between gap-8 overflow-hidden rounded-[32px] border border-fg/10 bg-card p-6 md:min-h-[360px] md:grid-cols-[1.3fr_1fr] md:p-12">
        <span aria-hidden className="pointer-events-none absolute inset-0 opacity-0 transition-opacity duration-300 group-hover:opacity-100" style={{ background: "radial-gradient(360px circle at var(--x) var(--y), rgb(var(--fg) / 0.06), transparent 70%)" }} />
        <div className="relative flex flex-col items-start">
          <div className="icon relative mb-6 h-[88px] w-[88px]">
            {ICONS.map((n) => <img key={n} src={`./pkg/${n}.png`} width={88} height={88} alt="" decoding="sync" className={`absolute inset-0 rounded-[22px] ${n === p.i ? "opacity-100" : "opacity-0"}`} />)}
          </div>
          <h3 className="part text-4xl font-semibold tracking-[-0.04em] md:text-6xl" translate="no">{p.n}</h3>
          <p className="part mt-2 text-lg text-dim">{p.d}</p>
          <p className="part mt-6 flex items-center gap-4">
            <a href={p.to} className="btn bg-fg text-bg">{p.cta}</a>
            <span className="font-mono text-sm text-dim">{p.v}</span>
          </p>
        </div>
        <ul className="relative self-end">
          {p.has.map((h) => <li key={h} className="part border-t border-fg/10 py-4 text-[17px]">{h}</li>)}
        </ul>
      </div>
    </section>
  );
}
