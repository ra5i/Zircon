import { useLayoutEffect, useRef } from "react";
import { calm, gsap } from "../motion";
import { Get } from "./Get";
import { Mark } from "./Mark";
import { Reel } from "./Reel";

export function Hero({ src }: { src: string }) {
  const root = useRef<HTMLElement>(null);
  useLayoutEffect(() => {
    if (calm) return;
    const cx = gsap.context(() => {
      gsap.from(".word", { yPercent: 110, duration: 0.9, ease: "expo.out", stagger: 0.06 });
      gsap.from(".rise", { y: 16, opacity: 0, duration: 0.7, ease: "power3.out", stagger: 0.08, delay: 0.25 });
    }, root);
    return () => cx.revert();
  }, []);
  const line = (t: string) => (
    <span className="block">
      {t.split(" ").map((w) => (
        <span key={w} className="mr-[0.22em] inline-block overflow-hidden pb-[0.1em] align-top"><span className="word inline-block">{w}</span></span>
      ))}
    </span>
  );
  return (
    <section ref={root} id="top" className="mx-auto grid max-w-6xl items-center gap-2 px-5 pt-20 md:min-h-[88vh] md:grid-cols-[1fr_1.3fr] md:pt-16">
      <div className="order-2 md:order-1">
        <h1 aria-label="Newer apps on older iOS" className="text-[clamp(2.75rem,11vw,3.0625rem)] font-semibold leading-[1] tracking-[-0.045em] md:text-[clamp(3rem,6.4vw,4.5rem)]">
          {line("Newer apps")}
          {line("on older iOS")}
        </h1>
        <p className="rise mb-4 mt-4 text-lg text-dim">Patch newer apps to work on older iOS versions</p>
        <div className="rise mb-5"><Reel /></div>
        <div className="rise"><Get src={src} /></div>
      </div>
      <div className="order-1 -mx-3 h-[50vh] min-h-[350px] md:order-2 md:mx-0 md:h-[760px]">
        <Mark />
      </div>
    </section>
  );
}
