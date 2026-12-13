import { useLayoutEffect, useRef } from "react";
import { calm, gsap } from "../motion";

const VS = ["17.0", "18.0", "17.4", "26.0", "17.0"];

export function Reel() {
  const col = useRef<HTMLSpanElement>(null);
  const ok = useRef<HTMLSpanElement>(null);
  useLayoutEffect(() => {
    if (calm) return;
    const cx = gsap.context(() => {
      const tl = gsap.timeline({ repeat: -1 });
      VS.slice(1).forEach((_, i) => {
        tl.to(ok.current, { opacity: 0.25, y: 3, duration: 0.2 }, "+=1.6")
          .to(col.current, { yPercent: (-100 / VS.length) * (i + 1), duration: 0.6, ease: "power4.inOut" }, "<")
          .to(ok.current, { opacity: 1, y: 0, duration: 0.3, ease: "power2.out" });
      });
    });
    return () => cx.revert();
  }, []);
  return (
    <p className="flex items-center gap-x-2 whitespace-nowrap font-mono text-[clamp(0.72rem,3.7vw,0.875rem)]" aria-label="Apps that need a newer iOS can be patched">
      <span aria-hidden className="text-dim">app needs iOS</span>
      <span aria-hidden className="inline-block h-6 overflow-hidden rounded-md bg-fg/10 px-2">
        <span ref={col} className="block">
          {VS.map((v, i) => <span key={i} className="block h-6 leading-6">{v}</span>)}
        </span>
      </span>
      <span aria-hidden ref={ok} className="inline-block">can be patched</span>
    </p>
  );
}
