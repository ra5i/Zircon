export type P = [number, number];

export const QUADS: P[][] = [
  [[2.5, 5.5], [13.4, 5.5], [11.65, 12.4], [2.5, 12.4]],
  [[2.5, 14.4], [11.15, 14.4], [9.6, 20.5], [2.5, 20.5]],
  [[15.4, 3.5], [21.5, 3.5], [21.5, 9.4], [13.9, 9.4]],
  [[13.4, 11.4], [21.5, 11.4], [21.5, 18.5], [11.6, 18.5]],
].map((q) => q.map(([x, y]): P => [x - 12, 12 - y]));

export const HIT: P = [0.6, 0.8];
export const N = 180;
const DT = 1 / 60;
const FLOOR = -13;
const BACK = -0.35;

let seed = 11;
const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;

function cut(poly: P[], a: P, b: P): P[] {
  const nx = b[0] - a[0], ny = b[1] - a[1], c = (nx * (a[0] + b[0]) + ny * (a[1] + b[1])) / 2;
  const out: P[] = [];
  poly.forEach((p, i) => {
    const q = poly[(i + 1) % poly.length];
    const dp = p[0] * nx + p[1] * ny - c, dq = q[0] * nx + q[1] * ny - c;
    if (dp <= 0) out.push(p);
    if (dp * dq < 0) {
      const t = dp / (dp - dq);
      out.push([p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t]);
    }
  });
  return out;
}

const inside = (q: P[], p: P) => {
  let s = 0;
  return q.every((a, i) => {
    const b = q[(i + 1) % q.length];
    const c = Math.sign((b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0]));
    if (!s) s = c;
    return !c || c === s;
  });
};

const edge = (q: P[], p: P) =>
  Math.min(...q.map((a, i) => {
    const b = q[(i + 1) % q.length];
    return Math.abs((b[0] - a[0]) * (a[1] - p[1]) - (a[0] - p[0]) * (b[1] - a[1])) / Math.hypot(b[0] - a[0], b[1] - a[1]);
  }));

const crown = (d: number) => 0.1 + Math.min(d, 0.55) * 0.9 + Math.max(0, Math.min(d, 1.8) - 0.55) * 0.28;

const grain = (p: P) => {
  const s = Math.sin(Math.round(p[0] * 50) * 12.9898 + Math.round(p[1] * 50) * 78.233) * 43758.5453;
  return s - Math.floor(s) - 0.5;
};

export type Shard = { c: [number, number, number]; pos: number[]; side: number[] };

export function shards(): Shard[] {
  seed = 11;
  return QUADS.flatMap((q) => {
    const xs = q.map((p) => p[0]), ys = q.map((p) => p[1]);
    const x0 = Math.min(...xs), w = Math.max(...xs) - x0, y0 = Math.min(...ys), h = Math.max(...ys) - y0;
    const sites: P[] = [];
    const want = Math.round(w * h * 1.5);
    for (let n = 0; sites.length < want && n < 9000; n++) {
      const p: P = [x0 + rnd() * w, y0 + rnd() * h];
      const d = Math.hypot(p[0] - HIT[0], p[1] - HIT[1]);
      const gap = 0.45 + d * 0.045;
      if (inside(q, p) && sites.every((s) => Math.hypot(s[0] - p[0], s[1] - p[1]) > gap)) sites.push(p);
    }
    return sites.flatMap((a) => {
      const poly = sites.reduce((pl, b) => (a === b || !pl.length ? pl : cut(pl, a, b)), q);
      if (poly.length < 3) return [];
      const cx = poly.reduce((n, p) => n + p[0], 0) / poly.length;
      const cy = poly.reduce((n, p) => n + p[1], 0) / poly.length;
      const z = (p: P) => crown(edge(q, p)) + grain(p) * 0.07;
      const pos: number[] = [], side: number[] = [];
      const tri = (s: number, ...v: number[][]) => v.forEach((p) => { pos.push(...p); side.push(s); });
      const mid = [cx, cy, z([cx, cy])];
      const ccw = poly.reduce((n, p, i) => n + p[0] * poly[(i + 1) % poly.length][1] - poly[(i + 1) % poly.length][0] * p[1], 0) > 0;
      const ring = ccw ? poly : [...poly].reverse();
      ring.forEach((p, i) => {
        const r = ring[(i + 1) % ring.length];
        const f = [p[0], p[1], z(p)], g = [r[0], r[1], z(r)], bf = [p[0], p[1], BACK], bg = [r[0], r[1], BACK];
        tri(0, mid, f, g);
        tri(1, f, bf, bg);
        tri(1, f, bg, g);
        tri(1, [cx, cy, BACK], bg, bf);
      });
      return [{ c: [cx, cy, (mid[2] + BACK) / 2], pos, side } as Shard];
    });
  });
}

export function sim(list: Shard[], hit: P, pos: Float32Array, rot: Float32Array, wait: Float32Array) {
  seed = 5;
  list.forEach(({ c }, id) => {
    const dx = c[0] - hit[0], dy = c[1] - hit[1], d = Math.hypot(dx, dy) || 1;
    const push = 24 / (d + 2.5);
    const p = [c[0], c[1], c[2]], a = [0, 0, 0];
    const v = [(dx / d) * push * rnd() + (rnd() - 0.5) * 2, (dy / d) * push * 0.5 + rnd() * 2, push * 0.35 + (rnd() - 0.3) * 4];
    const s = [(rnd() - 0.5) * 11, (rnd() - 0.5) * 11, (rnd() - 0.5) * 8];
    const floor = FLOOR + rnd() * rnd() * Math.max(0.6, 6.5 - Math.abs(c[0]) * 0.6);
    const w = d * 2.2 + rnd() * 7;
    wait[id] = w;
    const lie = Math.PI * (rnd() < 0.5 ? 0.5 : -0.5);
    for (let f = 0; f < N; f++) {
      const o = (id * N + f) * 4;
      pos.set([p[0] - c[0], p[1] - c[1], p[2] - c[2]], o);
      rot.set(a, o);
      if (f < w) continue;
      v[1] -= 34 * DT;
      for (let k = 0; k < 3; k++) { p[k] += v[k] * DT; a[k] += s[k] * DT; }
      if (p[1] < floor) {
        p[1] = floor;
        v[1] = Math.abs(v[1]) > 3 ? -v[1] * 0.28 : 0;
        v[0] *= 0.8; v[2] *= 0.8;
        for (let k = 0; k < 3; k++) s[k] *= 0.6;
        a[0] += (Math.PI * Math.round(a[0] / Math.PI) - a[0]) * 0.14;
        a[1] += (lie + 2 * Math.PI * Math.round((a[1] - lie) / (2 * Math.PI)) - a[1]) * 0.14;
      }
    }
  });
}
