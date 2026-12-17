import { useEffect, useRef, useState } from "react";
import { env } from "../env";
import type { Paintable } from "../glassbar";
import { calm } from "../motion";
import { usePkgs } from "../pkgs";

const W = 300, H = 640, URL_TEXT = "ra5i.github.io/Zircon";
const SHOTS = ["ready", "components", "done"];

function Sources({ on }: { on: boolean }) {
  const [n, set] = useState(calm ? URL_TEXT.length : 0);
  useEffect(() => {
    if (calm) return;
    if (!on) return set(0);
    const id = window.setInterval(() => set((v) => Math.min(URL_TEXT.length, v + 1)), 60);
    return () => clearInterval(id);
  }, [on]);
  const full = n === URL_TEXT.length;
  return (
    <div className="px-4 pt-20">
      <p className="text-[30px] font-semibold">Sources</p>
      <div className="mt-4 rounded-2xl bg-[#1c1d20] px-4 py-3">
        <p className="text-[12px] text-[#929499]">Add source</p>
        <p className="mt-1 h-6 text-[16px]">{URL_TEXT.slice(0, n)}<span className={full ? "hidden" : ""}>|</span></p>
      </div>
      <p className={`mt-3 rounded-2xl py-3 text-center text-[15px] font-semibold transition-colors duration-300 ${full ? "bg-[#f4f3ef] text-[#111214]" : "bg-[#2a2b2f] text-[#929499]"}`}>Add</p>
    </div>
  );
}

function Fetch({ on }: { on: boolean }) {
  const all = usePkgs();
  const [step, set] = useState(calm ? 2 : 0);
  useEffect(() => {
    if (calm) return;
    if (!on) return set(0);
    const a = window.setTimeout(() => set(1), 500), b = window.setTimeout(() => set(2), 1900);
    return () => { clearTimeout(a); clearTimeout(b); };
  }, [on]);
  return (
    <div className="flex flex-col items-center px-4 pt-20 text-center">
      <img src="./pkg/zircon.png" alt="" width={104} height={104} className="rounded-3xl" />
      <p className="mt-4 text-[30px] font-semibold">Zircon</p>
      <p className="text-[14px] text-[#929499]">Run newer apps on older iOS</p>
      <p className="relative mt-5 w-40 overflow-hidden rounded-full bg-[#26272b] py-2.5 text-[15px] font-semibold [clip-path:inset(0_round_999px)]">
        <span className={`absolute inset-0 origin-left bg-[#f4f3ef] transition-transform ease-linear ${step ? "scale-x-100 duration-[1400ms]" : "scale-x-0 duration-0"}`} />
        <span className={`relative transition-colors delay-500 ${step ? "text-[#111214]" : ""}`}>{step === 2 ? "Open" : "Get"}</span>
      </p>
      <ul className="mt-10 w-full text-left text-[13px] text-[#929499]">
        <li className="flex justify-between border-t border-white/10 py-3"><span>Zircon</span><span>{all["com.ra5i.zircon"].v}</span></li>
        <li className="flex justify-between border-t border-white/10 py-3"><span>Zircon Libraries</span><span>{all["com.ra5i.zircon-libraries"].v}</span></li>
      </ul>
    </div>
  );
}

export function Phone({ at, label, near, ready }: { at: number; label: string; near: boolean; ready: boolean }) {
  const box = useRef<HTMLDivElement>(null);
  const body = useRef<HTMLDivElement>(null);
  const vid = useRef<HTMLVideoElement>(null);
  const now = useRef(at);
  now.current = at;
  const low = env.tier === "low" || calm;

  useEffect(() => {
    const el = box.current!, phone = body.current!;
    const fit = () => el.style.setProperty("--k", String(Math.min(el.clientWidth / (W + 40), el.clientHeight / (H + 16), 1.25)));
    const ro = new ResizeObserver(fit);
    ro.observe(el);
    fit();
    const shots = SHOTS.map((n) => {
      const i = new Image();
      i.src = `./shots/${n}.jpg`;
      return i;
    });
    (phone as Paintable).paint = (g, x, y, w, h) => {
      const edge = w * 0.035;
      const plate = (px: number, py: number, pw: number, ph: number, r: number, c: string) => {
        g.beginPath();
        g.moveTo(px + r, py);
        g.arcTo(px + pw, py, px + pw, py + ph, r);
        g.arcTo(px + pw, py + ph, px, py + ph, r);
        g.arcTo(px, py + ph, px, py, r);
        g.arcTo(px, py, px + pw, py, r);
        g.fillStyle = c;
        g.fill();
      };
      plate(x, y, w, h, w * 0.16, "#b9bcc2");
      plate(x + edge * 0.4, y + edge * 0.4, w - edge * 0.8, h - edge * 0.8, w * 0.15, "#050506");
      const v = vid.current;
      const shot = now.current === 4 && v && v.readyState > 1 ? v : shots[Math.min(2, now.current - 2)];
      if (shot && (shot === v || (shot as HTMLImageElement).naturalWidth)) g.drawImage(shot, x + edge, y + edge, w - edge * 2, h - edge * 2);
      else plate(x + edge, y + edge, w - edge * 2, h - edge * 2, w * 0.13, "#0d0e0f");
      plate(x + w * 0.35, y + edge * 1.8, w * 0.3, w * 0.085, w * 0.042, "#000");
    };
    const move = (e: PointerEvent) => {
      if (e.pointerType !== "mouse" || low) return;
      phone.style.setProperty("--mx", `${(e.clientX / innerWidth - 0.5) * 14}deg`);
      phone.style.setProperty("--my", `${(e.clientY / innerHeight - 0.5) * -8}deg`);
    };
    addEventListener("pointermove", move, { passive: true });
    return () => {
      ro.disconnect();
      removeEventListener("pointermove", move);
    };
  }, [low]);

  useEffect(() => {
    const v = vid.current;
    if (!v) return;
    if (at !== 4 || !near) return v.pause();
    v.currentTime = 0;
    v.play().catch(() => {});
  }, [at, near, ready]);

  const panel = (i: number) => (
    <div key={i} className="absolute inset-0 transition-transform duration-500 ease-[cubic-bezier(.3,1,.3,1)] motion-reduce:transition-none" style={{ transform: `translate3d(${(i - at) * 101}%,0,0)` }}>
      {i === 0 && <Sources on={at === 0 && near} />}
      {i === 1 && <Fetch on={at === 1 && near} />}
      {i > 1 && i < 4 && ready && <img src={`./shots/${SHOTS[i - 2]}.jpg`} alt="" decoding="async" className="h-full w-full object-cover" />}
      {i === 4 && ready && (low
        ? <img src="./shots/done.jpg" alt="" decoding="async" className="h-full w-full object-cover" />
        : <video ref={vid} src="./shots/patch.mp4" poster="./shots/ready.jpg" muted playsInline preload="none" className="h-full w-full object-cover" />)}
    </div>
  );

  return (
    <div ref={box} role="img" aria-label={`iPhone showing: ${label}`} className="absolute inset-0 grid place-items-center">
      <div aria-hidden className="relative [perspective:1600px]" style={{ width: `calc(${W}px * var(--k, 1))`, height: `calc(${H}px * var(--k, 1))` }}>
        <div ref={body} data-live={at === 4 || undefined} className="phone absolute left-1/2 top-1/2" style={{ width: W, height: H }}>
          {!low && [10, 8, 6, 4, 2].map((z) => <span key={z} className="absolute inset-0 rounded-[48px] bg-[#8d9096]" style={{ transform: `translateZ(-${z}px)` }} />)}
          <div className="absolute inset-0 rounded-[48px] bg-[linear-gradient(145deg,#e4e6ea,#8a8d93_45%,#c6c9ce)] p-[3px]">
            <div className="h-full w-full rounded-[45px] bg-[#050506] p-[7px]">
              <div className="relative h-full w-full overflow-hidden rounded-[39px] bg-[#0d0e0f] text-[#f4f3ef] [clip-path:inset(0_round_39px)]">
                {[0, 1, 2, 3, 4].map(panel)}
              </div>
            </div>
          </div>
          <span className="absolute left-1/2 top-[19px] h-[25px] w-[88px] -translate-x-1/2 rounded-full bg-black" />
        </div>
      </div>
    </div>
  );
}
