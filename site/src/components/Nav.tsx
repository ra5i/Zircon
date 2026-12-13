import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { lens as bend } from "../lens";

const blink = !!(navigator as { userAgentData?: { brands: { brand: string }[] } }).userAgentData?.brands.some((b) => b.brand === "Chromium");

function map(w: number, h: number) {
  const cv = document.createElement("canvas");
  cv.width = w;
  cv.height = h;
  const c = cv.getContext("2d")!, d = c.createImageData(w, h), r = h / 2, B = 20;
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++) {
      const dx = x - Math.max(r, Math.min(w - r, x)), dy = y - r, len = Math.hypot(dx, dy) || 1;
      const t = Math.max(0, 1 - (r - len) / B), k = 1 - Math.sqrt(Math.max(0, 1 - Math.min(1, t) ** 2));
      d.data.set([128 - (dx / len) * k * 127, 128 - (dy / len) * k * 127, 128, 255], (y * w + x) * 4);
    }
  c.putImageData(d, 0, 0);
  return cv.toDataURL();
}

export function Nav() {
  const bar = useRef<HTMLElement>(null);
  const [lens, setLens] = useState<{ w: number; h: number; url: string }>();

  const [here, setHere] = useState("");
  const [slow, setSlow] = useState(false);
  const drop = useRef<HTMLSpanElement>(null);

  const [on, setOn] = useState("");

  useLayoutEffect(() => {
    const d = drop.current!, a = bar.current!.querySelector<HTMLElement>(`a[data-go="${on || here}"]`);
    d.style.opacity = a ? "1" : "0";
    if (!a) return;
    d.style.width = `${a.offsetWidth}px`;
    d.style.transform = `translateX(${a.offsetLeft}px)`;
  }, [here, on]);

  useEffect(() => {
    if (!blink || slow) return;
    let id = 0, prev = 0, until = 0, n = 0, late = 0, bad = 0;
    const tick = (t: number) => {
      if (prev) {
        n++;
        if (t - prev > 24) late++;
        if (n === 30) {
          bad = late > 15 ? bad + 1 : 0;
          n = late = 0;
          if (bad === 2) setSlow(true);
        }
      }
      prev = t;
      if (t < until) id = requestAnimationFrame(tick);
      else id = prev = 0;
    };
    const go = () => {
      until = performance.now() + 120;
      id ||= requestAnimationFrame(tick);
    };
    addEventListener("scroll", go, { passive: true });
    return () => {
      removeEventListener("scroll", go);
      cancelAnimationFrame(id);
    };
  }, [slow]);

  useEffect(() => {
    const el = bar.current!;
    const seen = new IntersectionObserver((all) => all.forEach((x) => setHere((h) => (x.isIntersecting ? x.target.id : h === x.target.id ? "" : h))), { rootMargin: "-45% 0px -45% 0px" });
    document.querySelectorAll("#how, #packages").forEach((s) => seen.observe(s));
    let ro: ResizeObserver | undefined;
    const off = blink ? undefined : bend(el);
    if (blink) {
      let wait = 0;
      const build = () => {
        const w = el.offsetWidth, h = el.offsetHeight;
        setLens({ w, h, url: map(w, h) });
      };
      ro = new ResizeObserver(() => {
        clearTimeout(wait);
        wait = window.setTimeout(build, 120);
      });
      build();
      ro.observe(el);
    }
    return () => { seen.disconnect(); ro?.disconnect(); off?.(); };
  }, []);

  return (
    <header className="fixed inset-x-0 z-20 px-3" style={{ top: "max(12px, env(safe-area-inset-top))" }}>
      {lens && (
        <svg aria-hidden width="0" height="0" className="absolute">
          <filter id="lens" x="0" y="0" width="100%" height="100%" colorInterpolationFilters="sRGB">
            <feImage href={lens.url} x="0" y="0" width={lens.w} height={lens.h} result="map" />
            <feGaussianBlur in="SourceGraphic" stdDeviation="1.5" result="soft" />
            <feDisplacementMap in="soft" in2="map" scale="44" xChannelSelector="R" yChannelSelector="G" />
          </filter>
        </svg>
      )}
      <nav ref={bar} onPointerOver={(e) => e.pointerType === "mouse" && setOn((e.target as Element).closest("a")?.getAttribute("data-go") ?? "")} onPointerLeave={() => setOn("")} className={`${blink ? "glass" : "lensed"} mx-auto flex h-12 max-w-xl items-center gap-1 rounded-full pl-5 pr-2 text-sm`}
        style={lens ? { backdropFilter: slow ? "blur(3px) saturate(1.8)" : "url(#lens) saturate(1.8)", backgroundColor: "rgb(var(--card) / 0.28)" } : undefined}>
        <span ref={drop} aria-hidden className="pointer-events-none absolute inset-y-1.5 left-0 rounded-full bg-fg/[0.09] opacity-0 transition-[transform,width,opacity] duration-500 ease-[cubic-bezier(.34,1.45,.5,1)] motion-reduce:transition-none" />
        <a href="#top" className="relative mr-auto font-semibold" translate="no">Zircon</a>
        <a href="#how" data-go="how" className={`relative rounded-full px-3 py-2 hover:text-fg ${here === "how" ? "text-fg" : "text-dim"}`}>How it works</a>
        <a href="#packages" data-go="packages" className={`relative rounded-full px-3 py-2 hover:text-fg ${here === "packages" ? "text-fg" : "text-dim"}`}>Packages</a>
        <a href="https://github.com/ra5i/Zircon" data-go="git" className="hidden rounded-full px-3 py-2 text-dim hover:text-fg sm:block">GitHub</a>
      </nav>
    </header>
  );
}
