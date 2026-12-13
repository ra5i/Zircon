import { gsap, ScrollTrigger, calm } from "./motion";

const TONES: Record<string, [string, string, string, string]> = {
  base: ["244 243 239", "255 255 255", "13 14 15", "24 25 27"],
  blue: ["222 233 243", "246 250 254", "10 21 34", "19 34 52"],
  honey: ["244 230 207", "253 247 236", "31 21 9", "48 35 18"],
  moss: ["228 236 218", "248 251 243", "17 24 12", "29 40 22"],
};

export function tones() {
  const dark = matchMedia("(prefers-color-scheme: dark)");
  let now = "base";
  const set = (name: string) => {
    now = name;
    const [lb, lc, db, dc] = TONES[name];
    gsap.to(document.documentElement, { "--bg": dark.matches ? db : lb, "--card": dark.matches ? dc : lc, duration: calm ? 0 : 0.7, ease: "power2.out", overwrite: "auto" });
  };
  const all = [...document.querySelectorAll<HTMLElement>("[data-tone]")].map((el) =>
    ScrollTrigger.create({ trigger: el, start: "top 55%", end: "bottom 55%", onToggle: (s) => s.isActive ? set(el.dataset.tone!) : now === el.dataset.tone && set("base") }));
  const flip = () => set(now);
  dark.addEventListener("change", flip);
  return () => {
    dark.removeEventListener("change", flip);
    all.forEach((s) => s.kill());
    document.documentElement.style.removeProperty("--bg");
    document.documentElement.style.removeProperty("--card");
  };
}
