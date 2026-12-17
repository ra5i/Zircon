import { useEffect, useRef, useState } from "react";
import { calm, gsap } from "../motion";
import { env } from "../env";
import type { Paintable } from "../glassbar";

type P = [number, number];
const QUADS: P[][] = [
  [[2.5, 5.5], [13.4, 5.5], [11.65, 12.4], [2.5, 12.4]],
  [[2.5, 14.4], [11.15, 14.4], [9.6, 20.5], [2.5, 20.5]],
  [[15.4, 3.5], [21.5, 3.5], [21.5, 9.4], [13.9, 9.4]],
  [[13.4, 11.4], [21.5, 11.4], [21.5, 18.5], [11.6, 18.5]],
];
const GLASS = [0, 3], NOISE = 1;

const VS = "attribute vec2 p;varying vec2 v;void main(){v=p*.5+.5;gl_Position=vec4(p,0.,1.);}";
const FS = `precision highp float;
varying vec2 v;
uniform sampler2D tex;
uniform vec2 res,a[4],b[4];
uniform float px,dark;
float poly(vec2 p, vec2 q[4]){
  float d=dot(p-q[0],p-q[0]),s=1.;
  for(int i=0;i<4;i++){
    vec2 u=i==0?q[0]:i==1?q[1]:i==2?q[2]:q[3];
    vec2 w=i==0?q[3]:i==1?q[0]:i==2?q[1]:q[2];
    vec2 e=w-u,f=p-u,g=f-e*clamp(dot(f,e)/dot(e,e),0.,1.);
    d=min(d,dot(g,g));
    bvec3 c=bvec3(p.y>=u.y,p.y<w.y,e.x*f.y>e.y*f.x);
    if(all(c)||all(not(c)))s=-s;
  }
  return s*sqrt(d)-5.*px;
}
float map(vec2 p){return min(poly(p,a),poly(p,b));}
vec4 at(vec2 p){return texture2D(tex,p/res);}
void main(){
  vec2 p=vec2(v.x,1.-v.y)*res;
  float d=map(p);
  vec4 col=at(p);
  float sh=exp(-max(map(p-vec2(0.,14.*px)),0.)/(16.*px))*mix(.2,.4,dark)*step(0.,d);
  col+=vec4(0.,0.,0.,sh)*(1.-col.a);
  if(d<1.){
    vec2 e=vec2(2.*px,0.);
    vec2 n=normalize(vec2(map(p+e.xy)-map(p-e.xy),map(p+e.yx)-map(p-e.yx))+1e-5);
    float B=30.*px;
    float t=clamp(1.+d/B,0.,1.);
    float bend=(1.-sqrt(max(1.-t*t,0.)))*B*1.1;
    vec2 q=p-n*bend,ab=n*bend*.07;
    vec4 m=at(q);
    vec4 g=vec4(at(q-ab).r,m.g,at(q+ab).b,m.a);
    float light=dot(n,normalize(vec2(-.5,-.86)));
    float soft=smoothstep(-14.*px,0.,d);
    float shine=soft*soft*(pow(max(light,0.),2.)*mix(.95,.85,dark)+pow(max(-light,0.),2.)*mix(.6,.5,dark));
    float body=mix(.2,.12,dark);
    vec3 white=vec3(1.),shade=vec3(.45,.46,.5);
    g+=vec4(mix(vec3(.62,.63,.68),white,dark)*body,body)*(1.-g.a);
    float edge=pow(t,3.)*mix(.8,.1,dark)*(1.-.6*max(light,0.));
    g=vec4(shade*edge,edge)+g*(1.-edge);
    g=vec4(white*shine,shine)+g*(1.-shine);
    col=mix(g,col,smoothstep(-px,px,d));
  }
  gl_FragColor=col;
}`;

const hex = (n: number) => Array.from({ length: n }, () => "0123456789abcdef"[(Math.random() * 16) | 0]).join("");
const addr = () => `0x0000000${Math.random() < 0.5 ? "1" : "2"}${hex(8)}`;

export function Mark() {
  const host = useRef<HTMLDivElement>(null);
  const cv = useRef<HTMLCanvasElement>(null);
  const [flat, setFlat] = useState(false);

  useEffect(() => {
    const c3 = cv.current!, gl = c3.getContext("webgl", { premultipliedAlpha: true, antialias: false, powerPreference: "low-power" });
    if (!gl) return setFlat(true);
    const mk = (type: number, src: string) => {
      const s = gl.createShader(type)!;
      gl.shaderSource(s, src);
      gl.compileShader(s);
      return s;
    };
    const pg = gl.createProgram()!;
    gl.attachShader(pg, mk(gl.VERTEX_SHADER, VS));
    gl.attachShader(pg, mk(gl.FRAGMENT_SHADER, FS));
    gl.linkProgram(pg);
    if (!gl.getProgramParameter(pg, gl.LINK_STATUS)) return setFlat(true);
    gl.useProgram(pg);
    gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    const loc = gl.getAttribLocation(pg, "p");
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
    gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true);
    for (const [n, val] of [[gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE], [gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR]])
      gl.texParameteri(gl.TEXTURE_2D, n, val);
    const u = (n: string) => gl.getUniformLocation(pg, n);
    const uRes = u("res"), uPx = u("px"), uDark = u("dark"), uA = u("a"), uB = u("b");

    const scene = document.createElement("canvas"), c = scene.getContext("2d")!;
    const dark = matchMedia("(prefers-color-scheme: dark)");
    const el = host.current!;
    let W = 0, H = 0, dpr = 1, id = 0, seen = true, fg = "236 236 232";
    const ptr = { x: 0, y: 0, on: 0, tx: 0, ty: 0, ton: 0 };
    const intro = { t: calm ? 1 : 0 }, burst = { v: 0 };
    const rows = Array.from({ length: 14 }, () => ({ text: addr(), want: "", next: 0 }));
    const back = Array.from({ length: 30 }, () => Array.from({ length: 5 }, addr).join("  "));
    const verts = [new Float32Array(8), new Float32Array(8)];
    const ink = (a: number) => `rgba(${fg.split(" ").join(",")},${a})`;

    const size = () => {
      dpr = Math.min(devicePixelRatio, { high: 1.75, mid: 1.4, low: 1.1 }[env.tier]);
      stale = true;
      mask = null;
      W = c3.width = scene.width = Math.round(el.clientWidth * dpr);
      H = c3.height = scene.height = Math.round(el.clientHeight * dpr);
    };
    const layers = [document.createElement("canvas"), document.createElement("canvas")];
    let stale = true, mask: CanvasGradient | null = null, last = 0;
    const theme = () => { fg = getComputedStyle(document.documentElement).getPropertyValue("--fg").trim(); stale = true; };
    const bake = (fs: number) => {
      stale = false;
      layers.forEach((l, k) => {
        l.width = Math.ceil(W + fs * 28);
        l.height = H;
        const g = l.getContext("2d")!;
        g.font = `500 ${fs}px ui-monospace, Menlo, monospace`;
        g.textBaseline = "middle";
        back.forEach((line, i) => {
          const y = (i + 0.5) * fs * 1.7;
          if (i % 2 !== k || y > H) return;
          g.fillStyle = ink(0.19 * (1 - Math.min(1, Math.abs(y - H / 2) / (H * 0.46))));
          g.fillText(line, 0, y);
        });
      });
    };

    const frame = (ms: number) => {
      id = 0;
      const busy = ptr.ton > 0 || ptr.on > 0.02 || burst.v > 0.02 || intro.t < 1;
      if (!busy && ms - last < (env.tier === "low" ? 48 : 31)) {
        if (seen && !calm) id = requestAnimationFrame(frame);
        return;
      }
      last = ms;
      const t = ms / 1000;
      ptr.x += (ptr.tx - ptr.x) * 0.1;
      ptr.y += (ptr.ty - ptr.y) * 0.1;
      ptr.on += (ptr.ton - ptr.on) * 0.08;
      const away = Math.min(1, Math.max(0, scrollY / (innerHeight * 0.8)));
      const unit = Math.min(W / 21.5, H / 20);
      const cx = W / 2, cy = H / 2;
      const shapes = QUADS.map((q, i) => {
        const mx = q.reduce((n, p) => n + p[0], 0) / 4 - 12, my = q.reduce((n, p) => n + p[1], 0) / 4 - 12;
        const k = Math.min(1, Math.max(0, intro.t * 1.5 - i * 0.16)), e = 1 - Math.pow(1 - k, 4);
        const far = (1 - e) * 1.4 + away * 0.55;
        const depth = [0.55, 0.25, 0.4, 0.75][i];
        let dx = mx * far + (calm ? 0 : Math.sin(t * 0.7 + i * 1.9) * 0.14) + ((ptr.x - cx) / W) * depth * 1.6 * ptr.on;
        let dy = my * far + (calm ? 0 : Math.cos(t * 0.6 + i * 2.3) * 0.16) + ((ptr.y - cy) / H) * depth * 1.6 * ptr.on;
        const ox = cx + mx * unit - ptr.x, oy = cy + my * unit - ptr.y;
        const push = Math.exp(-(ox * ox + oy * oy) / (unit * unit * 30)) * 0.55 * ptr.on;
        const len = Math.hypot(ox, oy) || 1;
        dx += (ox / len) * push;
        dy += (oy / len) * push;
        return { a: e, pts: q.map(([x, y]): P => [cx + (x - 12 + dx) * unit, cy + (y - 12 + dy) * unit]) };
      });

      c.clearRect(0, 0, W, H);
      const fs = Math.max(9 * dpr, unit * 0.5);
      if (stale) bake(fs);
      c.globalAlpha = intro.t;
      layers.forEach((l, k) => c.drawImage(l, ((t * (k ? 9 : -7) * dpr) % (fs * 12)) - fs * 14, 0));
      c.textBaseline = "middle";
      c.globalAlpha = 1;
      if (!mask) {
        mask = c.createRadialGradient(cx, cy, unit * 5, cx, cy, unit * 11.5);
        mask.addColorStop(0, "#000");
        mask.addColorStop(1, "rgba(0,0,0,0)");
      }
      c.globalCompositeOperation = "destination-in";
      c.fillStyle = mask;
      c.fillRect(0, 0, W, H);
      c.globalCompositeOperation = "source-over";

      const path = (pts: P[]) => {
        const r = 6 * dpr;
        c.beginPath();
        c.moveTo((pts[3][0] + pts[0][0]) / 2, (pts[3][1] + pts[0][1]) / 2);
        pts.forEach((p, i) => { const n = pts[(i + 1) % 4]; c.arcTo(p[0], p[1], n[0], n[1], r); });
        c.closePath();
      };
      shapes.forEach((s, i) => {
        if (GLASS.includes(i)) return;
        c.globalAlpha = s.a;
        path(s.pts);
        if (i !== NOISE) {
          c.fillStyle = ink(1);
          c.fill();
          return;
        }
        c.fillStyle = ink(0.07);
        c.fill();
        c.save();
        c.clip();
        const x0 = s.pts[0][0], y0 = s.pts[0][1], w = s.pts[1][0] - x0, h = s.pts[3][1] - y0;
        const af = Math.max(8 * dpr, w / 14.6);
        c.font = `600 ${af}px ui-monospace, Menlo, monospace`;
        const near = ptr.on * Math.exp(-((ptr.x - x0 - w / 2) ** 2 + (ptr.y - y0 - h / 2) ** 2) / (w * w));
        const n = Math.ceil(h / (af * 1.3)) + 1;
        const roll = calm ? 0 : t * (0.7 + near * 2);
        for (let k = 0; k < n; k++) {
          const at = (Math.floor(roll) + k) % rows.length, row = rows[at];
          if (!calm && ms > row.next) {
            row.want = addr();
            row.next = ms + 600 + Math.random() * (near > 0.3 || burst.v > 0.1 ? 300 : 3600);
          }
          if (row.want && row.text !== row.want) {
            let j = 0;
            while (row.text[j] === row.want[j]) j++;
            row.text = row.want.slice(0, j + 1) + hex(row.want.length - j - 1);
          }
          const jolt = !calm && (burst.v > 0.05 || near > 0.4) && Math.random() < 0.18 ? (Math.random() - 0.5) * w * 0.25 : 0;
          const y = y0 + (k - (roll % 1)) * af * 1.3 + af * 0.6;
          if (jolt) {
            c.fillStyle = ink(0.3);
            c.fillText(row.text, x0 + af * 0.45 - jolt * 0.6, y);
          }
          c.fillStyle = ink(0.45 + 0.5 * Math.abs(Math.sin(at * 2.4 + t)));
          c.fillText(row.text, x0 + af * 0.45 + jolt, y);
        }
        const bar = y0 + ((t * 0.23) % 1) * h;
        c.fillStyle = ink(0.12);
        if (!calm) c.fillRect(x0, bar, w * 1.2, af * 0.5);
        c.restore();
      });
      c.globalAlpha = 1;

      if (burst.v > 0.02)
        for (let k = 0; k < 7; k++) {
          const y = Math.random() * H, h = (4 + Math.random() * 18) * dpr;
          c.drawImage(scene, 0, y, W, h, (Math.random() - 0.5) * unit * 2.4 * burst.v, y, W, h);
        }

      GLASS.forEach((g, k) => shapes[g].pts.forEach(([x, y], i) => {
        const jx = burst.v > 0.02 ? (Math.random() - 0.5) * unit * 0.25 * burst.v : 0;
        const off = (1 - shapes[g].a) * W * 2;
        verts[k][i * 2] = x + jx + off;
        verts[k][i * 2 + 1] = y;
      }));
      gl.viewport(0, 0, W, H);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, scene);
      gl.uniform2f(uRes, W, H);
      gl.uniform1f(uPx, dpr);
      gl.uniform1f(uDark, dark.matches ? 1 : 0);
      gl.uniform2fv(uA, verts[0]);
      gl.uniform2fv(uB, verts[1]);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      if (seen && !calm) id = requestAnimationFrame(frame);
    };
    const run = () => { id ||= requestAnimationFrame(frame); };
    (c3 as Paintable).paint = (g, x, y, w, h) => {
      if (!W || !H) return;
      g.drawImage(scene, x, y, w, h);
      for (const q of verts) {
        g.beginPath();
        for (let i = 0; i < 4; i++) g[i ? "lineTo" : "moveTo"](x + (q[i * 2] / W) * w, y + (q[i * 2 + 1] / H) * h);
        g.closePath();
        g.fillStyle = ink(0.16);
        g.strokeStyle = ink(0.4);
        g.lineWidth = 1.5;
        g.fill();
        g.stroke();
      }
    };
    const lost = () => setFlat(true);
    c3.addEventListener("webglcontextlost", lost);

    const move = (e: PointerEvent) => {
      const r = c3.getBoundingClientRect();
      ptr.tx = (e.clientX - r.left) * dpr;
      ptr.ty = (e.clientY - r.top) * dpr;
      if (ptr.on < 0.02) { ptr.x = ptr.tx; ptr.y = ptr.ty; }
      ptr.ton = calm ? 0 : 1;
    };
    const leave = () => { ptr.ton = 0; };
    const tap = () => !calm && gsap.fromTo(burst, { v: 1 }, { v: 0, duration: 0.7, ease: "power3.out", overwrite: true });
    const down = (e: PointerEvent) => { move(e); tap(); };

    const ro = new ResizeObserver(() => { size(); cancelAnimationFrame(id); last = 0; frame(performance.now()); });
    ro.observe(el);
    const io = new IntersectionObserver(([x]) => { seen = x.isIntersecting; if (seen) run(); });
    io.observe(el);
    size();
    theme();
    const flip = () => { theme(); last = 0; run(); };
    dark.addEventListener("change", flip);
    el.addEventListener("pointermove", move);
    el.addEventListener("pointerdown", down);
    el.addEventListener("pointerleave", leave);
    el.addEventListener("pointercancel", leave);
    el.addEventListener("pointerup", leave);
    const first = calm ? undefined : gsap.to(intro, { t: 1, duration: 1.8, delay: 0.15, ease: "none" });
    const hello = calm ? undefined : gsap.delayedCall(1.7, tap);

    return () => {
      cancelAnimationFrame(id);
      id = 0;
      first?.kill();
      c3.removeEventListener("webglcontextlost", lost);
      hello?.kill();
      ro.disconnect();
      io.disconnect();
      dark.removeEventListener("change", flip);
      el.removeEventListener("pointermove", move);
      el.removeEventListener("pointerdown", down);
      el.removeEventListener("pointerleave", leave);
      el.removeEventListener("pointercancel", leave);
      el.removeEventListener("pointerup", leave);
    };
  }, []);

  return (
    <div ref={host} aria-hidden className="h-full w-full cursor-pointer select-none" style={{ WebkitTouchCallout: "none" }}>
      {flat ? <img src="./favicon.svg" alt="" className="mx-auto h-full w-3/4" /> : <canvas ref={cv} data-live className="block h-full w-full" />}
    </div>
  );
}
