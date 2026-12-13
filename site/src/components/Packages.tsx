import { PointerEvent, useLayoutEffect, useRef } from "react";
import { calm, gsap, ScrollTrigger } from "../motion";

type Pkg = { n: string; v: string; d: string; i: string; span: string; to?: string };

const rel = "https://github.com/ra5i/Zircon/releases/tag/";
const GROUPS: { h: string; list: Pkg[] }[] = [
  {
    h: "Zircon Tweaks",
    list: [
      { n: "Zircon", v: "0.0.1", d: "Patches a decrypted app so it opens on an older iOS", i: "zircon", span: "md:col-span-4", to: rel + "v0.0.1" },
      { n: "Zircon Libraries", v: "0.0.5", d: "The newer iOS calls that patched apps need", i: "zircon", span: "md:col-span-2" },
      { n: "Zircon RC", v: "0.1.1", d: "See and control your iPhone from a Mac or a Windows PC", i: "rc", span: "md:col-span-3", to: rel + "zircon-rc-v0.1.1" },
      { n: "Zircon MCP", v: "0.0.2", d: "Lets a paired Mac read the screen and system state while you build tweaks", i: "mcp", span: "md:col-span-3", to: rel + "zircon-ai-v0.0.1" },
    ],
  },
  { h: "Other Tweaks", list: [{ n: "Rapid Shots", v: "1.0", d: "Every press of the screenshot buttons takes a screenshot", i: "shots", span: "md:col-span-6", to: rel + "rapid-shots-v1.0" }] },
];

const spot = (e: PointerEvent<HTMLElement>) => {
  const r = e.currentTarget.getBoundingClientRect();
  e.currentTarget.style.setProperty("--x", `${e.clientX - r.left}px`);
  e.currentTarget.style.setProperty("--y", `${e.clientY - r.top}px`);
};

export function Packages() {
  const root = useRef<HTMLElement>(null);
  useLayoutEffect(() => {
    if (calm) return;
    const cx = gsap.context(() => {
      gsap.set(".tile", { y: 48, opacity: 0, rotateX: -12, transformPerspective: 900 });
      ScrollTrigger.batch(".tile", { start: "top 92%", once: true, onEnter: (els) => gsap.to(els, { y: 0, opacity: 1, rotateX: 0, duration: 0.8, ease: "expo.out", stagger: 0.08 }) });
    }, root);
    return () => cx.revert();
  }, []);
  return (
    <section ref={root} id="packages" className="mx-auto max-w-6xl scroll-mt-20 px-5 pb-6 pt-14">
      <h2 className="mb-6 text-2xl font-medium tracking-tight md:text-4xl">What is in the source</h2>
      {GROUPS.map((g) => (
        <div key={g.h} className="mb-6">
          <h3 className="mb-3 text-sm text-dim">{g.h}</h3>
          <ul className="grid gap-3 md:grid-cols-6">
            {g.list.map((p) => {
              const Tag = p.to ? "a" : "div";
              return (
                <li key={p.n} className={`tile ${p.span}`}>
                  <Tag href={p.to} onPointerMove={spot} className="group relative flex h-full items-center gap-4 overflow-hidden rounded-3xl border border-fg/10 bg-card p-4 md:p-6">
                    <span aria-hidden className="pointer-events-none absolute inset-0 opacity-0 transition-opacity duration-300 group-hover:opacity-100" style={{ background: "radial-gradient(240px circle at var(--x) var(--y), rgb(var(--fg) / 0.07), transparent 70%)" }} />
                    <img src={`./pkg/${p.i}.png`} width={52} height={52} alt="" className="rounded-xl" />
                    <span className="min-w-0 flex-1">
                      <span className="flex items-baseline gap-2">
                        <b className="font-medium" translate="no">{p.n}</b>
                        <span className="font-mono text-xs text-dim">{p.v}</span>
                      </span>
                      <span className="mt-0.5 block text-sm leading-snug text-dim">{p.d}</span>
                    </span>
                  </Tag>
                </li>
              );
            })}
          </ul>
        </div>
      ))}
    </section>
  );
}
