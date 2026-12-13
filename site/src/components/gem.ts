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

const STEP = [[0, 0.05], [0.42, 0.8], [0.78, 0.8], [1.22, 1.45]];

const area = (q: P[]) => q.reduce((n, p, i) => n + p[0] * q[(i + 1) % q.length][1] - q[(i + 1) % q.length][0] * p[1], 0);
const turn = (q: P[]) => (area(q) > 0 ? q : [...q].reverse());

function inset(q: P[], d: number): P[] {
  const ln = q.map((a, i) => {
    const b = q[(i + 1) % q.length], l = Math.hypot(b[0] - a[0], b[1] - a[1]);
    const x = -(b[1] - a[1]) / l, y = (b[0] - a[0]) / l;
    return [x, y, x * a[0] + y * a[1] + d];
  });
  return q.map((_, i) => {
    const [a, b, c] = ln[(i + q.length - 1) % q.length], [e, f, g] = ln[i];
    const det = a * f - b * e;
    return [(c * f - b * g) / det, (a * g - c * e) / det] as P;
  });
}

function clip(poly: P[], reg: P[]): P[] {
  return reg.reduce((out, a, i) => {
    const b = reg[(i + 1) % reg.length];
    const side = (p: P) => (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0]);
    const nxt: P[] = [];
    out.forEach((p, k) => {
      const q = out[(k + 1) % out.length], dp = side(p), dq = side(q);
      if (dp >= 0) nxt.push(p);
      if (dp * dq < 0) {
        const t = dp / (dp - dq);
        nxt.push([p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t]);
      }
    });
    return nxt;
  }, poly);
}

type Face = { reg: P[]; z: (p: P) => number };

function faces(q: P[]): Face[] {
  const rings = STEP.map(([d]) => (d ? inset(q, d) : q));
  const out: Face[] = [{ reg: rings[rings.length - 1], z: () => STEP[STEP.length - 1][1] }];
  for (let s = 0; s + 1 < STEP.length; s++) {
    q.forEach((_, i) => {
      const j = (i + 1) % q.length, a = q[i], b = q[j], l = Math.hypot(b[0] - a[0], b[1] - a[1]);
      const [d0, z0] = STEP[s], [d1, z1] = STEP[s + 1];
      const dist = (p: P) => ((b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0])) / l;
      out.push({ reg: [rings[s][i], rings[s][j], rings[s + 1][j], rings[s + 1][i]], z: (p) => z0 + ((dist(p) - d0) / (d1 - d0)) * (z1 - z0) });
    });
  }
  return out;
}

export type Shard = { c: [number, number, number]; pos: number[]; side: number[] };

export function shards(): Shard[] {
  seed = 11;
  return QUADS.map(turn).flatMap((q) => {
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
    const cuts = faces(q);
    return sites.flatMap((a) => {
      const poly = turn(sites.reduce((pl, b) => (a === b || !pl.length ? pl : cut(pl, a, b)), q));
      if (poly.length < 3) return [];
      const cx = poly.reduce((n, p) => n + p[0], 0) / poly.length;
      const cy = poly.reduce((n, p) => n + p[1], 0) / poly.length;
      const pos: number[] = [], side: number[] = [];
      const tri = (s: number, ...v: number[][]) => v.forEach((p) => { pos.push(...p); side.push(s); });
      const rim: number[][] = [];
      cuts.forEach((f) => {
        const part = clip(poly, f.reg).map((p) => [p[0], p[1], f.z(p)]);
        for (let i = 1; i + 1 < part.length; i++) tri(0, part[0], part[i], part[i + 1]);
        rim.push(...part);
      });
      poly.forEach((p, i) => {
        const r = poly[(i + 1) % poly.length], ex = r[0] - p[0], ey = r[1] - p[1], len = ex * ex + ey * ey || 1;
        const along = (v: number[]) => ((v[0] - p[0]) * ex + (v[1] - p[1]) * ey) / len;
        const line = rim
          .filter((v) => Math.abs((v[0] - p[0]) * ey - (v[1] - p[1]) * ex) / Math.sqrt(len) < 1e-5)
          .sort((m, n) => along(m) - along(n))
          .filter((v, k, all) => !k || along(v) - along(all[k - 1]) > 1e-5);
        for (let k = 0; k + 1 < line.length; k++) {
          const f = line[k], g = line[k + 1], bf = [f[0], f[1], BACK], bg = [g[0], g[1], BACK];
          tri(1, f, bf, bg);
          tri(1, f, bg, g);
          tri(1, [cx, cy, BACK], bg, bf);
        }
      });
      return [{ c: [cx, cy, 0.3], pos, side } as Shard];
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
