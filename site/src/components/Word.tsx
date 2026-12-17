import { useLayoutEffect, useRef } from "react";
import { calm, gsap } from "../motion";

export function Word() {
  const root = useRef<HTMLParagraphElement>(null);
  useLayoutEffect(() => {
    if (calm) return;
    const cx = gsap.context(() => {
      gsap.fromTo("span", { yPercent: 100 }, { yPercent: 0, stagger: 0.08, ease: "none", scrollTrigger: { trigger: root.current, start: "top bottom", end: "bottom bottom", scrub: 0.5 } });
    }, root);
    return () => cx.revert();
  }, []);
  return (
    <p ref={root} aria-hidden translate="no" className="mt-8 flex select-none justify-center overflow-hidden text-[31vw] font-semibold leading-[0.82] tracking-[-0.06em]">
      {[..."Zircon"].map((c, i) => <span key={i} data-move className="inline-block">{c}</span>)}
    </p>
  );
}
