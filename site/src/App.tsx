import Lenis from "lenis";
import { useEffect } from "react";
import { Hero } from "./components/Hero";
import { Nav } from "./components/Nav";
import { Packages } from "./components/Packages";
import { Walk } from "./components/Walk";
import { Get } from "./components/Get";
import { calm, gsap, ScrollTrigger } from "./motion";

export function App({ src }: { src: string }) {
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
        <Hero src={src} />
        <Walk />
        <Packages />
      </main>
      <footer className="mx-auto max-w-6xl px-5 pb-10">
        <div className="rounded-3xl border border-fg/10 bg-card p-6 md:p-10">
          <h2 className="mb-5 text-2xl font-medium tracking-tight md:text-4xl">Add the source</h2>
          <Get src={src} />
        </div>
        <div className="mt-6 flex flex-wrap gap-x-5 gap-y-2 text-sm text-dim">
          <a className="hover:text-fg" href="https://github.com/ra5i/Zircon/releases">Releases</a>
          <a className="hover:text-fg" href="https://github.com/ra5i/Zircon/issues/new">Report a problem</a>
          <a className="hover:text-fg" href="https://github.com/ra5i/Zircon">Source code</a>
          <span className="md:ml-auto">Not affiliated with Apple or any app maker</span>
        </div>
      </footer>
    </>
  );
}
