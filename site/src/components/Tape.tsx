import { useLayoutEffect, useRef } from "react";
import { calm, gsap } from "../motion";

const WORDS = ["Select", "Patch", "Install", "Rootless", "Rootful", "roothide"];

export function Tape() {
  const root = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    if (calm) return;
    const cx = gsap.context(() => {
      gsap.fromTo(".run", { xPercent: 0 }, { xPercent: -32, ease: "none", scrollTrigger: { trigger: root.current, start: "top bottom", end: "bottom top", scrub: 0.6 } });
    }, root);
    return () => cx.revert();
  }, []);
  return (
    <div ref={root} aria-hidden className="overflow-hidden bg-fg py-4 text-bg md:py-6">
      <ul data-move className="run flex w-max items-center">
        {[...WORDS, ...WORDS].map((w, i) => (
          <li key={i} className="flex items-center whitespace-nowrap text-[clamp(2.25rem,8vw,4.5rem)] font-medium leading-[1.15] tracking-[-0.03em]">
            <span className="px-5 md:px-8">{w}</span>
            <span className="h-2 w-2 rounded-full bg-bg/40 md:h-3 md:w-3" />
          </li>
        ))}
      </ul>
    </div>
  );
}
