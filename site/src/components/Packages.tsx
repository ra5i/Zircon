import { CSSProperties, PointerEvent, useRef, useState } from "react";
import { kind } from "../env";
import { usePkgs } from "../pkgs";
import { Tabs } from "./Tabs";

type Pkg = { id: string; n: string; d: string; i: string; tab: string; os: string; has: string[] };

const spot = (e: PointerEvent<HTMLElement>) => {
  const r = e.currentTarget.getBoundingClientRect();
  e.currentTarget.style.setProperty("--x", `${e.clientX - r.left}px`);
  e.currentTarget.style.setProperty("--y", `${e.clientY - r.top}px`);
};

const LIST: Pkg[] = [
  { tab: "Zircon", id: "com.ra5i.zircon", n: "Zircon", d: "Run newer apps on older iOS", i: "zircon", os: "iOS 16", has: ["Select an app", "Patch it on the iPhone", "Install the copy"] },
  { tab: "Libraries", id: "com.ra5i.zircon-libraries", n: "Zircon Libraries", d: "What patched apps need", i: "zircon", os: "iOS 16", has: ["Missing system frameworks", "App profiles", "Updates on its own"] },
  { tab: "RC", id: "com.ra5i.zircon-rc", n: "Zircon RC", d: "Control your iPhone from a computer", i: "rc", os: "iOS 16 and later", has: ["Screen on your Mac or PC", "Mouse and keyboard", "USB or Wi-Fi"] },
  { tab: "MCP", id: "com.ra5i.zircon-ai", n: "Zircon MCP", d: "Let your Mac inspect your iPhone", i: "mcp", os: "iOS 16 and later, with Zircon RC", has: ["Read screens and classes", "Trace method calls", "Off until you allow it"] },
  { tab: "Rapid Shots", id: "com.ra5i.rapidshots", n: "Rapid Shots", d: "Screenshots with no wait", i: "shots", os: "iOS 15 and later", has: ["One screenshot after another", "A delay setting in Settings"] },
];

const TABS = LIST.map((x) => x.tab);

export function Packages({ src }: { src: string }) {
  const [[at, dir], setAt] = useState([0, 0]);
  const body = useRef<HTMLDivElement>(null);
  const swipe = useRef<{ x: number; y: number; on: boolean } | null>(null);
  const all = usePkgs();
  const p = LIST[at], info = all[p.id];
  const go = (i: number) => setAt(([was]) => (i === was ? [was, 0] : [i, Math.sign(i - was)]));
  const phone = kind === "iphone" || kind === "ipad";

  const down = (e: PointerEvent) => {
    if (e.pointerType !== "mouse" && !(e.target as Element).closest("a")) swipe.current = { x: e.clientX, y: e.clientY, on: false };
  };
  const move = (e: PointerEvent<HTMLElement>) => {
    if (e.pointerType === "mouse") spot(e);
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
    <section id="packages" aria-labelledby="packages-title" className="mx-auto max-w-6xl scroll-mt-20 px-5 py-14 md:py-24">
      <h2 id="packages-title" className="mb-6 text-[clamp(2.25rem,8vw,4.5rem)] font-semibold leading-[1.05] tracking-[-0.04em] md:mb-10">In the source</h2>
      <Tabs list={TABS} at={at} pick={go} />
      <div id="panel" role="tabpanel" aria-labelledby={`tab-${at}`} onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up} className="group relative mt-4 touch-pan-y overflow-hidden rounded-[32px] border border-fg/10 bg-card">
        <span aria-hidden data-skip className="pointer-events-none absolute inset-0 opacity-0 transition-opacity duration-300 group-hover:opacity-100" style={{ background: "radial-gradient(360px circle at var(--x) var(--y), rgb(var(--fg) / 0.06), transparent 70%)" }} />
        <div ref={body} data-move>
          <div key={p.n} style={{ "--dir": dir } as CSSProperties} className="relative grid min-h-[470px] content-between gap-8 p-6 md:min-h-[380px] md:grid-cols-[1.3fr_1fr] md:p-12">
            <div className="flex flex-col items-start">
              <div className="pop relative mb-6 h-[88px] w-[88px]">
                <img src={`./pkg/${p.i}.png`} width={88} height={88} alt="" decoding="async" className="rounded-[22px]" />
              </div>
              <h3 className="rise text-[clamp(2.25rem,6.5vw,3.75rem)] font-semibold leading-[1.1] tracking-[-0.04em]" translate="no">{p.n}</h3>
              <p className="rise mt-2 text-lg text-dim" style={n(1)}>{p.d}</p>
              <p className="rise mt-6 flex flex-wrap items-center gap-x-4 gap-y-2" style={n(2)}>
                {phone ? (
                  <>
                    <a href={`sileo://source/${src}`} className="btn bg-fg text-bg">Add to Sileo</a>
                    <a href={`zbra://sources/add/${src}`} className="btn border border-fg/10 bg-fg/5">Add to Zebra</a>
                  </>
                ) : <a href={`./${info.deb}`} download className="btn bg-fg text-bg">Download .deb</a>}
                <span className="font-mono text-sm tabular-nums text-dim">{info.v}</span>
              </p>
              <p className="rise mt-3 text-pretty text-[13px] leading-relaxed text-dim" style={n(2)}>
                {[p.os, phone ? `Then search for ${p.n}` : "", phone ? "" : "The download is the rootless build", info.untested ? `Not yet tested on ${info.untested}` : ""].filter(Boolean).join(". ")}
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
