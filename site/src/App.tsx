import { useEffect } from "react";
import { Hero } from "./components/Hero";
import { Nav } from "./components/Nav";
import { Packages } from "./components/Packages";
import { Say } from "./components/Say";
import { Tape } from "./components/Tape";
import { Walk } from "./components/Walk";
import { Word } from "./components/Word";
import { Faq } from "./components/Faq";
import { Versions } from "./components/Versions";
import { liquid } from "./liquid";

export function App({ src }: { src: string }) {
  useEffect(liquid, []);
  useEffect(() => {
    const id = location.hash.slice(1);
    if (id) requestAnimationFrame(() => document.getElementById(id)?.scrollIntoView({ behavior: "instant" }));
  }, []);

  return (
    <>
      <a href="#main" data-skip className="sr-only z-30 rounded-full bg-fg px-4 py-2 text-sm text-bg focus:not-sr-only focus:fixed focus:left-3 focus:top-3">Skip to content</a>
      <Nav />
      <main id="main" tabIndex={-1} className="outline-none">
        <Hero src={src} />
        <Tape />
        <Say />
        <Versions />
        <Walk />
        <Packages src={src} />
        <Faq />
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
