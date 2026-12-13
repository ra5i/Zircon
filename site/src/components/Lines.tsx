import { useLayoutEffect, useRef } from "react";
import { calm, gsap } from "../motion";

const RINGS = Array.from({ length: 11 }, (_, i) => {
  const r = 70 + i * 62;
  return Array.from({ length: 8 }, (_, k) => {
    const a = (k / 8) * Math.PI * 2 + 0.3 + Math.sin(i * 1.7 + k) * 0.09;
    const d = r * (1 + Math.sin(i * 2.3 + k * 1.9) * 0.07);
    return `${k ? "L" : "M"}${(Math.cos(a) * d).toFixed(1)} ${(Math.sin(a) * d * 0.82).toFixed(1)}`;
  }).join("") + "Z";
});

export function Lines({ className = "" }: { className?: string }) {
  const root = useRef<SVGSVGElement>(null);
  useLayoutEffect(() => {
    if (calm) return;
    const cx = gsap.context(() => {
      const st = { trigger: root.current, start: "top bottom", end: "bottom top", scrub: 1 };
      gsap.fromTo(root.current, { rotate: -5, scale: 1.08 }, { rotate: 5, scale: 1.2, ease: "none", force3D: true, scrollTrigger: st });
    }, root);
    return () => cx.revert();
  }, []);
  return (
    <svg ref={root} aria-hidden viewBox="-600 -500 1200 1000" preserveAspectRatio="xMidYMid slice" fill="none" className={`pointer-events-none absolute -z-10 text-fg/[0.09] ${className}`}>
      {RINGS.map((d, i) => <path key={i} d={d} stroke="currentColor" strokeWidth="1.2" vectorEffect="non-scaling-stroke" />)}
    </svg>
  );
}
