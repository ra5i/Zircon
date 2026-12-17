import { useRef, useState } from "react";
import { ios, kind } from "../env";

const QR = "M1 1h7v1h-7zM11 1h2v1h-2zM14 1h1v1h-1zM17 1h5v1h-5zM23 1h7v1h-7zM1 2h1v1h-1zM7 2h1v1h-1zM9 2h5v1h-5zM15 2h3v1h-3zM19 2h3v1h-3zM23 2h1v1h-1zM29 2h1v1h-1zM1 3h1v1h-1zM3 3h3v1h-3zM7 3h1v1h-1zM10 3h1v1h-1zM14 3h2v1h-2zM17 3h1v1h-1zM20 3h1v1h-1zM23 3h1v1h-1zM25 3h3v1h-3zM29 3h1v1h-1zM1 4h1v1h-1zM3 4h3v1h-3zM7 4h1v1h-1zM10 4h3v1h-3zM14 4h3v1h-3zM18 4h2v1h-2zM23 4h1v1h-1zM25 4h3v1h-3zM29 4h1v1h-1zM1 5h1v1h-1zM3 5h3v1h-3zM7 5h1v1h-1zM9 5h1v1h-1zM11 5h1v1h-1zM15 5h1v1h-1zM18 5h1v1h-1zM20 5h1v1h-1zM23 5h1v1h-1zM25 5h3v1h-3zM29 5h1v1h-1zM1 6h1v1h-1zM7 6h1v1h-1zM11 6h4v1h-4zM20 6h2v1h-2zM23 6h1v1h-1zM29 6h1v1h-1zM1 7h7v1h-7zM9 7h1v1h-1zM11 7h1v1h-1zM13 7h1v1h-1zM15 7h1v1h-1zM17 7h1v1h-1zM19 7h1v1h-1zM21 7h1v1h-1zM23 7h7v1h-7zM10 8h2v1h-2zM14 8h2v1h-2zM17 8h2v1h-2zM20 8h1v1h-1zM1 9h1v1h-1zM3 9h1v1h-1zM5 9h1v1h-1zM7 9h1v1h-1zM10 9h2v1h-2zM15 9h2v1h-2zM18 9h1v1h-1zM20 9h2v1h-2zM25 9h1v1h-1zM28 9h1v1h-1zM6 10h1v1h-1zM8 10h1v1h-1zM10 10h1v1h-1zM12 10h1v1h-1zM15 10h2v1h-2zM21 10h4v1h-4zM26 10h1v1h-1zM29 10h1v1h-1zM1 11h2v1h-2zM5 11h1v1h-1zM7 11h3v1h-3zM11 11h2v1h-2zM14 11h1v1h-1zM19 11h1v1h-1zM21 11h2v1h-2zM24 11h2v1h-2zM27 11h3v1h-3zM3 12h2v1h-2zM6 12h1v1h-1zM13 12h1v1h-1zM16 12h1v1h-1zM18 12h2v1h-2zM21 12h5v1h-5zM28 12h1v1h-1zM1 13h2v1h-2zM4 13h2v1h-2zM7 13h2v1h-2zM10 13h2v1h-2zM13 13h1v1h-1zM17 13h2v1h-2zM20 13h4v1h-4zM26 13h1v1h-1zM28 13h2v1h-2zM1 14h1v1h-1zM4 14h1v1h-1zM9 14h1v1h-1zM11 14h2v1h-2zM14 14h1v1h-1zM16 14h4v1h-4zM22 14h2v1h-2zM26 14h1v1h-1zM29 14h1v1h-1zM1 15h1v1h-1zM6 15h2v1h-2zM9 15h2v1h-2zM13 15h1v1h-1zM15 15h5v1h-5zM21 15h6v1h-6zM28 15h2v1h-2zM2 16h1v1h-1zM4 16h1v1h-1zM6 16h1v1h-1zM9 16h3v1h-3zM13 16h3v1h-3zM17 16h2v1h-2zM23 16h1v1h-1zM26 16h1v1h-1zM28 16h1v1h-1zM2 17h1v1h-1zM4 17h2v1h-2zM7 17h2v1h-2zM12 17h2v1h-2zM15 17h2v1h-2zM18 17h1v1h-1zM21 17h4v1h-4zM26 17h1v1h-1zM28 17h2v1h-2zM2 18h1v1h-1zM4 18h2v1h-2zM10 18h1v1h-1zM12 18h2v1h-2zM15 18h2v1h-2zM18 18h1v1h-1zM21 18h4v1h-4zM26 18h2v1h-2zM29 18h1v1h-1zM1 19h1v1h-1zM3 19h1v1h-1zM5 19h1v1h-1zM7 19h2v1h-2zM11 19h4v1h-4zM18 19h2v1h-2zM24 19h2v1h-2zM28 19h2v1h-2zM2 20h1v1h-1zM6 20h1v1h-1zM9 20h1v1h-1zM12 20h2v1h-2zM16 20h1v1h-1zM18 20h4v1h-4zM24 20h1v1h-1zM26 20h1v1h-1zM28 20h1v1h-1zM1 21h1v1h-1zM3 21h2v1h-2zM7 21h1v1h-1zM11 21h2v1h-2zM17 21h2v1h-2zM21 21h5v1h-5zM9 22h3v1h-3zM13 22h2v1h-2zM16 22h2v1h-2zM21 22h1v1h-1zM25 22h1v1h-1zM27 22h3v1h-3zM1 23h7v1h-7zM13 23h1v1h-1zM15 23h4v1h-4zM20 23h2v1h-2zM23 23h1v1h-1zM25 23h2v1h-2zM28 23h2v1h-2zM1 24h1v1h-1zM7 24h1v1h-1zM10 24h1v1h-1zM12 24h4v1h-4zM17 24h3v1h-3zM21 24h1v1h-1zM25 24h2v1h-2zM28 24h2v1h-2zM1 25h1v1h-1zM3 25h3v1h-3zM7 25h1v1h-1zM9 25h1v1h-1zM13 25h1v1h-1zM15 25h4v1h-4zM21 25h5v1h-5zM28 25h1v1h-1zM1 26h1v1h-1zM3 26h3v1h-3zM7 26h1v1h-1zM12 26h1v1h-1zM14 26h3v1h-3zM20 26h1v1h-1zM24 26h2v1h-2zM27 26h1v1h-1zM1 27h1v1h-1zM3 27h3v1h-3zM7 27h1v1h-1zM9 27h3v1h-3zM15 27h1v1h-1zM18 27h1v1h-1zM22 27h1v1h-1zM24 27h3v1h-3zM29 27h1v1h-1zM1 28h1v1h-1zM7 28h1v1h-1zM10 28h2v1h-2zM13 28h1v1h-1zM17 28h2v1h-2zM20 28h2v1h-2zM24 28h2v1h-2zM28 28h1v1h-1zM1 29h7v1h-7zM9 29h2v1h-2zM13 29h1v1h-1zM15 29h7v1h-7zM23 29h1v1h-1zM25 29h2v1h-2zM28 29h2v1h-2z";

function state() {
  if (kind === "android") return { tap: false, qr: false, main: false, note: "Zircon is for iPhone. Copy the source to add it there." };
  if (kind === "desktop") return { tap: false, qr: true, main: false, note: "" };
  if (kind === "ipad") return { tap: true, qr: false, main: false, note: "Zircon is built and tested on iPhone." };
  if (!ios) return { tap: true, qr: false, main: true, note: "Zircon needs a jailbroken iPhone on iOS 16." };
  if (ios.major === 16) return { tap: true, qr: false, main: true, note: `Your iPhone runs iOS ${ios.text}. Zircon is built for iOS 16 and needs a jailbreak and TrollStore.` };
  if (ios.major < 16) return { tap: true, qr: false, main: false, note: `Your iPhone runs iOS ${ios.text}. Zircon needs iOS 16. Rapid Shots also works on iOS 15.` };
  return { tap: true, qr: false, main: false, note: `Your iPhone runs iOS ${ios.text}. Zircon is made for iOS 16.` };
}

export function Get({ src }: { src: string }) {
  const [done, setDone] = useState(false);
  const ref = useRef<HTMLElement>(null);
  const timer = useRef(0);
  const s = state();
  const copy = async () => {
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
  const app = "btn relative overflow-hidden whitespace-nowrap max-[359px]:px-2 max-[359px]:text-[13px]";
  const soft = "border border-fg/10 bg-fg/5 hover:bg-fg/10";
  return (
    <div className="max-w-md">
      {s.note && <p className="mb-3 text-pretty text-[13px] leading-relaxed text-dim">{s.note}</p>}
      {s.tap && (
        <div className="mb-3 grid grid-cols-2 gap-3">
          <a className={`${app} ${s.main ? "bg-fg text-bg" : soft}`} href={`sileo://source/${src}`}>Add to Sileo</a>
          <a className={`${app} ${soft}`} href={`zbra://sources/add/${src}`}>Add to Zebra</a>
        </div>
      )}
      <div className="flex items-stretch gap-3">
        {s.qr && (
          <svg viewBox="-2 -2 35 35" role="img" aria-label="QR code that opens this page on your iPhone" className="h-28 w-28 shrink-0 rounded-2xl bg-white" shapeRendering="crispEdges">
            <path d={QR} fill="#111214" />
          </svg>
        )}
        <div className="flex min-w-0 flex-1 flex-col justify-center gap-2">
          {s.qr && <p className="text-[13px] leading-relaxed text-dim">Scan with your iPhone to add the source there</p>}
          <div className={`flex items-center gap-3 rounded-2xl border py-1.5 pl-4 pr-1.5 transition-colors duration-300 ${done ? "border-fg/40" : "border-fg/10"}`}>
            <code ref={ref} translate="no" className={`min-w-0 flex-1 truncate font-mono text-[13px] transition-colors duration-300 ${done ? "text-fg" : "text-dim"}`}>{src.replace("https://", "")}</code>
            <button type="button" onClick={copy} className={`${app} h-9 w-24 shrink-0 gap-1.5 rounded-xl px-0 text-[13px] ${done ? "bg-fg text-bg" : "bg-fg/5 hover:bg-fg/10"}`}>
              <svg width="14" height="14" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
                {done ? <path d="M3 8.5l3.2 3.2L13 4.8" pathLength={1} className="animate-[draw_.25s_ease-out]" style={{ strokeDasharray: 1 }} /> : <><rect x="5" y="5" width="8" height="8" rx="2" /><path d="M3 11V4.5A1.5 1.5 0 014.5 3H11" /></>}
              </svg>
              <span aria-live="polite">{done ? "Copied" : "Copy"}</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
