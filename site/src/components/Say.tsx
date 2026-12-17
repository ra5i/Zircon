import { useLayoutEffect, useRef } from "react";
import { calm, gsap } from "../motion";

const LINE = "Apps keep asking for a newer iOS. Zircon makes a copy that runs on the one you have. The original stays as it was.";

export function Say() {
  const root = useRef<HTMLElement>(null);
  useLayoutEffect(() => {
    if (calm) return;
    const cx = gsap.context(() => {
      gsap.fromTo(".lit", { opacity: 0.12 }, { opacity: 1, stagger: 0.1, ease: "none", scrollTrigger: { trigger: root.current, start: "top 80%", end: "bottom 55%", scrub: 0.4 } });
    }, root);
    return () => cx.revert();
  }, []);
  return (
    <section ref={root} className="mx-auto max-w-6xl px-5 py-24 md:py-40">
      <p className="text-[34px] font-semibold leading-[1.08] tracking-[-0.04em] md:text-7xl">
        {LINE.split(" ").map((w, i) => <span key={i} data-fade className="lit">{w} </span>)}
      </p>
    </section>
  );
}
