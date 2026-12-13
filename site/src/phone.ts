import * as T from "three";
import { RoomEnvironment } from "three/examples/jsm/environments/RoomEnvironment.js";
import { calm } from "./motion";
import { tap } from "./lens";

const W = 645, H = 1398;

function round(w: number, h: number, r: number) {
  const s = new T.Shape(), x = -w / 2, y = -h / 2;
  s.moveTo(x + r, y);
  s.lineTo(x + w - r, y);
  s.absarc(x + w - r, y + r, r, -Math.PI / 2, 0, false);
  s.lineTo(x + w, y + h - r);
  s.absarc(x + w - r, y + h - r, r, 0, Math.PI / 2, false);
  s.lineTo(x + r, y + h);
  s.absarc(x + r, y + h - r, r, Math.PI / 2, Math.PI, false);
  s.lineTo(x, y + r);
  s.absarc(x + r, y + r, r, Math.PI, Math.PI * 1.5, false);
  return s;
}

function flat(w: number, h: number, r: number) {
  const g = new T.ShapeGeometry(round(w, h, r), 24), p = g.attributes.position, uv = g.attributes.uv;
  for (let i = 0; i < p.count; i++) uv.setXY(i, p.getX(i) / w + 0.5, p.getY(i) / h + 0.5);
  return g;
}

const img = (src: string, done: () => void) => {
  const i = new Image();
  i.onload = done;
  i.src = src;
  return i;
};

export function phone(cv: HTMLCanvasElement) {
  const gl = new T.WebGLRenderer({ canvas: cv, antialias: true, alpha: true, powerPreference: "low-power" });
  gl.setPixelRatio(Math.min(devicePixelRatio, 2));
  gl.toneMapping = T.NeutralToneMapping;
  const world = new T.Scene(), cam = new T.PerspectiveCamera(24, 1, 0.1, 60);
  const pm = new T.PMREMGenerator(gl);
  world.environment = pm.fromScene(new RoomEnvironment(), 0.04).texture;
  const sun = new T.DirectionalLight(0xffffff, 1.6);
  sun.position.set(-4, 5, 6);
  world.add(sun);

  const body = new T.Group();
  world.add(body);
  const shell = new T.ExtrudeGeometry(round(2.02, 4.24, 0.34), { depth: 0.14, bevelEnabled: true, bevelThickness: 0.05, bevelSize: 0.05, bevelSegments: 5, curveSegments: 24 });
  shell.translate(0, 0, -0.07);
  body.add(new T.Mesh(shell, new T.MeshPhysicalMaterial({ color: 0xc9ccd1, metalness: 0.92, roughness: 0.26 })));
  const bezel = new T.Mesh(flat(2.03, 4.25, 0.345), new T.MeshBasicMaterial({ color: 0x050506, toneMapped: false }));
  bezel.position.z = 0.122;
  body.add(bezel);

  const sc = document.createElement("canvas");
  sc.width = W;
  sc.height = H;
  const c = sc.getContext("2d")!;
  const tex = new T.CanvasTexture(sc);
  tex.colorSpace = T.SRGBColorSpace;
  tex.anisotropy = 8;
  const face = new T.Mesh(flat(1.92, 4.14, 0.29), new T.MeshBasicMaterial({ map: tex, toneMapped: false }));
  face.position.z = 0.124;
  body.add(face);
  const isle = new T.Mesh(flat(0.56, 0.16, 0.08), new T.MeshBasicMaterial({ color: 0x000000 }));
  isle.position.set(0, 1.92, 0.127);
  body.add(isle);

  const back = new T.Mesh(flat(2.02, 4.24, 0.34), new T.MeshPhysicalMaterial({ color: 0xf1f1ee, metalness: 0, roughness: 0.34, clearcoat: 1 }));
  back.position.z = -0.122;
  back.rotation.y = Math.PI;
  body.add(back);
  const dark = new T.MeshPhysicalMaterial({ color: 0x1b1c1f, metalness: 0.4, roughness: 0.3 });
  [[-0.24, 1.14], [0.02, 1.14], [-0.24, 0.9], [0.02, 0.9]].forEach(([mx, my], i) => {
    const s = new T.Shape(), up = i < 2, sl = 0.05;
    s.moveTo(-0.1 + sl, -0.09);
    s.lineTo(0.12 + (up ? 0 : sl), -0.09);
    s.lineTo(0.12, 0.09);
    s.lineTo(-0.1 + sl * 2, 0.09);
    const m = new T.Mesh(new T.ExtrudeGeometry(s, { depth: 0.02, bevelEnabled: false }), dark);
    m.position.set(mx + 0.1, my - 1, -0.15);
    body.add(m);
  });
  for (const [x, y] of [[0.6, 1.72], [0.6, 1.3]]) {
    const lens = new T.Mesh(new T.CylinderGeometry(0.18, 0.18, 0.08, 40), dark);
    lens.rotation.x = Math.PI / 2;
    lens.position.set(x, y, -0.16);
    body.add(lens);
  }

  const from = document.createElement("canvas"), fc = from.getContext("2d")!;
  from.width = W;
  from.height = H;
  let at = 0, was = 0, when = 0, pr = 0, mx = 0, my = 0, seen = false, id = 0, dirty = true;
  const redraw = () => {
    dirty = true;
    frame(performance.now());
  };
  const shots = [img("./shots/ready.jpg", redraw), img("./shots/components.jpg", redraw), img("./shots/done.jpg", redraw)];
  const mark = img("./pkg/zircon.png", redraw);
  const vid = document.createElement("video");
  vid.src = "./shots/patch.mp4";
  vid.muted = true;
  vid.playsInline = true;
  vid.preload = "auto";
  vid.setAttribute("playsinline", "");
  vid.setAttribute("aria-hidden", "true");
  vid.style.cssText = "position:fixed;left:0;bottom:0;width:2px;height:2px;opacity:0.01;pointer-events:none;z-index:-1";
  cv.parentElement!.appendChild(vid);

  const text = (s: string, x: number, y: number, size: number, color = "#f4f3ef", weight = 500, align: CanvasTextAlign = "left") => {
    c.font = `${weight} ${size}px "Geist Variable", system-ui`;
    c.fillStyle = color;
    c.textAlign = align;
    c.fillText(s, x, y);
  };
  const pill = (x: number, y: number, w: number, h: number, r: number, color: string) => {
    c.beginPath();
    c.moveTo(x + r, y);
    c.arcTo(x + w, y, x + w, y + h, r);
    c.arcTo(x + w, y + h, x, y + h, r);
    c.arcTo(x, y + h, x, y, r);
    c.arcTo(x, y, x + w, y, r);
    c.fillStyle = color;
    c.fill();
  };

  const screen = (i: number, t: number) => {
    c.fillStyle = "#0d0e0f";
    c.fillRect(0, 0, W, H);
    if (i === 0) {
      text("Sources", 40, 210, 64, "#f4f3ef", 600);
      pill(36, 270, W - 72, 150, 34, "#1c1d20");
      text("Add source", 72, 325, 28, "#929499");
      const url = "ra5i.github.io/Zircon";
      const n = calm ? url.length : Math.min(url.length, Math.floor(t * 16));
      text(url.slice(0, n) + (n < url.length ? "|" : ""), 72, 382, 36);
      pill(36, 456, W - 72, 100, 30, n === url.length ? "#f4f3ef" : "#2a2b2f");
      text("Add", W / 2, 519, 34, n === url.length ? "#111214" : "#929499", 600, "center");
    } else if (i === 1) {
      if (mark.complete) c.drawImage(mark, W / 2 - 110, 200, 220, 220);
      text("Zircon", W / 2, 520, 64, "#f4f3ef", 600, "center");
      text("Run newer apps on older iOS", W / 2, 578, 30, "#929499", 500, "center");
      const k = calm ? 1 : Math.min(1, Math.max(0, (t - 0.6) / 1.6));
      pill(W / 2 - 160, 640, 320, 96, 48, "#26272b");
      if (k > 0) pill(W / 2 - 160, 640, Math.max(96, 320 * k), 96, 48, "#f4f3ef");
      text(k === 1 ? "Open" : "Get", W / 2, 701, 34, k > 0.5 ? "#111214" : "#f4f3ef", 600, "center");
      ["zircon", "Zircon Libraries 0.0.5", "Version 0.0.2"].slice(1).forEach((s, j) => text(s, 48, 850 + j * 76, 30, "#929499"));
    } else {
      const s = i === 4 && vid.readyState > 1 ? vid : shots[i === 4 ? 0 : i - 2];
      if (s instanceof HTMLVideoElement || (s.complete && s.naturalWidth)) c.drawImage(s, 0, 0, W, H);
    }
  };

  const frame = (ms: number) => {
    const age = (ms - when) / 1000;
    const k = calm ? 1 : Math.min(1, age / 0.55), e = 1 - Math.pow(1 - k, 4);
    const busy = k < 1 || (at < 2 && !calm && age < 2.6) || (at === 4 && !vid.paused);
    if (dirty || busy) {
      if (k < 1 && was !== at) {
        screen(at, age);
        const x = (at > was ? 1 : -1) * (1 - e) * W;
        c.save();
        c.beginPath();
        c.rect(x, 0, W, H);
        c.clip();
        c.translate(x, 0);
        screen(at, age);
        c.restore();
        c.save();
        c.beginPath();
        if (x > 0) c.rect(0, 0, x, H);
        else c.rect(x + W, 0, -x, H);
        c.clip();
        c.drawImage(from, 0, 0);
        c.restore();
      } else screen(at, age);
      tex.needsUpdate = true;
      dirty = busy;
    }
    const intro = calm ? 1 : Math.min(1, 0.55 + pr / 0.1);
    const sway = calm ? 0 : Math.sin(pr * Math.PI * 5) * 0.34;
    body.rotation.y += ((1 - intro) * Math.PI + sway * intro - 0.12 + mx * 0.25 - body.rotation.y) * (calm ? 1 : 0.12);
    body.rotation.x = 0.05 + my * 0.12 + (calm ? 0 : Math.sin(ms / 1400) * 0.025);
    body.rotation.z = calm ? 0 : Math.sin(pr * Math.PI * 2) * 0.05;
    body.position.y = calm ? 0 : Math.sin(ms / 1100) * 0.04;
    gl.render(world, cam);
    tap(gl.domElement);
    cancelAnimationFrame(id);
    if (seen) id = requestAnimationFrame(frame);
  };

  const size = () => {
    const w = cv.clientWidth, h = cv.clientHeight;
    gl.setSize(w, h, false);
    cam.aspect = w / h;
    const fit = Math.max(4.6, 2.7 / cam.aspect);
    cam.position.set(0, 0, fit / 2 / Math.tan((cam.fov * Math.PI) / 360));
    cam.updateProjectionMatrix();
    frame(performance.now());
  };
  const ro = new ResizeObserver(size);
  ro.observe(cv);
  const io = new IntersectionObserver(([e]) => {
    seen = e.isIntersecting;
    if (seen) frame(performance.now());
    else vid.pause();
  });
  io.observe(cv);
  const move = (e: PointerEvent) => {
    if (e.pointerType !== "mouse" || calm) return;
    mx = e.clientX / innerWidth - 0.5;
    my = e.clientY / innerHeight - 0.5;
  };
  addEventListener("pointermove", move);

  return {
    go(p: number, step: number) {
      pr = p;
      if (step !== at) {
        fc.drawImage(sc, 0, 0);
        dirty = true;
        was = at;
        at = step;
        when = performance.now();
        if (step === 4 && !calm) {
          vid.currentTime = 0;
          vid.play().catch(() => {});
        } else vid.pause();
      }
      if (!seen) frame(performance.now());
    },
    end() {
      cancelAnimationFrame(id);
      ro.disconnect();
      io.disconnect();
      removeEventListener("pointermove", move);
      vid.pause();
      vid.remove();
      tex.dispose();
      pm.dispose();
      gl.dispose();
    },
  };
}
