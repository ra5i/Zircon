import { env } from "./env";
import { glass } from "./glass";
import { calm, gsap } from "./motion";

const PAD = 6;
const HIT = ".btn, header nav a";

export function liquid() {
  if (calm || env.tier === "low") return () => {};
  const out = document.createElement("canvas");
  let draw: ReturnType<typeof glass> | undefined;
  let was = "";
  const scene = document.createElement("canvas"), c = scene.getContext("2d")!;
  const icons = new Map<string, HTMLImageElement>();
  let el: HTMLElement | null = null, view: HTMLCanvasElement | null = null, id = 0;
  const s = { x: 0, y: 0, grow: 0, lift: 0 };

  const icon = (svg: SVGElement, color: string) => {
    const src = new XMLSerializer().serializeToString(svg).replaceAll("currentColor", color);
    let img = icons.get(src);
    if (!img) {
      img = new Image();
      img.src = `data:image/svg+xml,${encodeURIComponent(src)}`;
      icons.set(src, img);
    }
    return img;
  };

  const end = () => {
    cancelAnimationFrame(id);
    id = 0;
    view?.remove();
    view = null;
    el = null;
  };

  const frame = () => {
    if (!el || !view || !el.isConnected) return end();
    const dpr = Math.min(devicePixelRatio, 3);
    const w = el.offsetWidth, h = el.offsetHeight, W = w + PAD * 2, H = h + PAD * 2;
    const pw = Math.round(W * dpr), ph = Math.round(H * dpr);
    if (scene.width !== pw || scene.height !== ph) {
      scene.width = out.width = pw;
      scene.height = out.height = ph;
    }
    if (view.width !== pw || view.height !== ph) {
      view.width = pw;
      view.height = ph;
    }
    view.style.width = `${W}px`;
    view.style.height = `${H}px`;
    const css = getComputedStyle(el);
    const page = getComputedStyle(document.documentElement).getPropertyValue("--bg").trim().split(/\s+/).join(",");
    const radius = Math.min(parseFloat(css.borderTopLeftRadius) || h / 2, h / 2);
    const plate = () => {
      c.beginPath();
      c.moveTo(PAD + radius, PAD);
      c.arcTo(PAD + w, PAD, PAD + w, PAD + h, radius);
      c.arcTo(PAD + w, PAD + h, PAD, PAD + h, radius);
      c.arcTo(PAD, PAD + h, PAD, PAD, radius);
      c.arcTo(PAD, PAD, PAD + w, PAD, radius);
      c.fill();
    };
    c.setTransform(dpr, 0, 0, dpr, 0, 0);
    c.fillStyle = `rgb(${page})`;
    c.fillRect(0, 0, W, H);
    c.fillStyle = css.backgroundColor;
    plate();
    const box = el.getBoundingClientRect(), k = w / box.width;
    const walk = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    const range = document.createRange();
    c.textBaseline = "middle";
    c.textAlign = "left";
    while (walk.nextNode()) {
      const n = walk.currentNode, text = n.textContent!.trim();
      if (!text) continue;
      const st = getComputedStyle(n.parentElement!);
      range.selectNodeContents(n);
      const r = range.getBoundingClientRect();
      c.font = `${st.fontWeight} ${st.fontSize} ${st.fontFamily}`;
      c.fillStyle = st.color;
      c.fillText(text, PAD + (r.left - box.left) * k, PAD + (r.top + r.height / 2 - box.top) * k);
    }
    el.querySelectorAll("svg").forEach((svg) => {
      const img = icon(svg, getComputedStyle(svg).color), r = svg.getBoundingClientRect();
      if (img.complete && img.naturalWidth) c.drawImage(img, PAD + (r.left - box.left) * k, PAD + (r.top - box.top) * k, r.width * k, r.height * k);
    });
    const small = h * 0.46;
    const hw = small + (w / 2 - small) * s.grow, hh = small + (h / 2 - small) * s.grow;
    const x = PAD + s.x + (w / 2 - s.x) * s.grow, y = PAD + s.y + (h / 2 - s.y) * s.grow;
    const sig = [x, y, hw, hh, s.lift, css.backgroundColor, el.textContent].join();
    if (sig === was) {
      id = 0;
      return;
    }
    was = sig;
    draw!(scene, [x * dpr, y * dpr, hw * dpr, hh * dpr], s.lift, dpr);
    const v = view.getContext("2d")!;
    v.clearRect(0, 0, pw, ph);
    v.drawImage(out, 0, 0);
    id = requestAnimationFrame(frame);
  };

  const place = (e: MouseEvent) => {
    const r = el!.getBoundingClientRect();
    if (!e.clientX && !e.clientY) return { x: el!.offsetWidth / 2, y: el!.offsetHeight / 2 };
    return { x: ((e.clientX - r.left) / r.width) * el!.offsetWidth, y: ((e.clientY - r.top) / r.height) * el!.offsetHeight };
  };
  const wake = () => { id ||= requestAnimationFrame(frame); };
  const take = (next: HTMLElement, e: MouseEvent) => {
    draw ??= glass(out, true);
    if (!draw) return;
    if (next === el) return wake();
    end();
    gsap.killTweensOf(s);
    el = next;
    view = document.createElement("canvas");
    view.setAttribute("aria-hidden", "true");
    view.setAttribute("data-skip", "");
    view.style.cssText = `position:absolute;pointer-events:none;z-index:30;left:0;top:0`;
    el.parentElement!.appendChild(view);
    if (getComputedStyle(el.parentElement!).position === "static") el.parentElement!.style.position = "relative";
    view.style.left = `${el.offsetLeft - PAD}px`;
    view.style.top = `${el.offsetTop - PAD}px`;
    Object.assign(s, place(e), { grow: 0, lift: 0 });
    was = "";
    wake();
  };
  const find = (e: Event) => (e.target as Element).closest?.<HTMLElement>(HIT) ?? null;

  const press = (e: MouseEvent) => {
    const t = find(e);
    if (!t) return;
    take(t, e);
    if (!el) return;
    Object.assign(s, place(e));
    gsap.killTweensOf(s);
    gsap.timeline({ onComplete: end })
      .fromTo(s, { grow: 0, lift: 1 }, { grow: 1, duration: 0.45, ease: "expo.out" })
      .to(s, { lift: 0, duration: 0.35, ease: "power2.in" }, 0.3);
    gsap.fromTo(t, { scale: 0.93 }, { scale: 1, duration: 0.7, ease: "elastic.out(1, 0.45)", clearProps: "transform", overwrite: true });
  };
  const over = (e: PointerEvent) => {
    if (e.pointerType !== "mouse") return;
    const t = find(e);
    if (t && t.matches(".btn")) {
      take(t, e);
      if (!el) return;
      if (s.grow < 0.02) gsap.to(s, { ...place(e), duration: 0.25, ease: "power2.out", overwrite: "auto" });
      if (s.lift < 0.02) gsap.to(s, { lift: 0.8, duration: 0.25, overwrite: "auto" });
    } else if (el && s.grow < 0.02) end();
  };

  addEventListener("click", press);
  addEventListener("pointermove", over, { passive: true });
  return () => {
    removeEventListener("click", press);
    removeEventListener("pointermove", over);
    end();
  };
}
