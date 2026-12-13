import { useLayoutEffect, useRef, useState } from "react";
import { calm, gsap, ScrollTrigger } from "../motion";

const STEPS = [
  { t: "Choose an app", d: "Pick a decrypted IPA of an app you own.", img: "./shots/ready.jpg" },
  { t: "See what it needs", d: "Zircon lists what iOS is missing for that build.", img: "./shots/components.jpg" },
  { t: "Patch and install", d: "It patches a copy and TrollStore installs it. Your original stays as it was. Not every app can be patched.", img: "./shots/done.jpg" },
];

export function Walk() {
  const root = useRef<HTMLElement>(null);
  const vid = useRef<HTMLVideoElement>(null);
  const [at, setAt] = useState(0);

  useLayoutEffect(() => {
    const cx = gsap.context(() => {
      ScrollTrigger.create({
        trigger: root.current,
        start: "top top",
        end: "bottom bottom",
        onUpdate: (s) => setAt(Math.min(2, Math.floor(s.progress * 3))),
      });
      if (calm) return;
      gsap.fromTo(".bar", { scaleX: 0 }, { scaleX: 1, ease: "none", stagger: 1, scrollTrigger: { trigger: root.current, start: "top top", end: "bottom bottom", scrub: 0.4 } });
      gsap.fromTo(".phone", { rotateY: -14, rotateX: 6, scale: 0.92 }, { rotateY: 0, rotateX: 0, scale: 1, ease: "none", scrollTrigger: { trigger: root.current, start: "top 90%", end: "top top", scrub: 0.6 } });
    }, root);
    return () => cx.revert();
  }, []);

  useLayoutEffect(() => {
    const v = vid.current!;
    if (at === 2 && !calm) {
      v.currentTime = 0;
      v.play().catch(() => {});
    } else v.pause();
  }, [at]);

  const layer = (i: number) =>
    `absolute inset-0 h-full w-full object-cover transition-[transform,opacity] duration-700 ease-[cubic-bezier(.22,1,.36,1)] ${
      at === i ? "translate-x-0 opacity-100" : at > i ? "-translate-x-1/4 opacity-0" : "translate-x-full opacity-100"}`;

  return (
    <section ref={root} id="how" className="relative h-[300vh]">
      <div className="sticky top-0 mx-auto flex h-screen max-w-5xl flex-col items-center justify-center gap-4 px-5 pt-20 md:flex-row md:justify-between md:gap-12" style={{ height: "100svh" }}>
        <div className="w-full md:max-w-sm">
          <h2 className="mb-3 text-2xl font-medium tracking-tight md:mb-8 md:text-4xl">How patching works</h2>
          <div className="mb-3 grid grid-cols-3 gap-1.5 md:mb-6">
            {STEPS.map((s) => <span key={s.t} className="h-0.5 overflow-hidden rounded bg-fg/10"><span className="bar block h-full origin-left bg-fg" /></span>)}
          </div>
          <ol className="grid">
            {STEPS.map((s, i) => (
              <li key={s.t} className={`col-start-1 row-start-1 transition-[transform,opacity] duration-500 ${at === i ? "opacity-100" : "translate-y-3 opacity-0"}`}>
                <h3 className="text-lg font-medium md:text-2xl">{s.t}</h3>
                <p className="mt-1 text-[15px] leading-relaxed text-dim md:text-base">{s.d}</p>
              </li>
            ))}
          </ol>
        </div>
        <div style={{ perspective: 1200 }} className="min-h-0 flex-1 pb-4 md:h-[84vh] md:flex-none md:pb-0">
          <div className="phone relative h-full overflow-hidden rounded-[36px] border-[6px] border-[#26272b] bg-[#121315] shadow-2xl" style={{ aspectRatio: "1290 / 2796" }}>
            <img className={layer(0)} src={STEPS[0].img} alt="Zircon reading an app that asks for iOS 17" />
            <img className={layer(1)} src={STEPS[1].img} alt="Zircon listing the components the app needs" />
            <video ref={vid} className={layer(2)} src="./shots/patch.mp4" poster={calm ? STEPS[2].img : "./shots/ready.jpg"} muted playsInline preload="auto" aria-label="Zircon patching the app" />
          </div>
        </div>
      </div>
    </section>
  );
}
