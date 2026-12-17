import { useEffect, useState } from "react";

export type Info = { v: string; deb: string; untested: string };

const at = (id: string, v: string, untested = ""): Info => ({ v, deb: `debs/${id}_${v}_iphoneos-arm64.deb`, untested });
const BASE: Record<string, Info> = {
  "com.ra5i.zircon": at("com.ra5i.zircon", "0.0.2"),
  "com.ra5i.zircon-libraries": at("com.ra5i.zircon-libraries", "0.0.5"),
  "com.ra5i.zircon-rc": at("com.ra5i.zircon-rc", "0.1.1", "rootless and rootful"),
  "com.ra5i.zircon-ai": at("com.ra5i.zircon-ai", "0.0.4", "rootless and rootful"),
  "com.ra5i.rapidshots": at("com.ra5i.rapidshots", "1.0.1", "rootless and rootful"),
};

const newer = (a: string, b: string) => {
  const x = a.split(/[.-]/).map(Number), y = b.split(/[.-]/).map(Number);
  for (let i = 0; i < Math.max(x.length, y.length); i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) > (y[i] || 0);
  return false;
};

export function parse(text: string) {
  const all = text.split(/\n\s*\n/).map((s) => Object.fromEntries(s.split("\n").flatMap((l) => {
    const i = l.indexOf(": ");
    return i > 0 && l[0] !== " " ? [[l.slice(0, i), l.slice(i + 2).trim()]] : [];
  }))).filter((s) => s.Package && s.Version);
  const out: Record<string, Info> = {};
  for (const id of new Set(all.map((s) => s.Package))) {
    const mine = all.filter((s) => s.Package === id);
    const v = mine.reduce((top, s) => (newer(s.Version, top) ? s.Version : top), "0");
    const last = mine.filter((s) => s.Version === v);
    const deb = (last.find((s) => s.Architecture === "iphoneos-arm64") ?? last[0]).Filename;
    const gaps = ["rootless", "rootful"].filter((k) => last.some((s) => s.Description?.includes(`Not yet tested on ${k}`)));
    out[id] = { v, deb, untested: gaps.join(" and ") };
  }
  return out;
}

let got: Promise<Record<string, Info>> | undefined;
const load = () => (got ??= fetch("./Packages")
  .then((r) => (r.ok ? r.text() : ""))
  .then((t) => ({ ...BASE, ...parse(t) }))
  .catch(() => BASE));

export function usePkgs() {
  const [all, set] = useState(BASE);
  useEffect(() => {
    let off = false;
    load().then((x) => { if (!off) set(x); });
    return () => { off = true; };
  }, []);
  return all;
}
