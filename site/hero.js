// Hero: a cut glass block over etched registration lines, rendered on a 2D canvas.
// Every pixel inside the block samples the backdrop at an offset taken from a bevel
// profile, so a straight line visibly shifts inside the block and returns where it exits.
(function () {
  const canvas = document.querySelector("canvas[data-lens]");
  if (!canvas || !canvas.getContext) return;
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  if (!ctx || !ctx.getImageData) return;

  const still = canvas.hasAttribute("data-still") ||
    window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  const box = canvas.parentElement;
  const MAX_PIXELS = still ? 2400000 : 1000000;

  // Block outline in units of the art box: a slab whose left face is cut on a slant.
  const BLOCK = [[0.40, 0.16], [0.92, 0.16], [0.92, 0.84], [0.28, 0.84]];

  let W = 0, H = 0, scale = 1, backdrop = null, progress = still ? 1 : 0, queued = false, visible = true;

  function drawBackdrop() {
    const off = document.createElement("canvas");
    off.width = W; off.height = H;
    const g = off.getContext("2d");
    g.fillStyle = "#17181b";
    g.fillRect(0, 0, W, H);

    const step = Math.round(28 * scale);
    g.strokeStyle = "rgba(255,255,255,0.055)";
    g.lineWidth = Math.max(1, scale);
    g.beginPath();
    for (let x = step / 2; x < W; x += step) { g.moveTo(Math.round(x) + 0.5, 0); g.lineTo(Math.round(x) + 0.5, H); }
    for (let y = step / 2; y < H; y += step) { g.moveTo(0, Math.round(y) + 0.5); g.lineTo(W, Math.round(y) + 0.5); }
    g.stroke();

    // Two etched alignment lines and their tick marks.
    g.strokeStyle = "rgba(238,238,234,0.92)";
    g.lineWidth = 1.6 * scale;
    for (const fy of [0.42, 0.58]) {
      const y = Math.round(H * fy);
      g.beginPath(); g.moveTo(0, y); g.lineTo(W, y); g.stroke();
      for (let x = step * 1.5; x < W; x += step * 2) {
        g.beginPath(); g.moveTo(x, y - 5 * scale); g.lineTo(x, y + 5 * scale); g.stroke();
      }
    }
    g.lineWidth = 1.2 * scale;
    g.strokeStyle = "rgba(238,238,234,0.55)";
    for (const [fx, fy] of [[0.08, 0.14], [0.08, 0.86], [0.98, 0.14], [0.98, 0.86]]) {
      const x = W * fx, y = H * fy, r = 7 * scale;
      g.beginPath(); g.moveTo(x - r, y); g.lineTo(x + r, y); g.moveTo(x, y - r); g.lineTo(x, y + r); g.stroke();
    }
    backdrop = g.getImageData(0, 0, W, H);
  }

  function outline(shift) {
    return BLOCK.map(([fx, fy]) => [fx * W + shift, fy * H]);
  }

  // Inward unit normals and offsets for each edge of a convex polygon (clockwise in screen space).
  function edges(poly) {
    return poly.map((a, i) => {
      const b = poly[(i + 1) % poly.length];
      const dx = b[0] - a[0], dy = b[1] - a[1], len = Math.hypot(dx, dy);
      const nx = -dy / len, ny = dx / len;
      return { nx, ny, c: -(nx * a[0] + ny * a[1]) };
    });
  }

  function render() {
    queued = false;
    if (!backdrop) return;
    const shift = (1 - ease(progress)) * W * 0.14;
    const poly = outline(shift);
    const E = edges(poly);
    const bevel = 40 * scale, depth = 13 * scale, lift = 16 * scale;

    ctx.putImageData(backdrop, 0, 0);
    ctx.save();
    ctx.shadowColor = "rgba(0,0,0,0.55)";
    ctx.shadowBlur = 26 * scale;
    ctx.shadowOffsetY = 12 * scale;
    ctx.fillStyle = "#17181b";
    ctx.beginPath();
    poly.forEach(([x, y], i) => (i ? ctx.lineTo(x, y) : ctx.moveTo(x, y)));
    ctx.closePath();
    ctx.fill();
    ctx.restore();

    const xs = poly.map((p) => p[0]), ys = poly.map((p) => p[1]);
    const x0 = Math.max(0, Math.floor(Math.min(...xs)) - 1), x1 = Math.min(W, Math.ceil(Math.max(...xs)) + 1);
    const y0 = Math.max(0, Math.floor(Math.min(...ys)) - 1), y1 = Math.min(H, Math.ceil(Math.max(...ys)) + 1);
    const out = ctx.getImageData(x0, y0, x1 - x0, y1 - y0);
    const o = out.data, src = backdrop.data, bw = x1 - x0;
    const lx = -0.6, ly = -0.8;

    for (let y = y0; y < y1; y++) {
      for (let x = x0; x < x1; x++) {
        let d = Infinity, wx = 0, wy = 0, wsum = 0;
        for (const e of E) {
          const s = e.nx * (x + 0.5) + e.ny * (y + 0.5) + e.c;
          if (s < d) d = s;
          const w = Math.exp(-Math.max(s, 0) / (bevel * 0.35));
          wx += e.nx * w; wy += e.ny * w; wsum += w;
        }
        if (d <= -0.5) continue;
        const cover = Math.min(1, d + 0.5);
        const nl = Math.hypot(wx, wy) || 1;
        const nx = wx / nl, ny = wy / nl;
        const t = Math.min(1, Math.max(0, d) / bevel);
        const slope = (1 - t) * (1 - t);
        const sx = Math.round(x - nx * slope * depth * 2.2);
        const sy = Math.round(y - ny * slope * depth * 2.2 + lift * smooth(t) * (0.2 + 1.6 * ((y - y0) / (y1 - y0))));
        const si = ((Math.min(H - 1, Math.max(0, sy)) * W) + Math.min(W - 1, Math.max(0, sx))) * 4;

        const facing = -(nx * lx + ny * ly);
        const light = facing > 0 ? 78 * slope * facing : 0;
        const dark = facing < 0 ? 1 - 0.42 * slope * -facing : 1;
        const sheen = 10 + 14 * Math.max(0, 1 - Math.abs((x - x0) / bw - (y - y0) / (y1 - y0) * 0.6 - 0.25) * 4);
        const di = ((y - y0) * bw + (x - x0)) * 4;
        for (let c = 0; c < 3; c++) {
          const glass = Math.min(255, src[si + c] * dark * 1.04 + light + sheen);
          o[di + c] = o[di + c] * (1 - cover) + glass * cover;
        }
      }
    }
    ctx.putImageData(out, x0, y0);

    // Polished rim along the lit faces, dark return along the others.
    ctx.lineWidth = 1.2 * scale;
    poly.forEach((a, i) => {
      const b = poly[(i + 1) % poly.length], e = E[i];
      const facing = -(e.nx * lx + e.ny * ly);
      ctx.strokeStyle = facing > 0 ? `rgba(255,255,255,${0.35 + 0.5 * facing})` : "rgba(0,0,0,0.45)";
      ctx.beginPath(); ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]); ctx.stroke();
    });
    canvas.dataset.rendered = "true";
    box.classList.add("live");
  }

  function smooth(t) { return t * t * (3 - 2 * t); }
  function ease(p) { return 1 - Math.pow(1 - p, 3); }

  function resize() {
    const rect = box.getBoundingClientRect();
    if (!rect.width || !rect.height) return;
    scale = Math.min(window.devicePixelRatio || 1, 2, Math.sqrt(MAX_PIXELS / (rect.width * rect.height)));
    W = Math.round(rect.width * scale);
    H = Math.round(rect.height * scale);
    canvas.width = W; canvas.height = H;
    drawBackdrop();
    render();
  }

  function onScroll() {
    if (still || !visible) return;
    const p = Math.min(1, Math.max(0, window.scrollY / Math.max(1, window.innerHeight * 0.35)));
    if (Math.abs(p - progress) < 0.002) return;
    progress = p;
    if (!queued) { queued = true; requestAnimationFrame(render); }
  }

  if ("IntersectionObserver" in window) {
    new IntersectionObserver((entries) => { visible = entries[0].isIntersecting; if (visible) onScroll(); })
      .observe(box);
  }
  if ("ResizeObserver" in window) new ResizeObserver(resize).observe(box);
  else window.addEventListener("resize", resize);
  if (!still) window.addEventListener("scroll", onScroll, { passive: true });
  window.matchMedia("(prefers-reduced-motion: reduce)").addEventListener?.("change", (m) => {
    if (m.matches) { progress = 1; window.removeEventListener("scroll", onScroll); render(); }
  });
  resize();
  onScroll();
})();
