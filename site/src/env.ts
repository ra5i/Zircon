export type Kind = "iphone" | "ipad" | "android" | "desktop";
export type Tier = "low" | "mid" | "high";

const nav = navigator as Navigator & { deviceMemory?: number; connection?: { saveData?: boolean }; userAgentData?: { brands: { brand: string }[] } };
const ask = new URLSearchParams(location.search);
const ua = nav.userAgent;

export const kind: Kind = (ask.get("as") as Kind | null)
  ?? (/iPhone|iPod/.test(ua) ? "iphone" : /iPad/.test(ua) || (/Macintosh/.test(ua) && nav.maxTouchPoints > 1) ? "ipad" : /Android/.test(ua) ? "android" : "desktop");

function version() {
  const forced = ask.get("ios");
  if (forced) return { major: parseInt(forced, 10), text: forced };
  if (kind !== "iphone" && kind !== "ipad") return null;
  const os = ua.match(/OS (\d+)_(\d+)/), app = ua.match(/Version\/(\d+)\.(\d+)/);
  if (app && (!os || +app[1] > +os[1])) return { major: +app[1], text: `${app[1]}.${app[2]}` };
  if (!os) return null;
  if (+os[1] >= 18 && !app) return { major: 18, text: "18 or later" };
  return { major: +os[1], text: `${os[1]}.${os[2]}` };
}
export const ios = version();

export const blink = !!nav.userAgentData?.brands.some((b) => b.brand === "Chromium");

function start(): Tier {
  const q = ask.get("tier");
  if (q === "low" || q === "mid" || q === "high") return q;
  if ((ios && ios.major <= 15) || (nav.deviceMemory ?? 8) <= 2 || (nav.hardwareConcurrency ?? 8) <= 2 || nav.connection?.saveData) return "low";
  if (kind === "android" || (kind === "iphone" && Math.min(screen.width, screen.height) <= 375)) return "mid";
  return "high";
}

export const env = { tier: start() };
const subs = new Set<() => void>();
export const onTier = (fn: () => void) => {
  subs.add(fn);
  return () => { subs.delete(fn); };
};

const root = document.documentElement;
root.dataset.tier = env.tier;
root.dataset.kind = kind;

let id = 0, prev = 0, until = 0, n = 0, late = 0, bad = 0;
const tick = (t: number) => {
  if (prev && !document.hidden) {
    n++;
    if (t - prev > 26) late++;
    if (n === 40) {
      bad = late > 14 ? bad + 1 : 0;
      n = late = 0;
      if (bad === 2 && env.tier !== "low" && !ask.get("tier")) {
        env.tier = env.tier === "high" ? "mid" : "low";
        root.dataset.tier = env.tier;
        bad = 0;
        subs.forEach((f) => f());
      }
    }
  }
  prev = t;
  if (t < until) id = requestAnimationFrame(tick);
  else id = prev = 0;
};
addEventListener("scroll", () => {
  until = performance.now() + 150;
  id ||= requestAnimationFrame(tick);
}, { passive: true });
