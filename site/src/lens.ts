const NS = "http://www.w3.org/2000/svg";

function map(w: number, h: number) {
  const cv = document.createElement("canvas");
  cv.width = w;
  cv.height = h;
  const c = cv.getContext("2d")!, d = c.createImageData(w, h), r = h / 2, B = 20;
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++) {
      const dx = x - Math.max(r, Math.min(w - r, x)), dy = y - r, len = Math.hypot(dx, dy) || 1;
      const t = Math.max(0, 1 - (r - len) / B), k = 1 - Math.sqrt(Math.max(0, 1 - Math.min(1, t) ** 2));
      d.data.set([128 - (dx / len) * k * 127, 128 - (dy / len) * k * 127, 128, 255], (y * w + x) * 4);
    }
  c.putImageData(d, 0, 0);
  return cv.toDataURL();
}

const FS = `precision mediump float;
uniform sampler2D tex;
uniform vec2 res;
uniform float px;
void main(){
  vec2 p=vec2(gl_FragCoord.x,res.y-gl_FragCoord.y);
  float r=res.y*.5;
  vec2 d=p-vec2(clamp(p.x,r,res.x-r),r);
  float len=max(length(d),1.),t=clamp(1.-(r-len)/(20.*px),0.,1.);
  vec2 q=p-d/len*(1.-sqrt(1.-t*t))*22.*px;
  gl_FragColor=texture2D(tex,q/res);
}`;

function bender(cv: HTMLCanvasElement) {
  const gl = cv.getContext("webgl", { antialias: false, premultipliedAlpha: true, powerPreference: "low-power" });
  if (!gl) return null;
  const pg = gl.createProgram()!;
  for (const [type, src] of [[gl.VERTEX_SHADER, "attribute vec2 p;void main(){gl_Position=vec4(p,0.,1.);}"], [gl.FRAGMENT_SHADER, FS]] as const) {
    const s = gl.createShader(type)!;
    gl.shaderSource(s, src);
    gl.compileShader(s);
    gl.attachShader(pg, s);
  }
  gl.linkProgram(pg);
  if (!gl.getProgramParameter(pg, gl.LINK_STATUS)) return null;
  gl.useProgram(pg);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  const loc = gl.getAttribLocation(pg, "p");
  gl.enableVertexAttribArray(loc);
  gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
  gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
  gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true);
  for (const [n, v] of [[gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE], [gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR]])
    gl.texParameteri(gl.TEXTURE_2D, n, v);
  const res = gl.getUniformLocation(pg, "res"), px = gl.getUniformLocation(pg, "px");
  return (scene: HTMLCanvasElement, k: number) => {
    gl.viewport(0, 0, cv.width, cv.height);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, scene);
    gl.uniform2f(res, cv.width, cv.height);
    gl.uniform1f(px, k);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  };
}

const snaps = new Map<HTMLCanvasElement, HTMLCanvasElement>();
let reach = 0;

export function tap(v: HTMLCanvasElement, rare = false) {
  if (!reach || !v.isConnected) return;
  const r = v.getBoundingClientRect();
  if (!rare && (r.bottom < 0 || r.top > reach)) return;
  let s = snaps.get(v);
  if (!s) snaps.set(v, (s = document.createElement("canvas")));
  const w = Math.round(r.width), h = Math.round(r.height);
  if (!w || !h) return;
  if (s.width !== w || s.height !== h) {
    s.width = w;
    s.height = h;
  }
  const g = s.getContext("2d")!;
  g.clearRect(0, 0, w, h);
  g.drawImage(v, 0, 0, w, h);
}

const flat = (v: string) => {
  if (!v || v === "none") return "none";
  const m = new DOMMatrix(v);
  return `matrix(${m.a},${m.b},${m.c},${m.d},${m.e},${m.f})`;
};

export function lens(bar: HTMLElement) {
  const clip = document.createElement("div"), host = document.createElement("div"), pane = document.createElement("div"), body = document.createElement("div"), ink = document.createElement("canvas"), out = document.createElement("canvas");
  clip.className = "lens";
  clip.setAttribute("aria-hidden", "true");
  body.style.position = "static";
  out.style.cssText = "position:absolute;left:0;top:0;width:100%;height:100%";
  pane.append(body);
  host.appendChild(pane);
  clip.append(host, out);
  const bent = bender(out);
  bar.prepend(clip);

  const svg = document.createElementNS(NS, "svg");
  svg.setAttribute("width", "0");
  svg.setAttribute("height", "0");
  svg.setAttribute("aria-hidden", "true");
  svg.style.position = "absolute";
  document.body.appendChild(svg);
  const name = "bend";
  let n = 0;
  const shape = () => {
    const w = bar.offsetWidth, h = bar.offsetHeight, id = name + ++n;
    svg.innerHTML = `<filter id="${id}" x="0" y="0" width="100%" height="100%" color-interpolation-filters="sRGB"><feImage href="${map(w, h)}" result="m" preserveAspectRatio="none"/><feGaussianBlur in="SourceGraphic" stdDeviation="1.4" result="s"/><feDisplacementMap in="s" in2="m" scale="44" xChannelSelector="R" yChannelSelector="G"/></filter>`;
    host.style.filter = `url(#${id})`;
    const k = Math.min(1.5, Math.sqrt(60000 / (w * h)));
    ink.width = out.width = Math.round(w * k);
    ink.height = out.height = Math.round(h * k);
  };

  const src = () => [...document.querySelectorAll<HTMLElement>("body > #root > main, body > #root > footer")];
  let twin = new Map<Node, HTMLElement>();
  let tops: [HTMLElement, HTMLElement][] = [], live: HTMLElement[] = [], stuck: HTMLElement[] = [], scrolls: HTMLElement[] = [], paint: HTMLCanvasElement[] = [];
  let dirty = true, last = 0, id = 0, was = NaN, hold = 0, off = false;

  const build = () => {
    twin = new Map();
    live = [];
    stuck = [];
    scrolls = [];
    paint = [];
    tops = src().map((s) => {
      const c = s.cloneNode(true) as HTMLElement;
      const a = [s, ...s.querySelectorAll<HTMLElement>("*")], b = [c, ...c.querySelectorAll<HTMLElement>("*")];
      a.forEach((o, i) => {
        const t = b[i], st = getComputedStyle(o);
        twin.set(o, t);
        t.removeAttribute("id");
        if (o.style?.transform) t.style.transform = flat(o.style.transform === "none" ? "none" : st.transform);
        if (st.animationName !== "none") live.push(o);
        if (st.position === "sticky") {
          stuck.push(o);
          t.style.position = "relative";
        }
        if (/auto|scroll/.test(st.overflowX + st.overflowY)) {
          scrolls.push(o);
          t.style.overflow = "hidden";
        }
      });
      c.querySelectorAll("video, iframe").forEach((v) => v.remove());
      for (const v of s.querySelectorAll("canvas")) {
        const t = twin.get(v)!, d = document.createElement("div");
        if (!t) continue;
        d.className = t.className;
        d.setAttribute("style", t.getAttribute("style") ?? "");
        t.replaceWith(d);
        twin.set(v, d);
        paint.push(v);
      }
      c.inert = true;
      c.style.position = "absolute";
      c.style.left = "0";
      c.style.top = "0";
      c.style.margin = "0";
      return [s, c];
    });
    body.replaceChildren(...tops.map((x) => x[1]));
    dirty = false;
    last = performance.now();
  };

  const show = (away: boolean) => {
    if (off === away) return;
    off = away;
    clip.classList.toggle("away", away);
    bar.toggleAttribute("data-away", away);
  };
  const rush = () => {
    hold = performance.now() + 200;
    show(true);
  };
  let py = 0, pt = 0;
  const touch = (e: TouchEvent) => {
    const y = e.touches[0].clientY;
    if (e.type === "touchmove" && Math.abs(y - py) > 0.6 * (e.timeStamp - pt)) rush();
    py = y;
    pt = e.timeStamp;
  };
  const wheel = (e: WheelEvent) => {
    if (Math.abs(e.deltaY) > 10) rush();
  };
  addEventListener("touchstart", touch, { passive: true });
  addEventListener("touchmove", touch, { passive: true });
  addEventListener("wheel", wheel, { passive: true });

  const step = () => {
    id = requestAnimationFrame(step);
    if (dirty && performance.now() - last > 300) build();
    const at = bar.getBoundingClientRect();
    if (!at.width) return;
    reach = at.bottom + 120;
    const y = tops[0]?.[0].getBoundingClientRect().top ?? 0, now = performance.now();
    if (Math.abs(y - was) > 10) hold = now + 140;
    was = y;
    show(now < hold);
    if (off) return;
    for (const [s, c] of tops) {
      const r = s.getBoundingClientRect();
      c.style.width = `${s.offsetWidth}px`;
      c.style.transform = `translate(${r.left - at.left}px,${r.top - at.top}px)`;
    }
    for (const o of stuck) {
      const d = o.getBoundingClientRect().top - o.parentElement!.getBoundingClientRect().top;
      twin.get(o)!.style.top = `${d}px`;
    }
    for (const o of live) {
      const r = o.getBoundingClientRect();
      if (r.bottom < at.top - 40 || r.top > at.bottom + 40) continue;
      const st = getComputedStyle(o), t = twin.get(o)!;
      t.style.transform = flat(st.transform);
      t.style.opacity = st.opacity;
    }
    for (const o of scrolls) twin.get(o)!.scrollLeft = o.scrollLeft;
    const g = ink.getContext("2d")!, k = ink.width / at.width;
    let any = false;
    g.clearRect(0, 0, ink.width, ink.height);
    for (const v of paint) {
      const r = v.getBoundingClientRect();
      if (!v.width || r.bottom <= at.top || r.top >= at.bottom || r.right <= at.left || r.left >= at.right) continue;
      g.drawImage(snaps.get(v) ?? v, (r.left - at.left) * k, (r.top - at.top) * k, r.width * k, r.height * k);
      any = true;
    }
    out.style.visibility = any && bent ? "visible" : "hidden";
    if (any) bent?.(ink, k);
  };

  const seen = new MutationObserver((all) => {
    for (const m of all) {
      const t = twin.get(m.target);
      if (m.type !== "attributes") {
        dirty = true;
        continue;
      }
      if (!t || (m.target as Element).tagName === "CANVAS") continue;
      const key = m.attributeName!, el = m.target as HTMLElement, v = el.getAttribute(key);
      if (key === "id") continue;
      if (v === null) t.removeAttribute(key);
      else t.setAttribute(key, v);
      if (key === "style" && el.style?.transform) t.style.transform = flat(getComputedStyle(el).transform);
      if (key === "style" && stuck.includes(el)) t.style.position = "relative";
    }
  });
  src().forEach((s) => seen.observe(s, { subtree: true, childList: true, characterData: true, attributes: true, attributeFilter: ["style", "class", "src", "d", "transform", "aria-selected"] }));
  const ro = new ResizeObserver(() => {
    shape();
    dirty = true;
  });
  ro.observe(bar);
  shape();
  id = requestAnimationFrame(step);

  return () => {
    cancelAnimationFrame(id);
    removeEventListener("touchstart", touch);
    removeEventListener("touchmove", touch);
    removeEventListener("wheel", wheel);
    seen.disconnect();
    ro.disconnect();
    clip.remove();
    svg.remove();
    reach = 0;
    snaps.clear();
  };
}
