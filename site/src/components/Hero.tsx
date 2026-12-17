import { useLayoutEffect, useRef } from "react";
import { calm, gsap } from "../motion";
import { Get } from "./Get";
import { Mark } from "./Mark";

export function Hero({ src }: { src: string }) {
  const root = useRef<HTMLElement>(null);
  useLayoutEffect(() => {
    if (calm) return;
    const cx = gsap.context(() => {
      gsap.from(".word", { yPercent: 110, duration: 0.9, ease: "expo.out", stagger: 0.06 });
      gsap.from(".in", { y: 16, opacity: 0, duration: 0.7, ease: "power3.out", stagger: 0.08, delay: 0.25 });
    }, root);
    return () => cx.revert();
  }, []);
  const line = (t: string) => (
    <span className="block">
      {t.split(" ").map((w, i) => (
        <span key={i} className="mr-[0.22em] inline-block overflow-hidden pb-[0.1em] align-top"><span data-move className="word inline-block">{w}</span></span>
      ))}
    </span>
  );
  return (
    <section ref={root} id="top" className="mx-auto grid max-w-6xl items-center gap-2 px-5 pt-20 md:min-h-[88vh] md:grid-cols-[1fr_1.2fr] md:pt-16">
      <div className="order-2 min-w-0 pb-6 md:order-1 md:pb-0">
        <h1 aria-label="Newer apps on older iOS" className="text-[clamp(2.75rem,11vw,3.0625rem)] font-semibold leading-[1] tracking-[-0.045em] md:text-[clamp(3rem,6.4vw,4.5rem)]">
          {line("Newer apps")}
          {line("on older iOS")}
        </h1>
        <p data-move data-fade className="in mb-4 mt-3 max-w-md text-pretty text-base leading-relaxed text-dim md:mb-6 md:mt-4 md:text-lg">Zircon patches a copy of an app you own so it can run on iOS 16. The original file stays as it was.</p>
        <div data-move data-fade className="in"><Get src={src} /></div>
      </div>
      <div className="order-1 -mx-3 h-[34vh] min-h-[220px] min-w-0 md:order-2 md:mx-0 md:h-[min(760px,84vh)]">
        <Mark />
      </div>
    </section>
  );
}
