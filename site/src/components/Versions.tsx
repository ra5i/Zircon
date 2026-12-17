import { useState } from "react";
import { ios, kind } from "../env";

const found = import.meta.glob<{ name: string; version: string }>("../../../library/adapters/*/component.json", { eager: true, import: "default" });
const vers = Object.fromEntries(Object.values(found).map((c) => [c.name, c.version]));

const PARTS = [
  { from: 16.2, id: "ZirconActivityKitCompat", d: "Live Activities calls from iOS 16.2" },
  { from: 16.3, id: "ZirconLibcxxCompat", d: "A C++ library function from iOS 16.3" },
  { from: 16.4, id: "ZirconiOS164Compat", d: "SwiftUI and UIKit calls from iOS 16.4" },
  { from: 17, id: "ZirconSwiftAPICompat", d: "SwiftUI, UIKit, Charts and Foundation calls from iOS 17 and 18" },
  { from: 17, id: "ZirconSystemCompat", d: "Objective-C and C calls from iOS 17 and 18" },
  { from: 18, id: "ZirconSwiftRuntimeCompat", d: "Swift runtime calls from iOS 18" },
];
const ASKS = [16.2, 16.3, 16.4, 17, 18];
const show = (v: number) => (v % 1 ? String(v) : `${v}.0`);
const spot = (v: number) => ((v - 16) / 2) * 100;

export function Versions() {
  const [ask, set] = useState(17);
  const mine = kind === "iphone" && ios?.major === 16;
  return (
    <section id="versions" aria-labelledby="versions-title" className="mx-auto max-w-6xl scroll-mt-20 px-5 py-16 md:py-28">
      <h2 id="versions-title" className="text-balance text-[clamp(2.25rem,8vw,4.5rem)] font-semibold leading-[1.05] tracking-[-0.04em]">What a newer app needs</h2>
      <p className="mt-4 max-w-xl text-pretty text-[17px] leading-relaxed text-dim">Apple adds new calls with each release. Choose one to see which parts of Zircon Libraries cover what was added</p>

      <fieldset className="mt-10 md:mt-14">
        <legend className="sr-only">Show calls added up to this iOS release</legend>
        <div aria-hidden className="relative mx-3 h-16">
          <div className="absolute inset-x-0 top-8 flex justify-between">
            {Array.from({ length: 21 }, (_, i) => <span key={i} className={`w-px ${i % 10 ? "h-2 bg-fg/15" : "h-4 -translate-y-1 bg-fg/40"}`} />)}
          </div>
          <span className="absolute left-0 top-[35px] h-0.5 w-full origin-left bg-fg transition-transform duration-500 ease-[cubic-bezier(.3,1,.3,1)] motion-reduce:transition-none" data-move style={{ transform: `scaleX(${spot(ask) / 100})` }} />
          <span className="absolute left-0 top-0 whitespace-nowrap font-mono text-[12px] text-fg">{mine ? `Your iPhone, iOS ${ios!.text}` : "iOS 16"}</span>
          <span className="absolute right-0 top-0 font-mono text-[12px] text-dim">iOS 18</span>
          <span className="absolute left-0 top-[29px] h-3.5 w-3.5 -translate-x-1/2 rounded-full border-2 border-bg bg-fg" />
        </div>
        <div className="mt-2 grid grid-cols-5 gap-1.5 rounded-2xl bg-fg/[0.06] p-1.5 md:max-w-xl">
          {ASKS.map((v) => (
            <label key={v} className={`cursor-pointer rounded-xl py-2.5 text-center font-mono text-sm transition-colors has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-fg ${ask === v ? "bg-fg text-bg" : "text-dim hover:text-fg"}`}>
              <input type="radio" name="ask" value={v} checked={ask === v} onChange={() => set(v)} className="sr-only" />
              {show(v)}
            </label>
          ))}
        </div>
      </fieldset>

      <ul className="mt-8 grid gap-x-10 md:grid-cols-2">
        {PARTS.map((p) => {
          const lit = p.from <= ask;
          return (
            <li key={p.id} className={`border-t py-4 transition-colors duration-300 ${lit ? "border-fg/40" : "border-fg/10"}`}>
              <p className="flex items-center gap-2 font-mono text-[13px]">
                <svg width="14" height="14" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden className={`shrink-0 transition-opacity duration-300 ${lit ? "opacity-100" : "opacity-0"}`}>
                  <path d="M3 8.5l3.2 3.2L13 4.8" />
                </svg>
                <span translate="no" className={`min-w-0 flex-1 truncate transition-colors duration-300 ${lit ? "text-fg" : "text-dim"}`}>{p.id}</span>
                <span className="shrink-0 tabular-nums text-dim">{vers[p.id]}</span>
              </p>
              <p className={`mt-1 pl-[22px] text-[15px] transition-colors duration-300 ${lit ? "text-fg/80" : "text-dim"}`}>{p.d}</p>
              <span className="sr-only">{lit ? "In this range" : "Added in a later release"}</span>
            </li>
          );
        })}
      </ul>
      <p aria-live="polite" className="mt-6 max-w-2xl text-pretty text-sm leading-relaxed text-dim">
        {`Calls added up to iOS ${show(ask)} fall to ${PARTS.filter((p) => p.from <= ask).length} of the ${PARTS.length} parts. An app built with a newer SDK can need a later one too. Zircon adds only what the app imports, and names any symbol nothing provides.`}
      </p>
    </section>
  );
}
