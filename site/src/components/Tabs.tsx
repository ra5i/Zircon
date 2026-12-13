import { KeyboardEvent, PointerEvent, useLayoutEffect, useRef } from "react";
import { calm } from "../motion";

const BTN = "whitespace-nowrap rounded-full px-4 py-2.5 text-sm font-medium md:px-6";

export function Tabs({ list, at, pick }: { list: string[]; at: number; pick: (i: number) => void }) {
  const box = useRef<HTMLDivElement>(null);
  const mv = useRef<HTMLSpanElement>(null);
  const skin = useRef<HTMLSpanElement>(null);
  const copy = useRef<HTMLSpanElement>(null);
  const drag = useRef<{ from: number; moved: boolean } | null>(null);
  const now = useRef(at);
  const last = useRef(at);
  now.current = at;

  const tabs = () => [...box.current!.querySelectorAll<HTMLButtonElement>("button")];
  const put = (x: number, w: number) => {
    mv.current!.style.width = `${w}px`;
    mv.current!.style.transform = `translate3d(${x}px,0,0)`;
    copy.current!.style.transform = `translate3d(${-x}px,0,0)`;
  };
  const still = (v: boolean) => box.current!.toggleAttribute("data-still", v);
  const lift = (v: boolean) => box.current!.toggleAttribute("data-lift", v);
  const rest = () => {
    const b = tabs()[now.current];
    put(b.offsetLeft, b.offsetWidth);
  };

  useLayoutEffect(() => {
    const fit = () => {
      still(true);
      rest();
      void box.current!.offsetWidth;
      still(false);
    };
    const ro = new ResizeObserver(fit);
    ro.observe(box.current!);
    document.fonts.ready.then(() => box.current && fit());
    return () => ro.disconnect();
  }, []);

  useLayoutEffect(() => {
    if (last.current === at) return;
    last.current = at;
    rest();
    const b = tabs()[at], scroll = box.current!.parentElement!;
    scroll.scrollTo({ left: b.offsetLeft + b.offsetWidth / 2 - scroll.clientWidth / 2, behavior: calm ? "auto" : "smooth" });
    if (calm) return;
    skin.current!.animate(
      [{ transform: "scale(1,1)" }, { transform: "scale(1.22,.84)", offset: 0.3 }, { transform: "scale(.95,1.1)", offset: 0.68 }, { transform: "scale(1,1)" }],
      { duration: 620, easing: "ease-out" },
    );
  }, [at]);

  const down = (e: PointerEvent) => {
    if (e.button || !tabs()[at].contains(e.target as Node)) return;
    drag.current = { from: e.clientX, moved: false };
    lift(true);
  };
  const slide = (e: PointerEvent) => {
    const d = drag.current;
    if (!d || (!d.moved && Math.abs(e.clientX - d.from) < 6)) return;
    if (!d.moved) box.current!.setPointerCapture(e.pointerId);
    d.moved = true;
    still(true);
    const w = tabs()[at].offsetWidth, r = box.current!.getBoundingClientRect();
    put(Math.min(r.width - w - 4, Math.max(4, e.clientX - r.left - w / 2)), w);
  };
  const drop = (e: PointerEvent) => {
    const d = drag.current;
    if (!d) return;
    drag.current = null;
    still(false);
    lift(false);
    if (!d.moved) return;
    const x = e.clientX - box.current!.getBoundingClientRect().left;
    const far = tabs().map((b) => Math.abs(b.offsetLeft + b.offsetWidth / 2 - x));
    const next = far.indexOf(Math.min(...far));
    if (next !== at) return pick(next);
    rest();
  };
  const key = (e: KeyboardEvent) => {
    const step = e.key === "ArrowRight" ? 1 : e.key === "ArrowLeft" ? -1 : 0;
    if (!step) return;
    e.preventDefault();
    const next = (at + step + list.length) % list.length;
    pick(next);
    tabs()[next].focus();
  };

  return (
    <div className="-mx-5 overflow-x-auto px-5 [scrollbar-width:none]">
      <div ref={box} role="tablist" onKeyDown={key} onPointerDown={down} onPointerMove={slide} onPointerUp={drop} onPointerCancel={drop} className="seg relative my-2 flex w-max select-none gap-1 rounded-full p-1">
        {list.map((t, i) => (
          <button key={t} id={`tab-${i}`} role="tab" aria-selected={at === i} aria-controls="panel" tabIndex={at === i ? 0 : -1} onClick={() => pick(i)} style={{ touchAction: at === i ? "none" : "auto" }}
            className={`${BTN} relative text-dim hover:text-fg`}>
            {t}
          </button>
        ))}
        <span ref={mv} aria-hidden className="seg-move pointer-events-none absolute inset-y-1 left-0">
          <span ref={skin} className="absolute inset-0"><span className="seg-skin absolute inset-0 rounded-full" /></span>
          <span className="absolute inset-0 overflow-hidden rounded-full [isolation:isolate] [transform:translateZ(0)]">
            <span ref={copy} className="seg-copy absolute left-0 top-0 flex h-full w-max gap-1 px-1">
              {list.map((t) => <span key={t} className={`${BTN} flex items-center text-fg`}><span className="seg-zoom">{t}</span></span>)}
            </span>
          </span>
        </span>
      </div>
    </div>
  );
}
