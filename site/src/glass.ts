// Liquid glass. Chromium can run an SVG filter on what is behind an element (backdrop-filter: url()),
// so there each panel gets a displacement map shaped like its own rounded rectangle: the backdrop is
// bent near the rim, as a thick lens would, and left alone in the middle. Safari and Firefox keep the
// CSS fallback (blur and saturation), which is set in style.css.

const NS = "http://www.w3.org/2000/svg";
const BEZEL = 22;      // px from the edge over which light is bent
const STRENGTH = 34;   // largest displacement, px

function supportsRefraction(): boolean {
  const brands = (navigator as Navigator & { userAgentData?: { brands: { brand: string }[] } }).userAgentData?.brands;
  return !!brands?.some((b) => /Chromium/.test(b.brand)) && CSS.supports("backdrop-filter", "url(#a)");
}

/** A displacement map: red is the x shift, green the y shift, 128 meaning none. */
function displacementMap(w: number, h: number, radius: number): string {
  const canvas = document.createElement("canvas");
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext("2d")!;
  const image = ctx.createImageData(w, h);
  const r = Math.min(radius, w / 2, h / 2);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      // Signed distance to the rounded rectangle's edge and the outward normal there.
      const qx = Math.abs(x + 0.5 - w / 2) - (w / 2 - r);
      const qy = Math.abs(y + 0.5 - h / 2) - (h / 2 - r);
      const ox = Math.max(qx, 0), oy = Math.max(qy, 0);
      const outside = Math.hypot(ox, oy);
      const dist = r - (outside + Math.min(Math.max(qx, qy), 0)); // depth inside the shape
      let nx = 0, ny = 0;
      if (outside > 0) { nx = ox / outside; ny = oy / outside; }
      else if (qx > qy) nx = 1; else ny = 1;
      nx *= Math.sign(x + 0.5 - w / 2);
      ny *= Math.sign(y + 0.5 - h / 2);
      const t = Math.max(0, 1 - dist / BEZEL);
      const k = t * t * (3 - 2 * t);           // smooth falloff toward the middle
      const i = (y * w + x) * 4;
      image.data[i] = 128 - nx * k * 127;      // pull the backdrop inward at the rim
      image.data[i + 1] = 128 - ny * k * 127;
      image.data[i + 2] = 128;
      image.data[i + 3] = 255;
    }
  }
  ctx.putImageData(image, 0, 0);
  return canvas.toDataURL();
}

export function refractGlass(panels: NodeListOf<HTMLElement>): void {
  if (!panels.length || !supportsRefraction()) return;
  const svg = document.createElementNS(NS, "svg");
  svg.setAttribute("aria-hidden", "true");
  svg.style.cssText = "position:absolute;width:0;height:0;overflow:hidden";
  document.body.prepend(svg);

  panels.forEach((panel, n) => {
    const id = `glass-${n}`;
    const filter = document.createElementNS(NS, "filter");
    filter.id = id;
    filter.setAttribute("color-interpolation-filters", "sRGB");
    filter.innerHTML =
      `<feImage result="map" preserveAspectRatio="none"/>` +
      `<feDisplacementMap in="SourceGraphic" in2="map" scale="${STRENGTH}" xChannelSelector="R" yChannelSelector="G"/>`;
    svg.append(filter);
    const image = filter.querySelector("feImage")!;

    const draw = () => {
      const { width, height } = panel.getBoundingClientRect();
      const w = Math.round(width), h = Math.round(height);
      if (!w || !h) return;
      const radius = parseFloat(getComputedStyle(panel).borderTopLeftRadius) || 0;
      image.setAttribute("href", displacementMap(w, h, radius));
      for (const [k, v] of [["x", 0], ["y", 0], ["width", w], ["height", h]] as const) image.setAttribute(k, String(v));
      panel.style.setProperty("--refract", `url(#${id})`);
      panel.classList.add("refract");
    };
    // Redraw once the size settles: the map is a per-pixel loop, too slow to run every frame while a
    // list row opens. In between, the old map is stretched to fit (preserveAspectRatio="none").
    let pending = 0, first = true;
    new ResizeObserver(() => {
      clearTimeout(pending);
      if (first) { first = false; draw(); return; }
      pending = window.setTimeout(draw, 160);
    }).observe(panel);
  });
}

/** Moves the light: a soft spot in the backdrop and the highlight on each panel follow the pointer. */
export function trackLight(root: HTMLElement): void {
  let frame = 0;
  addEventListener("pointermove", (e) => {
    cancelAnimationFrame(frame);
    frame = requestAnimationFrame(() => {
      root.style.setProperty("--px", `${e.clientX}px`);
      root.style.setProperty("--py", `${e.clientY}px`);
      document.querySelectorAll<HTMLElement>(".glass").forEach((panel) => {
        const box = panel.getBoundingClientRect();
        panel.style.setProperty("--mx", `${((e.clientX - box.left) / box.width) * 100}%`);
        panel.style.setProperty("--my", `${((e.clientY - box.top) / box.height) * 100}%`);
      });
    });
  }, { passive: true });
}
