// Shared test cases (run by test_polyfills.mjs in Node and by the WebKit test app).
// Defines async function zirconCases() returning a JSON string of [name, kind, value] rows.
async function zirconCases() {

const out = [];
const rec = (name, f) => { try { const v = f(); out.push([name, "ok", show(v)]); } catch (e) { out.push([name, "throw", e.constructor.name]); } };
const recAsync = async (name, f) => { try { const v = await f(); out.push([name, "ok", show(v)]); } catch (e) { out.push([name, "throw", e.constructor.name]); } };
function show(v) {
  if (v instanceof Map) return "Map" + JSON.stringify([...v].map(([k, x]) => [Object.is(k, -0) ? "-0" : k, x]));
  if (v instanceof Set) return "Set" + JSON.stringify([...v].map((x) => (Object.is(x, -0) ? "-0" : x)));
  if (v && typeof v === "object" && Object.getPrototypeOf(v) === null) return "null-proto" + JSON.stringify(Object.entries(v));
  if (typeof v === "string") return JSON.stringify(v);
  return JSON.stringify(v);
}
rec("Object.groupBy basic", () => Object.groupBy([1, 2, 3, 4, 5], (x) => (x % 2 ? "odd" : "even")));
rec("Object.groupBy index", () => Object.groupBy("abc", (c, i) => i));
rec("Object.groupBy proto key", () => Object.keys(Object.groupBy([1], () => "__proto__")));
rec("Object.groupBy bad cb", () => Object.groupBy([1], 5));
rec("Object.groupBy null", () => Object.groupBy(null, (x) => x));
rec("Object.groupBy length", () => [Object.groupBy.length, Object.groupBy.name]);
rec("Map.groupBy -0", () => Map.groupBy([1, 2, 3], (x) => (x === 2 ? -0 : 0)));
rec("Map.groupBy objects", () => { const k = {}; return [...Map.groupBy([1, 2], () => k).values()]; });
rec("Map.groupBy length", () => [Map.groupBy.length, Map.groupBy.name]);
rec("withResolvers shape", () => { const r = Promise.withResolvers(); return [Object.keys(r), r.promise instanceof Promise]; });
rec("withResolvers subclass", () => { class P extends Promise {} return Promise.withResolvers.call(P).promise instanceof P; });
rec("withResolvers length", () => [Promise.withResolvers.length, Promise.withResolvers.name]);
for (const s of ["abc", "a\uD800b", "\uDC00x", "😀", "x\uD83D", "\uDE00\uD83D", ""]) {
  rec("isWellFormed " + JSON.stringify(s), () => s.isWellFormed());
  rec("toWellFormed " + JSON.stringify(s), () => s.toWellFormed());
}
rec("isWellFormed null this", () => String.prototype.isWellFormed.call(null));
rec("toWellFormed number this", () => String.prototype.toWellFormed.call(12));
const S = (a) => new Set(a);
const like = (a) => ({ size: a.length, has: (v) => a.includes(v), keys: () => a[Symbol.iterator]() });
for (const [n, a, b] of [["disjoint", [1, 2], [3, 4]], ["overlap", [1, 2, 3], [2, 3, 4]], ["sub", [1], [1, 2, 3]], ["super", [1, 2, 3], [2]], ["empty", [], [1]], ["zero", [0], [-0]]]) {
  for (const m of ["union", "intersection", "difference", "symmetricDifference", "isSubsetOf", "isSupersetOf", "isDisjointFrom"]) {
    rec("Set." + m + " " + n, () => S(a)[m](S(b)));
    rec("Set." + m + " setlike " + n, () => S(a)[m](like(b)));
  }
}
rec("Set.union bad size", () => S([1]).union({ size: "x", has() {}, keys() {} }));
rec("Set.union negative size", () => S([1]).union({ size: -1, has() {}, keys() {} }));
rec("Set.union missing has", () => S([1]).union({ size: 1, keys() {} }));
rec("Set.union non-object", () => S([1]).union(5));
rec("Set.union bad receiver", () => Set.prototype.union.call({}, S([1])));
rec("Set lengths", () => ["union", "isSubsetOf"].map((m) => [Set.prototype[m].length, Set.prototype[m].name]));
await recAsync("fromAsync array", () => Array.fromAsync([1, Promise.resolve(2), 3]));
await recAsync("fromAsync map", () => Array.fromAsync([1, 2], async (x, i) => x * 10 + i));
await recAsync("fromAsync async gen", () => Array.fromAsync((async function* () { yield 1; yield 2; })()));
await recAsync("fromAsync arraylike", () => Array.fromAsync({ length: 2, 0: "a", 1: Promise.resolve("b") }));
await recAsync("fromAsync bad mapfn", () => Array.fromAsync([1], 5));
await recAsync("fromAsync this ctor", () => Array.fromAsync.call(function C() { this.tag = 1; }, [7]).then((a) => [a.tag, a[0], a.length]));
rec("fromAsync length", () => [Array.fromAsync.length, Array.fromAsync.name]);
rec("non-enumerable", () => Object.keys(Object).includes("groupBy") || Object.keys(Set.prototype).includes("union"));
return JSON.stringify(out);

}
