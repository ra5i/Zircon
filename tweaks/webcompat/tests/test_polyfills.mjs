// Differential test: every case runs against the engine's native built-in and
// against the ZIRCON polyfill (natives deleted first); outputs must be identical.
// A third run checks that the polyfill never replaces an existing native.
// Usage: node tweaks/webcompat/tests/test_polyfills.mjs
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { fileURLToPath } from "node:url";

const SRC = readFileSync(fileURLToPath(new URL("../polyfills/es2024.js", import.meta.url)), "utf8");

const TARGETS = [
  ["Object", "groupBy"], ["Map", "groupBy"], ["Promise", "withResolvers"],
  ["String.prototype", "isWellFormed"], ["String.prototype", "toWellFormed"], ["Array", "fromAsync"],
  ...["union", "intersection", "difference", "symmetricDifference", "isSubsetOf", "isSupersetOf", "isDisjointFrom"].map((m) => ["Set.prototype", m]),
];

const CASES = readFileSync(fileURLToPath(new URL("./cases.js", import.meta.url)), "utf8");

function lookup(ctx, path) { return vm.runInContext(path, ctx); }   // built-ins live inside the context

async function run(mode) {
  const ctx = vm.createContext({});
  const natives = TARGETS.map(([o, n]) => lookup(ctx, o)[n]);
  if (natives.some((f) => typeof f !== "function")) throw new Error("this engine lacks a native built-in; cannot compare");
  if (mode === "polyfill") for (const [o, n] of TARGETS) delete lookup(ctx, o)[n];
  if (mode !== "native") vm.runInContext(SRC, ctx);
  if (mode === "polyfill") {
    const missing = TARGETS.filter(([o, n]) => typeof lookup(ctx, o)[n] !== "function");
    if (missing.length) throw new Error("polyfill did not install: " + missing.join(" "));
  }
  if (mode === "unchanged") {
    const replaced = TARGETS.filter(([o, n], i) => lookup(ctx, o)[n] !== natives[i]);
    if (replaced.length) throw new Error("polyfill replaced a native: " + replaced.join(" "));
  }
  vm.runInContext(CASES, ctx);
  return JSON.parse(await vm.runInContext("zirconCases()", ctx));
}

const native = await run("native");
const poly = await run("polyfill");
await run("unchanged");
let fail = 0;
for (let i = 0; i < native.length; i++) {
  if (JSON.stringify(native[i]) !== JSON.stringify(poly[i])) {
    fail++;
    console.log("MISMATCH", JSON.stringify(native[i]), "vs", JSON.stringify(poly[i]));
  }
}
console.log(`${native.length} cases; ${native.length - fail} identical to native; ${fail} mismatches; natives untouched when present: yes`);
process.exit(fail ? 1 : 0);
