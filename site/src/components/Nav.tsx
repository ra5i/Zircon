import { useEffect, useRef, useState } from "react";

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

  useEffect(() => {
    const el = bar.current!;
    const shine = () => el.style.setProperty("--shine", `${(scrollY / 6) % 200 - 50}%`);
    addEventListener("scroll", shine, { passive: true });
    shine();
    let ro: ResizeObserver | undefined;
    if (blink) {
      ro = new ResizeObserver(() => {
        const w = el.offsetWidth, h = el.offsetHeight;
        setLens({ w, h, url: map(w, h) });
      });
      ro.observe(el);
    }
    return () => { removeEventListener("scroll", shine); ro?.disconnect(); };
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
      <nav ref={bar} className="glass mx-auto flex h-12 max-w-xl items-center gap-1 rounded-full pl-5 pr-2 text-sm"
        style={lens ? { backdropFilter: "url(#lens) saturate(1.8)", backgroundColor: "rgb(var(--card) / 0.28)" } : undefined}>
        <a href="#top" className="mr-auto font-semibold" translate="no">Zircon</a>
        <a href="#how" className="rounded-full px-3 py-2 text-dim hover:text-fg">How it works</a>
        <a href="#packages" className="rounded-full px-3 py-2 text-dim hover:text-fg">Packages</a>
        <a href="https://github.com/ra5i/Zircon" className="hidden rounded-full px-3 py-2 text-dim hover:text-fg sm:block">GitHub</a>
      </nav>
    </header>
  );
}
