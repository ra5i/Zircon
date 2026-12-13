import { useLayoutEffect, useRef } from "react";
import { calm, gsap, ScrollTrigger } from "../motion";

const WORDS = ["Select", "Patch", "Install", "Rootless", "Rootful", "roothide"];

export function Tape() {
  const root = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    if (calm) return;
    const el = root.current!, run = el.querySelector<HTMLElement>(".slide")!;
    let rate = 1, goal = 1, lean = 0, set = 1;
    const skew = gsap.quickTo(run, "skewX", { duration: 0.4, ease: "power3.out" });
    const flip = (on: boolean) => {
      run.style.animationPlayState = on ? "running" : "paused";
      gsap.ticker[on ? "add" : "remove"](tick);
    };
    const st = ScrollTrigger.create({ trigger: el, start: "top bottom", end: "bottom top", onToggle: (s) => flip(s.isActive), onUpdate: (s) => {
      goal = 1 + Math.min(7, Math.abs(s.getVelocity()) / 250);
      lean = gsap.utils.clamp(-10, 10, s.getVelocity() / -220);
    } });
    const tick = () => {
      rate += (goal - rate) * 0.08;
      goal += (1 - goal) * 0.06;
      lean *= 0.9;
      if (Math.abs(lean) > 0.02) skew(lean);
      if (Math.abs(rate - set) < 0.04) return;
      set = rate;
      run.getAnimations?.().forEach((a) => (a.playbackRate = set));
    };
    flip(st.isActive);
    return () => { gsap.ticker.remove(tick); st.kill(); };
  }, []);
  const run = (hide: boolean) => (
    <ul aria-hidden={hide} className="flex shrink-0 items-center">
      {WORDS.map((w) => (
        <li key={w} className="flex items-center whitespace-nowrap text-[clamp(2.25rem,8vw,4.5rem)] font-medium leading-[1.15] tracking-[-0.03em]">
          <span className="px-5 md:px-8">{w}</span>
          <img src="./favicon.svg" alt="" className="h-5 w-5 opacity-40 md:h-8 md:w-8" />
        </li>
      ))}
    </ul>
  );
  return (
    <div ref={root} className="overflow-hidden py-6">
      <div className="-mx-3 -rotate-2 overflow-hidden bg-fg py-4 text-bg md:py-6">
        <div className="slide flex w-max">{run(false)}{run(true)}</div>
      </div>
    </div>
  );
}
