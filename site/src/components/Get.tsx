import { MouseEvent, useRef, useState } from "react";
import { calm, gsap } from "../motion";

const ios = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.maxTouchPoints > 1 && /Mac/.test(navigator.userAgent));

const ripple = (e: MouseEvent<HTMLElement>) => {
  if (calm) return;
  const b = e.currentTarget, r = b.getBoundingClientRect(), s = document.createElement("span");
  const x = e.clientX ? e.clientX - r.left : r.width / 2, y = e.clientY ? e.clientY - r.top : r.height / 2;
  s.style.cssText = `position:absolute;left:${x}px;top:${y}px;width:12px;height:12px;margin:-6px;border-radius:99px;background:currentColor;pointer-events:none`;
  b.appendChild(s);
  gsap.fromTo(s, { scale: 0, opacity: 0.25 }, { scale: r.width / 6, opacity: 0, duration: 0.45, ease: "power2.out", onComplete: () => s.remove() });
};

export function Get({ src }: { src: string }) {
  const [done, setDone] = useState(false);
  const [hint, setHint] = useState(false);
  const ref = useRef<HTMLElement>(null);
  const timer = useRef(0);
  const note = useRef(0);
  const copy = async (e: MouseEvent<HTMLElement>) => {
    ripple(e);
    try {
      await navigator.clipboard.writeText(src);
    } catch {
      const r = document.createRange();
      r.selectNodeContents(ref.current!);
      getSelection()?.removeAllRanges();
      getSelection()?.addRange(r);
      const ok = document.execCommand("copy");
      getSelection()?.removeAllRanges();
      if (!ok) return;
    }
    setDone(true);
    clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setDone(false), 1600);
  };
  const add = (e: MouseEvent<HTMLElement>) => {
    ripple(e);
    if (ios) return;
    setHint(true);
    clearTimeout(note.current);
    note.current = window.setTimeout(() => setHint(false), 2800);
  };
  const app = "btn relative overflow-hidden";
  return (
    <div className="max-w-md">
      <div className="grid grid-cols-2 gap-3">
        <a className={`${app} bg-fg text-bg`} href={`sileo://source/${src}`} onClick={add}>Add to Sileo</a>
        <a className={`${app} border border-fg/10 bg-fg/5 hover:bg-fg/10`} href={`zbra://sources/add/${src}`} onClick={add}>Add to Zebra</a>
      </div>
      <div className={`mt-3 flex items-center gap-3 rounded-2xl border py-1.5 pl-4 pr-1.5 transition-colors duration-300 ${done ? "border-fg/40" : "border-fg/10"}`}>
        <code ref={ref} translate="no" className={`min-w-0 flex-1 truncate font-mono text-[13px] transition-colors duration-300 ${done ? "text-fg" : "text-dim"}`}>{src}</code>
        <button type="button" onClick={copy} className={`${app} h-9 w-24 gap-1.5 rounded-xl px-0 text-[13px] ${done ? "bg-fg text-bg" : "bg-fg/5 hover:bg-fg/10"}`}>
          <svg width="14" height="14" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
            {done ? <path d="M3 8.5l3.2 3.2L13 4.8" pathLength={1} className="animate-[draw_.25s_ease-out]" style={{ strokeDasharray: 1 }} /> : <><rect x="5" y="5" width="8" height="8" rx="2" /><path d="M3 11V4.5A1.5 1.5 0 014.5 3H11" /></>}
          </svg>
          <span aria-live="polite">{done ? "Copied" : "Copy"}</span>
        </button>
      </div>
      <p role="status" className={`mt-2 h-5 text-[13px] text-dim transition-opacity duration-200 ${hint ? "opacity-100" : "opacity-0"}`}>{hint ? "Open this page on your iPhone to add it" : ""}</p>
    </div>
  );
}
