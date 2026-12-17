import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { blink, env, kind, onTier } from "../env";
import { glassbar } from "../glassbar";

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

const LINKS = [["versions", "Versions", "hidden sm:block"], ["how", "How it works", ""], ["packages", "Packages", ""]];
const real = () => blink && kind === "desktop" && env.tier === "high" && !location.search.includes("bar=copy");

export function Nav() {
  const bar = useRef<HTMLElement>(null);
  const drop = useRef<HTMLSpanElement>(null);
  const [mode, setMode] = useState<"back" | "copy" | "frost">(() => (real() ? "back" : "copy"));
  const [lens, setLens] = useState<{ w: number; h: number; url: string }>();
  const [here, setHere] = useState("");
  const [on, setOn] = useState("");

  useLayoutEffect(() => {
    const place = () => {
      const d = drop.current!, a = bar.current!.querySelector<HTMLElement>(`a[data-go="${on || here}"]`);
      d.style.opacity = a?.offsetWidth ? "1" : "0";
      if (!a?.offsetWidth) return;
      d.style.width = `${a.offsetWidth}px`;
      d.style.transform = `translateX(${a.offsetLeft}px)`;
    };
    place();
    addEventListener("resize", place);
    return () => removeEventListener("resize", place);
  }, [here, on]);

  useEffect(() => {
    const seen = new IntersectionObserver((all) => all.forEach((x) => setHere((h) => (x.isIntersecting ? x.target.id : h === x.target.id ? "" : h))), { rootMargin: "-45% 0px -45% 0px" });
    document.querySelectorAll("#versions, #how, #packages").forEach((s) => seen.observe(s));
    return () => seen.disconnect();
  }, []);

  useEffect(() => {
    if (mode === "frost") return;
    if (mode === "copy") {
      const off = glassbar(bar.current!);
      if (!off) setMode("frost");
      return off ?? undefined;
    }
    const el = bar.current!;
    let wait = 0;
    const build = () => setLens({ w: el.offsetWidth, h: el.offsetHeight, url: map(el.offsetWidth, el.offsetHeight) });
    const ro = new ResizeObserver(() => {
      clearTimeout(wait);
      wait = window.setTimeout(build, 120);
    });
    build();
    ro.observe(el);
    const off = onTier(() => { if (!real()) setMode("copy"); });
    return () => {
      ro.disconnect();
      clearTimeout(wait);
      off();
      setLens(undefined);
    };
  }, [mode]);

  return (
    <header data-skip className="fixed inset-x-0 z-20 px-3" style={{ top: "max(12px, env(safe-area-inset-top))" }}>
      {lens && (
        <svg aria-hidden width="0" height="0" className="absolute">
          <filter id="lens" x="0" y="0" width="100%" height="100%" colorInterpolationFilters="sRGB">
            <feImage href={lens.url} x="0" y="0" width={lens.w} height={lens.h} result="map" />
            <feGaussianBlur in="SourceGraphic" stdDeviation="1.5" result="soft" />
            <feDisplacementMap in="soft" in2="map" scale="44" xChannelSelector="R" yChannelSelector="G" />
          </filter>
        </svg>
      )}
      <nav ref={bar} aria-label="Main" onPointerOver={(e) => e.pointerType === "mouse" && setOn((e.target as Element).closest("a")?.getAttribute("data-go") ?? "")} onPointerLeave={() => setOn("")}
        className={`${mode === "copy" ? "lensed" : "glass"} mx-auto flex h-12 max-w-xl items-center gap-1 rounded-full pl-5 pr-2 text-sm`}
        style={lens ? { backdropFilter: "url(#lens) saturate(1.8)", backgroundColor: "rgb(var(--card) / 0.28)" } : undefined}>
        <span ref={drop} aria-hidden className="pointer-events-none absolute inset-y-1.5 left-0 rounded-full bg-fg/[0.09] opacity-0 transition-[transform,width,opacity] duration-500 ease-[cubic-bezier(.34,1.45,.5,1)] motion-reduce:transition-none" />
        <a href="#top" className="halo relative mr-auto py-2 font-semibold" translate="no">Zircon</a>
        {LINKS.map(([go, label, show]) => (
          <a key={go} href={`#${go}`} data-go={go} aria-current={here === go ? "true" : undefined} className={`halo relative whitespace-nowrap rounded-full px-3 py-2 hover:text-fg ${here === go ? "text-fg" : "text-fg/70"} ${show}`}>{label}</a>
        ))}
        <a href="https://github.com/ra5i/Zircon" data-go="git" className="halo relative hidden rounded-full px-3 py-2 text-fg/70 hover:text-fg sm:block">GitHub</a>
      </nav>
    </header>
  );
}
