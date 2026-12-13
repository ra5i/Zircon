import Lenis from "lenis";
import { useEffect } from "react";
import { Hero } from "./components/Hero";
import { Nav } from "./components/Nav";
import { Packages } from "./components/Packages";
import { Say } from "./components/Say";
import { Tape } from "./components/Tape";
import { Walk } from "./components/Walk";
import { calm, gsap, ScrollTrigger } from "./motion";
import { Word } from "./components/Word";
import { Lines } from "./components/Lines";
import { Liquid } from "./components/Liquid";
import { tones } from "./tone";

export function App({ src }: { src: string }) {
  useEffect(tones, []);

  useEffect(() => {
    if (calm) return;
    const ln = new Lenis({ anchors: true, lerp: 0.1 });
    const raf = (t: number) => ln.raf(t * 1000);
    ln.on("scroll", ScrollTrigger.update);
    gsap.ticker.add(raf);
    gsap.ticker.lagSmoothing(0);
    return () => { gsap.ticker.remove(raf); ln.destroy(); };
  }, []);

  return (
    <>
      <Nav />
      <main>
        <div className="relative isolate overflow-hidden">
          <Lines className="inset-0 h-full w-full" />
          <Hero src={src} />
        </div>
        <Tape />
        <div data-tone="honey" className="relative isolate overflow-hidden">
          <Lines className="inset-0 h-full w-full" />
          <Say />
        </div>
        <div data-tone="blue"><Walk /></div>
        <Liquid />
        <div data-tone="moss"><Packages /></div>
      </main>
      <footer className="overflow-hidden px-5 pt-10">
        <div className="mx-auto flex max-w-6xl flex-wrap gap-x-5 gap-y-2 border-t border-fg/10 pt-6 text-sm text-dim">
          <a className="hover:text-fg" href="https://github.com/ra5i/Zircon/releases">Releases</a>
          <a className="hover:text-fg" href="https://github.com/ra5i/Zircon/issues/new">Report a problem</a>
          <a className="hover:text-fg" href="https://github.com/ra5i/Zircon">Source code</a>
          <span className="md:ml-auto">Not affiliated with Apple or any app maker</span>
        </div>
        <Word />
      </footer>
    </>
  );
}
