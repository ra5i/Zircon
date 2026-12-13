import { CSSProperties, PointerEvent, useRef, useState } from "react";
import { Tabs } from "./Tabs";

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
  { tab: "MCP", n: "Zircon MCP", v: "0.0.4", d: "Let your Mac inspect your iPhone", i: "mcp", to: rel + "zircon-mcp-v0.0.3", cta: "Download", has: ["Read screens and classes", "Trace method calls", "Off until you allow it"] },
  { tab: "Rapid Shots", n: "Rapid Shots", v: "1.0.1", d: "Screenshots with no wait", i: "shots", to: rel + "rapid-shots-v1.0", cta: "Download", has: ["One screenshot after another", "No thumbnail in the way"] },
];

const TABS = LIST.map((x) => x.tab);
ICONS.forEach((n) => { new Image().src = `./pkg/${n}.png`; });

export function Packages() {
  const [[at, dir], setAt] = useState([0, 0]);
  const body = useRef<HTMLDivElement>(null);
  const swipe = useRef<{ x: number; y: number; on: boolean } | null>(null);
  const p = LIST[at];
  const go = (i: number) => setAt(([was]) => (i === was ? [was, 0] : [i, Math.sign(i - was)]));

  const down = (e: PointerEvent) => {
    if (e.pointerType !== "mouse" && !(e.target as Element).closest("a")) swipe.current = { x: e.clientX, y: e.clientY, on: false };
  };
  const move = (e: PointerEvent<HTMLElement>) => {
    spot(e);
    const s = swipe.current;
    if (!s) return;
    const dx = e.clientX - s.x;
    if (!s.on) {
      if (Math.abs(dx) < 10 || Math.abs(dx) < Math.abs(e.clientY - s.y)) return;
      s.on = true;
      e.currentTarget.setPointerCapture(e.pointerId);
    }
    const end = (dx > 0 && at === 0) || (dx < 0 && at === LIST.length - 1);
    body.current!.style.transition = "none";
    body.current!.style.transform = `translate3d(${dx * (end ? 0.15 : 0.55)}px,0,0)`;
  };
  const up = (e: PointerEvent) => {
    const s = swipe.current;
    swipe.current = null;
    if (!s?.on) return;
    body.current!.style.transition = "transform .45s cubic-bezier(.3,1.4,.45,1)";
    body.current!.style.transform = "";
    const dx = e.clientX - s.x;
    if (e.type === "pointerup" && Math.abs(dx) > 60) go(Math.min(LIST.length - 1, Math.max(0, at - Math.sign(dx))));
  };
  const n = (i: number) => ({ "--n": i }) as CSSProperties;

  return (
    <section id="packages" className="mx-auto max-w-6xl scroll-mt-20 px-5 py-14 md:py-24">
      <h2 className="mb-6 text-[clamp(2.25rem,8vw,4.5rem)] font-semibold leading-[1.05] tracking-[-0.04em] md:mb-10">In the source</h2>
      <Tabs list={TABS} at={at} pick={go} />
      <div id="panel" role="tabpanel" aria-labelledby={`tab-${at}`} onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up} className="group relative mt-4 touch-pan-y overflow-hidden rounded-[32px] border border-fg/10 bg-card">
        <span aria-hidden className="pointer-events-none absolute inset-0 opacity-0 transition-opacity duration-300 group-hover:opacity-100" style={{ background: "radial-gradient(360px circle at var(--x) var(--y), rgb(var(--fg) / 0.06), transparent 70%)" }} />
        <div ref={body}>
          <div key={p.n} style={{ "--dir": dir } as CSSProperties} className="relative grid min-h-[430px] content-between gap-8 p-6 md:min-h-[360px] md:grid-cols-[1.3fr_1fr] md:p-12">
            <div className="flex flex-col items-start">
              <div className="pop relative mb-6 h-[88px] w-[88px]">
                <img src={`./pkg/${p.i}.png`} width={88} height={88} alt="" decoding="sync" className="rounded-[22px]" />
              </div>
              <h3 className="rise text-[clamp(2.25rem,6.5vw,3.75rem)] font-semibold leading-[1.1] tracking-[-0.04em]" translate="no">{p.n}</h3>
              <p className="rise mt-2 text-lg text-dim" style={n(1)}>{p.d}</p>
              <p className="rise mt-6 flex items-center gap-4" style={n(2)}>
                <a href={p.to} className="btn bg-fg text-bg">{p.cta}</a>
                <span className="font-mono text-sm text-dim">{p.v}</span>
              </p>
            </div>
            <ul className="self-end">
              {p.has.map((h, i) => <li key={h} className="rise border-t border-fg/10 py-4 text-[17px]" style={n(i + 3)}>{h}</li>)}
            </ul>
          </div>
        </div>
      </div>
    </section>
  );
}
