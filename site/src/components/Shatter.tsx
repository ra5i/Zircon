import { useEffect, useRef } from "react";
import {
  ACESFilmicToneMapping, BoxGeometry, BufferAttribute, BufferGeometry, Color, DataTexture, FloatType, Mesh, MeshBasicMaterial,
  MeshPhysicalMaterial, PerspectiveCamera, Plane, PMREMGenerator, Raycaster, RGBAFormat, Scene, Vector2, Vector3, WebGLRenderer,
} from "three";
import { calm, gsap, ScrollTrigger } from "../motion";
import { HIT, N, P, shards, sim } from "./gem";

function studio(gl: WebGLRenderer) {
  const room = new Scene();
  room.background = new Color("#424957");
  const lamp = (color: string, power: number, w: number, h: number, x: number, y: number, z: number) => {
    const m = new Mesh(new BoxGeometry(w, h, 0.1), new MeshBasicMaterial({ color: new Color(color).multiplyScalar(power) }));
    m.position.set(x, y, z);
    m.lookAt(0, 0, 0);
    room.add(m);
  };
  lamp("#ffffff", 5, 9, 1.4, -2, 7, 6);
  lamp("#ffffff", 3, 1, 9, -8, 0, 3);
  lamp("#7fb2ff", 4, 2.5, 7, 8, 1, 2);
  lamp("#ffc59a", 2.5, 7, 1.2, 3, -7, 4);
  lamp("#ffffff", 2, 1.5, 4, 5, 5, 8);
  lamp("#ffffff", 2.2, 6, 6, -4, -2, 10);
  lamp("#dfe9ff", 1.6, 4, 8, 6, -1, 10);
  lamp("#ffffff", 2.5, 12, 3, 0, 2, -9);
  const pm = new PMREMGenerator(gl);
  const map = pm.fromScene(room, 0.02).texture;
  pm.dispose();
  return map;
}

const VERT = `
attribute vec3 aC;
attribute float aId;
attribute float aSide;
attribute float aWait;
uniform highp sampler2D uPos;
uniform highp sampler2D uRot;
uniform float uT;
uniform float uHover;
uniform vec2 uPtr;
varying float vSide;
mat3 spin(vec3 a) {
  vec3 s = sin(a), c = cos(a);
  return mat3(1., 0., 0., 0., c.x, s.x, 0., -s.x, c.x) * mat3(c.y, 0., -s.y, 0., 1., 0., s.y, 0., c.y) * mat3(c.z, s.z, 0., -s.z, c.z, 0., 0., 0., 1.);
}
`;

export default function Shatter() {
  const host = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const el = host.current!;
    let gl: WebGLRenderer;
    try {
      gl = new WebGLRenderer({ antialias: true, alpha: true });
    } catch {
      el.innerHTML = '<img src="./favicon.svg" alt="" style="width:60%;margin:auto;height:100%">';
      return;
    }
    gl.setPixelRatio(Math.min(devicePixelRatio, 2));
    gl.toneMapping = ACESFilmicToneMapping;
    el.appendChild(gl.domElement);
    const scene = new Scene();
    scene.environment = studio(gl);
    const cam = new PerspectiveCamera(28, 1, 1, 300);

    const list = shards();
    const count = list.reduce((n, s) => n + s.side.length, 0);
    const position = new Float32Array(count * 3), centre = new Float32Array(count * 3);
    const id = new Float32Array(count), side = new Float32Array(count), wait = new Float32Array(count);
    let o = 0;
    list.forEach((s, i) => {
      position.set(s.pos, o * 3);
      s.side.forEach((v, k) => { centre.set(s.c, (o + k) * 3); id[o + k] = i; side[o + k] = v; });
      o += s.side.length;
    });
    const geo = new BufferGeometry();
    geo.setAttribute("position", new BufferAttribute(position, 3));
    geo.setAttribute("aC", new BufferAttribute(centre, 3));
    geo.setAttribute("aId", new BufferAttribute(id, 1));
    geo.setAttribute("aSide", new BufferAttribute(side, 1));
    geo.setAttribute("aWait", new BufferAttribute(wait, 1));
    geo.computeVertexNormals();

    const pos = new Float32Array(N * list.length * 4), rot = new Float32Array(N * list.length * 4);
    const uPos = new DataTexture(pos, N, list.length, RGBAFormat, FloatType);
    const uRot = new DataTexture(rot, N, list.length, RGBAFormat, FloatType);
    const waits = new Float32Array(list.length);
    const strike = (hit: P) => {
      sim(list, hit, pos, rot, waits);
      for (let i = 0; i < count; i++) wait[i] = waits[id[i]];
      geo.attributes.aWait.needsUpdate = uPos.needsUpdate = uRot.needsUpdate = true;
    };
    strike(HIT);

    const u = { uPos: { value: uPos }, uRot: { value: uRot }, uT: { value: 0 }, uHover: { value: 0 }, uPtr: { value: new Vector2() } };
    const mat = new MeshPhysicalMaterial({ metalness: 0.92, roughness: 0.14, iridescence: 0.22, iridescenceIOR: 1.7, iridescenceThicknessRange: [180, 620], clearcoat: 1, clearcoatRoughness: 0.06, flatShading: true });
    mat.onBeforeCompile = (sh) => {
      Object.assign(sh.uniforms, u);
      sh.vertexShader = VERT + sh.vertexShader.replace("#include <begin_vertex>", `
        float f = uT * ${N - 1}.0;
        int i = int(floor(f)), j = min(i + 1, ${N - 1}), row = int(aId + 0.5);
        float k = fract(f);
        vec3 off = mix(texelFetch(uPos, ivec2(i, row), 0).xyz, texelFetch(uPos, ivec2(j, row), 0).xyz, k);
        vec3 ang = mix(texelFetch(uRot, ivec2(i, row), 0).xyz, texelFetch(uRot, ivec2(j, row), 0).xyz, k);
        float crack = smoothstep(aWait - 9.0, aWait, f) * step(0.5, f);
        float near = uHover * exp(-dot(aC.xy - uPtr, aC.xy - uPtr) / 5.0) * (1.0 - smoothstep(0.0, 4.0, f));
        vec3 transformed = spin(ang) * ((position - aC) * (1.0 - 0.09 * crack - 0.1 * near)) + aC + off + vec3(0.0, 0.0, near * 1.3);
        vSide = aSide;
      `);
      sh.fragmentShader = "varying float vSide;\n" + sh.fragmentShader
        .replace("#include <color_fragment>", "#include <color_fragment>\n diffuseColor.rgb *= mix(1.0, 0.78, vSide);")
        .replace("#include <roughnessmap_fragment>", "#include <roughnessmap_fragment>\n roughnessFactor = mix(roughnessFactor, 0.38, vSide);");
    };
    const dark = matchMedia("(prefers-color-scheme: dark)");
    const paint = () => { mat.color.set(dark.matches ? "#dfe6f2" : "#aab6d0"); mat.envMapIntensity = dark.matches ? 1 : 1.5; gl.toneMappingExposure = dark.matches ? 1.15 : 1.1; };
    paint();
    const mesh = new Mesh(geo, mat);
    mesh.frustumCulled = false;
    scene.add(mesh);

    const size = () => {
      const { width: w, height: h } = el.getBoundingClientRect();
      if (!w || !h) return;
      gl.setSize(w, h, false);
      gl.domElement.style.cssText = "width:100%;height:100%;display:block";
      cam.aspect = w / h;
      const tall = Math.max(32, 31 / cam.aspect);
      cam.position.set(0, -3, tall / (2 * Math.tan((14 * Math.PI) / 180)));
      cam.updateProjectionMatrix();
    };
    const ro = new ResizeObserver(size);
    ro.observe(el);
    size();

    const auto = { t: 0 }, scroll = { t: 0 }, hover = { v: 0 }, look = { x: 0, y: 0 };
    const draw = (time: number) => {
      u.uT.value = Math.min(1, Math.max(auto.t, scroll.t));
      u.uHover.value = hover.v;
      const sway = calm ? 0 : Math.sin(time * 0.45) * 0.09;
      mesh.rotation.y += (-0.3 + sway + look.x - mesh.rotation.y) * 0.06;
      mesh.rotation.x += (0.12 + look.y - mesh.rotation.x) * 0.06;
      gl.render(scene, cam);
    };

    let tl: gsap.core.Timeline | undefined;
    const smash = () => {
      tl?.kill();
      tl = gsap.timeline()
        .to(auto, { t: 0.04, duration: 0.45, ease: "power3.in" })
        .to(mesh.position, { x: 0.22, duration: 0.035, repeat: 7, yoyo: true }, "<0.15")
        .to(auto, { t: 1, duration: (N / 60) * 0.95, ease: "none" })
        .to(auto, { t: 0, duration: 1.7, ease: "expo.inOut" }, "+=1.1");
    };

    const ray = new Raycaster(), ndc = new Vector2(), at = new Vector3(), face = new Plane(new Vector3(0, 0, 1), -1);
    const point = (e: { clientX: number; clientY: number }): P | null => {
      const r = gl.domElement.getBoundingClientRect();
      ndc.set(((e.clientX - r.left) / r.width) * 2 - 1, 1 - ((e.clientY - r.top) / r.height) * 2);
      ray.setFromCamera(ndc, cam);
      return ray.ray.intersectPlane(face, at) ? [at.x, at.y] : null;
    };
    const move = (e: PointerEvent) => {
      if (calm) return;
      if (e.pointerType === "mouse") {
        look.x = (e.clientX / innerWidth - 0.5) * 0.45;
        look.y = (e.clientY / innerHeight - 0.5) * 0.28;
      }
      const p = point(e);
      if (!p) return;
      const on = Math.abs(p[0]) < 11 && Math.abs(p[1]) < 10;
      u.uPtr.value.set(p[0], p[1]);
      gsap.to(hover, { v: on ? 1 : 0, duration: 0.3, overwrite: true });
    };
    const leave = () => gsap.to(hover, { v: 0, duration: 0.4, overwrite: true });
    const tap = (e: MouseEvent) => {
      if (calm || auto.t > 0.02 || scroll.t > 0.02) return;
      const p = point(e);
      strike(p ? [Math.max(-9, Math.min(9, p[0])), Math.max(-8, Math.min(8, p[1]))] : HIT);
      smash();
    };
    addEventListener("pointermove", move, { passive: true });
    el.addEventListener("pointerleave", leave);
    el.addEventListener("click", tap);
    dark.addEventListener("change", paint);

    let st: ScrollTrigger | undefined;
    let first: gsap.core.Tween | undefined;
    if (!calm) {
      first = gsap.delayedCall(1.6, smash);
      st = ScrollTrigger.create({
        trigger: el.closest("section")!,
        start: "top top",
        end: "bottom 20%",
        onUpdate: (s) => gsap.to(scroll, { t: s.progress, duration: 0.6, ease: "power2.out", overwrite: true }),
      });
    }

    let seen = true;
    const io = new IntersectionObserver(([x]) => { seen = x.isIntersecting; });
    io.observe(el);
    const tick = (time: number) => { if (seen) draw(time); };
    gsap.ticker.add(tick);

    return () => {
      gsap.ticker.remove(tick);
      tl?.kill(); first?.kill(); st?.kill(); ro.disconnect(); io.disconnect();
      removeEventListener("pointermove", move);
      el.removeEventListener("pointerleave", leave);
      el.removeEventListener("click", tap);
      dark.removeEventListener("change", paint);
      geo.dispose(); mat.dispose(); uPos.dispose(); uRot.dispose(); scene.environment?.dispose();
      gl.dispose();
      gl.domElement.remove();
    };
  }, []);

  return <div ref={host} aria-hidden className="h-full w-full cursor-pointer" />;
}
