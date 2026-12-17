import { useEffect, useRef, useState } from "react";
import { env } from "../env";
import { calm, gsap, ScrollTrigger } from "../motion";
import { Phone } from "./Phone";

const STEPS = [
  { t: "Add the source", d: "Add ra5i.github.io/Zircon in Sileo or Zebra." },
  { t: "Install Zircon", d: "Get Zircon and Zircon Libraries. TrollStore needs to be on your iPhone." },
  { t: "Choose an app", d: "Pick a decrypted IPA of an app you own." },
  { t: "See what it needs", d: "Zircon lists what iOS is missing for that build." },
  { t: "Patch and install", d: "It patches a copy and TrollStore installs it. Your original stays. Not every app can be patched." },
];

export function Walk() {
  const root = useRef<HTMLElement>(null);
  const tilt = useRef<HTMLDivElement>(null);
  const [at, setAt] = useState(0);
  const [near, setNear] = useState(false);
  const [ready, setReady] = useState(false);

  useEffect(() => {
    const soon = window.setTimeout(() => setReady(true), 1600);
    const io = new IntersectionObserver(([e]) => {
      setNear(e.isIntersecting);
      if (e.isIntersecting) setReady(true);
    }, { rootMargin: "60% 0px" });
    io.observe(root.current!);
    const cx = gsap.context(() => {
      ScrollTrigger.create({
        trigger: root.current,
        start: "top top",
        end: "bottom bottom",
        onUpdate: (s) => {
          const p = s.progress;
          setAt(Math.min(STEPS.length - 1, Math.floor(p * STEPS.length)));
          if (calm || env.tier === "low") return;
          const turn = Math.sin(p * Math.PI * 5) * 16 - Math.max(0, 1 - p / 0.08) * 40;
          tilt.current!.style.setProperty("--ry", `${turn - 6}deg`);
          tilt.current!.style.setProperty("--rz", `${Math.sin(p * Math.PI * 2) * 2.5}deg`);
        },
      });
      if (!calm) gsap.fromTo(".bar", { scaleX: 0 }, { scaleX: 1, ease: "none", stagger: 1, scrollTrigger: { trigger: root.current, start: "top top", end: "bottom bottom", scrub: 0.4 } });
    }, root);
    return () => {
      clearTimeout(soon);
      io.disconnect();
      cx.revert();
    };
  }, []);

  return (
    <section ref={root} id="how" aria-labelledby="how-title" className="relative h-[500vh]">
      <h2 id="how-title" className="sr-only">How it works</h2>
      <div data-move className="sticky top-0 mx-auto flex h-screen max-w-6xl flex-col justify-center gap-2 px-5 pb-4 pt-20 md:flex-row md:items-center md:gap-12" style={{ height: "100svh" }}>
        <div className="w-full md:w-[42%] md:shrink-0">
          <div aria-hidden className="mb-3 grid grid-cols-5 gap-1.5 md:mb-8">
            {STEPS.map((s, i) => <span key={s.t} className="h-0.5 overflow-hidden rounded bg-fg/10"><span data-move className="bar block h-full origin-left bg-fg" style={calm ? { transform: `scaleX(${i <= at ? 1 : 0})` } : undefined} /></span>)}
          </div>
          <p aria-hidden className="h-14 overflow-hidden text-6xl font-semibold leading-none tracking-[-0.05em] md:h-32 md:text-9xl">
            <span data-move className="block transition-transform duration-700 ease-[cubic-bezier(.22,1,.36,1)]" style={{ transform: `translateY(-${at * 20}%)` }}>
              {STEPS.map((s, i) => <span key={s.t} className="block h-14 md:h-32">{i + 1}</span>)}
            </span>
          </p>
          <ol className="mt-2 grid">
            {STEPS.map((s, i) => (
              <li key={s.t} data-fade aria-current={at === i ? "step" : undefined} className={`col-start-1 row-start-1 transition-[transform,opacity] duration-500 ${at === i ? "opacity-100" : "translate-y-4 opacity-0"}`}>
                <h3 className="text-3xl font-semibold tracking-[-0.03em] md:text-5xl">{s.t}</h3>
                <p className="mt-2 text-[15px] leading-relaxed text-dim md:text-lg">{s.d}</p>
              </li>
            ))}
          </ol>
        </div>
        <div ref={tilt} className="relative min-h-0 min-w-0 flex-1 md:h-[88vh]">
          <Phone at={at} label={STEPS[at].t} near={near} ready={ready} />
        </div>
      </div>
    </section>
  );
}
