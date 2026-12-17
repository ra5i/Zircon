import { env, onTier } from "./env";

export type Paint = (g: CanvasRenderingContext2D, x: number, y: number, w: number, h: number) => void;
export type Paintable = Element & { paint?: Paint };

type Layer = { el: Element; fade: boolean; x: number; y: number; w: number; h: number; a: number; at: number };
type Clip = { l: Layer; x: number; y: number; w: number; h: number };
type Item = { l: Layer; x: number; y: number; w: number; h: number; a: number; own?: boolean; live?: boolean; clip?: Clip; draw: Paint };

const FS = `precision mediump float;
uniform sampler2D tex;
uniform vec2 res;
uniform float px;
void main(){
  vec2 p=vec2(gl_FragCoord.x,res.y-gl_FragCoord.y);
  float r=res.y*.5;
  vec2 d=p-vec2(clamp(p.x,r,res.x-r),r);
  float len=max(length(d),1.),t=clamp(1.-(r-len)/(20.*px),0.,1.);
  vec2 q=(p-d/len*(1.-sqrt(1.-t*t))*22.*px)/res;
  vec2 a=vec2(.9*px,.9*px)/res,b=vec2(a.x,-a.y);
  vec4 c=texture2D(tex,q)*.28+(texture2D(tex,q+a)+texture2D(tex,q-a)+texture2D(tex,q+b)+texture2D(tex,q-b))*.18;
  float rim=pow(t,8.)*max(-d.y/len,0.)*.16;
  gl_FragColor=vec4(c.rgb+rim,1.);
}`;

function bender(cv: HTMLCanvasElement) {
  const gl = cv.getContext("webgl", { antialias: false, alpha: false, powerPreference: "low-power" });
  if (!gl) return null;
  let res: WebGLUniformLocation | null = null, px: WebGLUniformLocation | null = null;
  const make = () => {
    const pg = gl.createProgram()!;
    for (const [type, src] of [[gl.VERTEX_SHADER, "attribute vec2 p;void main(){gl_Position=vec4(p,0.,1.);}"], [gl.FRAGMENT_SHADER, FS]] as const) {
      const s = gl.createShader(type)!;
      gl.shaderSource(s, src);
      gl.compileShader(s);
      gl.attachShader(pg, s);
    }
    gl.linkProgram(pg);
    if (!gl.getProgramParameter(pg, gl.LINK_STATUS)) return false;
    gl.useProgram(pg);
    gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    const loc = gl.getAttribLocation(pg, "p");
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
    gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
    for (const [n, v] of [[gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE], [gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR]])
      gl.texParameteri(gl.TEXTURE_2D, n, v);
    res = gl.getUniformLocation(pg, "res");
    px = gl.getUniformLocation(pg, "px");
    return true;
  };
  if (!make()) return null;
  return {
    make,
    draw(scene: HTMLCanvasElement, k: number) {
      if (gl.isContextLost()) return;
      gl.viewport(0, 0, cv.width, cv.height);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, gl.RGB, gl.UNSIGNED_BYTE, scene);
      gl.uniform2f(res, cv.width, cv.height);
      gl.uniform1f(px, k);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    },
  };
}

const clear = (c: string) => !c || c === "transparent" || /,\s*0\)$|\/\s*0\)$/.test(c);

function round(g: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number) {
  r = Math.max(0, Math.min(r, w / 2, h / 2));
  g.beginPath();
  g.moveTo(x + r, y);
  g.arcTo(x + w, y, x + w, y + h, r);
  g.arcTo(x + w, y + h, x, y + h, r);
  g.arcTo(x, y + h, x, y, r);
  g.arcTo(x, y, x + w, y, r);
  g.closePath();
}

export function glassbar(bar: HTMLElement) {
  const clip = document.createElement("div"), out = document.createElement("canvas"), ink = document.createElement("canvas");
  clip.className = "lens";
  clip.setAttribute("aria-hidden", "true");
  clip.append(out);
  const bent = bender(out);
  const g = ink.getContext("2d", { alpha: false });
  if (!bent || !g) return null;
  bar.prepend(clip);

  const icons = new Map<string, HTMLImageElement>();
  const range = document.createRange();
  const parts = [...document.querySelectorAll("#root > main > *, #root > footer")];
  const drawn = new Map<Element, Item[]>(), dirty = new Set<Element>();
  let items: Item[] = [], bg = "#000", built = 0, id = 0, until = 0, frame = 0, later = 0, k = 1;

  const kick = (ms = 250) => {
    until = Math.max(until, performance.now() + ms);
    id ||= requestAnimationFrame(step);
  };
  const stale = () => {
    parts.forEach((p) => dirty.add(p));
    kick();
  };

  const icon = (svg: Element, color: string) => {
    let src = new XMLSerializer().serializeToString(svg).replaceAll("currentColor", color);
    if (!svg.hasAttribute("width")) src = src.replace("<svg", '<svg width="128" height="128"');
    let img = icons.get(src);
    if (!img) {
      img = new Image();
      img.onload = stale;
      img.src = `data:image/svg+xml,${encodeURIComponent(src)}`;
      icons.set(src, img);
    }
    return img;
  };

  const mk = (el: Element, fade: boolean): Layer => {
    const r = el.getBoundingClientRect();
    return { el, fade, x: r.left, y: r.top, w: r.width, h: r.height, a: 1, at: -1 };
  };

  const add = (l: Layer, r: DOMRect, a: number, draw: Paint, cut?: Clip, more?: Partial<Item>) => {
    items.push({ l, x: r.left - l.x, y: r.top - l.y, w: r.width, h: r.height, a, clip: cut, draw, ...more });
  };

  const words = (node: Text, st: CSSStyleDeclaration, l: Layer, a: number, cut?: Clip) => {
    if (clear(st.color)) return;
    const font = `${st.fontStyle} ${st.fontWeight} ${st.fontSize} ${st.fontFamily}`, color = st.color;
    g.font = font;
    const m = g.measureText("Hg"), size = parseFloat(st.fontSize);
    const up = m.fontBoundingBoxAscent ?? size * 0.92, down = m.fontBoundingBoxDescent ?? size * 0.24;
    for (const hit of node.data.matchAll(/\S+/g)) {
      range.setStart(node, hit.index);
      range.setEnd(node, hit.index + hit[0].length);
      const r = range.getClientRects()[0];
      if (!r || !r.width) continue;
      const base = (r.height - up - down) / 2 + up, s = hit[0], w = r.width;
      add(l, r, a, (c, x, y) => {
        c.font = font;
        c.fillStyle = color;
        c.fillText(s, x, y + base, w);
      }, cut);
    }
  };

  const walk = (el: Element, l: Layer, a: number, cut?: Clip) => {
    if (el.hasAttribute("data-skip")) return;
    const st = getComputedStyle(el);
    if (st.display === "none" || st.visibility === "hidden") return;
    const fade = el.hasAttribute("data-fade");
    if (fade || el.hasAttribute("data-move")) l = mk(el, fade);
    if (!fade) a *= +st.opacity;
    if (a < 0.02) return;
    const r = el.getBoundingClientRect();
    if (r.width < 0.5 && r.height < 0.5 && st.overflow !== "visible") return;
    const own = l.el === el ? { own: true } : undefined;
    const radius = parseFloat(st.borderTopLeftRadius) || 0;

    const fill = st.backgroundColor, edge = st.borderTopColor, bw = parseFloat(st.borderTopWidth) || 0;
    const full = bw > 0 && !clear(edge) && parseFloat(st.borderLeftWidth) > 0;
    const line = bw > 0 && !clear(edge) && !full;
    if (!clear(fill) || full || line)
      add(l, r, a, (c, x, y, w, h) => {
        if (!clear(fill) || full) round(c, x, y, w, h, radius);
        if (!clear(fill)) {
          c.fillStyle = fill;
          c.fill();
        }
        if (full) {
          c.strokeStyle = edge;
          c.lineWidth = bw;
          c.stroke();
        }
        if (line) {
          c.fillStyle = edge;
          c.fillRect(x, y, w, bw);
        }
      }, cut, own);

    const hook = (el as Paintable).paint;
    if (hook) return add(l, r, a, hook, cut, { ...own, live: el.hasAttribute("data-live") });
    if (el instanceof HTMLImageElement) {
      if (!el.complete) return el.addEventListener("load", stale, { once: true });
      if (el.naturalWidth)
        add(l, r, a, (c, x, y, w, h) => {
          c.save();
          round(c, x, y, w, h, radius);
          c.clip();
          c.drawImage(el, x, y, w, h);
          c.restore();
        }, cut);
      return;
    }
    if (el instanceof SVGSVGElement) {
      const img = icon(el, st.color);
      add(l, r, a, (c, x, y, w, h) => { if (img.complete && img.naturalWidth) c.drawImage(img, x, y, w, h); }, cut);
      return;
    }
    if (el instanceof HTMLCanvasElement || el instanceof HTMLVideoElement || el instanceof HTMLInputElement) return;

    if (st.overflowX !== "visible" || st.overflowY !== "visible") cut = { l, x: r.left - l.x, y: r.top - l.y, w: r.width, h: r.height };
    for (const n of el.childNodes) {
      if (n.nodeType === 3) words(n as Text, st, l, a, cut);
      else if (n.nodeType === 1) walk(n as Element, l, a, cut);
    }
  };

  const build = () => {
    built = performance.now();
    bg = `rgb(${getComputedStyle(document.documentElement).getPropertyValue("--bg").trim().split(/\s+/).join(",")})`;
    for (const top of dirty) {
      items = [];
      walk(top, mk(top, false), 1);
      drawn.set(top, items);
    }
    dirty.clear();
  };

  const sync = (l: Layer) => {
    if (l.at === frame) return;
    l.at = frame;
    const r = l.el.getBoundingClientRect();
    l.x = r.left;
    l.y = r.top;
    l.w = r.width;
    l.h = r.height;
    l.a = l.fade ? +((l.el as HTMLElement).style.opacity || getComputedStyle(l.el).opacity) : 1;
  };

  function step(now: number) {
    id = 0;
    if (dirty.size && now - built > 140) build();
    const at = bar.getBoundingClientRect();
    if (!at.width) return;
    const soft = Math.max(1, k / 2);
    const w = Math.round(at.width * soft), h = Math.round(at.height * soft);
    if (ink.width !== w || ink.height !== h) {
      ink.width = w;
      ink.height = h;
      out.width = Math.round(at.width * k);
      out.height = Math.round(at.height * k);
    }
    frame++;
    let live = false;
    g!.setTransform(soft, 0, 0, soft, 0, 0);
    g!.globalAlpha = 1;
    g!.fillStyle = bg;
    g!.fillRect(0, 0, at.width, at.height);
    g!.textBaseline = "alphabetic";
    for (const top of parts) for (const it of drawn.get(top) ?? []) {
      const l = it.l;
      sync(l);
      const x = l.x + it.x - at.left, y = l.y + it.y - at.top;
      const iw = it.own ? l.w : it.w, ih = it.own ? l.h : it.h;
      if (y > at.height + 8 || y + ih < -8 || x > at.width + 8 || x + iw < -8) continue;
      const a = it.a * l.a;
      if (a < 0.02) continue;
      const c = it.clip;
      if (c) {
        sync(c.l);
        const cx = c.l.x + c.x - at.left, cy = c.l.y + c.y - at.top, mx = x + Math.min(iw, c.w) / 2, my = y + ih / 2;
        if (mx < cx || mx > cx + c.w || my < cy || my > cy + c.h) continue;
      }
      g!.globalAlpha = a;
      it.draw(g!, x, y, iw, ih);
      if (it.live) live = true;
    }
    bent!.draw(ink, k);
    if (live || dirty.size || now < until) id = requestAnimationFrame(step);
  }

  const tune = () => {
    k = Math.min(devicePixelRatio, env.tier === "high" ? 2 : 1.5);
    stale();
  };
  const own = (node: Node, top: Element) => {
    for (let n: Node | null = node; n && n !== top; n = n.parentNode)
      if ((n as Paintable).paint || (n as Element).hasAttribute?.("data-skip")) return true;
    return false;
  };
  const redo = new Set<Element>();
  const watch = new MutationObserver((all) => {
    let hit = false;
    for (const m of all) {
      if (m.type === "attributes" && m.attributeName === "style") continue;
      if (m.type === "childList" && [...m.addedNodes, ...m.removedNodes].every((n) => (n as Element).hasAttribute?.("data-skip"))) continue;
      const top = parts.find((p) => p.contains(m.target));
      if (!top || own(m.target, top)) continue;
      redo.add(top);
      dirty.add(top);
      hit = true;
    }
    kick();
    if (!hit) return;
    clearTimeout(later);
    later = window.setTimeout(() => {
      redo.forEach((p) => dirty.add(p));
      redo.clear();
      kick();
    }, 700);
  });
  for (const top of parts)
    watch.observe(top, { subtree: true, childList: true, characterData: true, attributes: true, attributeFilter: ["style", "class", "src", "open", "aria-selected", "data-live"] });
  const size = new ResizeObserver(stale);
  size.observe(bar);
  size.observe(document.body);
  const dark = matchMedia("(prefers-color-scheme: dark)");
  dark.addEventListener("change", stale);
  const moved = () => kick();
  addEventListener("scroll", moved, { passive: true });
  const lost = (e: Event) => {
    e.preventDefault();
    out.style.visibility = "hidden";
  };
  const back = () => {
    if (!bent.make()) return;
    out.style.visibility = "";
    stale();
  };
  out.addEventListener("webglcontextlost", lost);
  out.addEventListener("webglcontextrestored", back);
  const off = onTier(tune);
  document.fonts.ready.then(stale);
  tune();

  return () => {
    cancelAnimationFrame(id);
    id = 0;
    clearTimeout(later);
    watch.disconnect();
    size.disconnect();
    dark.removeEventListener("change", stale);
    removeEventListener("scroll", moved);
    off();
    clip.remove();
  };
}
