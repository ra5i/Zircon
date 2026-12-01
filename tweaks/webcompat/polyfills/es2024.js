// ZIRCON WebCompat: ECMAScript built-ins that newer JavaScriptCore ships and
// iOS 16.1 does not. Each one is installed only if the running engine lacks
// it, as a non-enumerable property like the native built-in, so pages on a
// newer engine see no change. No network access, storage or page data use.
(function () {
  "use strict";

  const hasOwn = Object.prototype.hasOwnProperty;
  const define = (obj, name, value) => {
    if (obj == null || hasOwn.call(obj, name)) return;
    Object.defineProperty(obj, name, { value, writable: true, configurable: true, enumerable: false });
  };
  const isCallable = (f) => typeof f === "function";
  const isObject = (o) => (typeof o === "object" && o !== null) || typeof o === "function";
  const toIntegerOrInfinity = (v) => {
    const n = Number(v);
    if (Number.isNaN(n) || n === 0) return 0;
    if (!Number.isFinite(n)) return n;
    return Math.trunc(n);
  };

  // ---- Object.groupBy / Map.groupBy (ES2024) -----------------------------
  function groupInto(items, callback, coerceKey, add) {
    if (items == null) throw new TypeError("groupBy called on null or undefined");
    if (!isCallable(callback)) throw new TypeError("callback is not a function");
    let k = 0;
    for (const value of items) {
      add(coerceKey(callback(value, k)), value);
      k++;
    }
  }
  define(Object, "groupBy", {
    groupBy(items, callback) {
      const result = Object.create(null);
      groupInto(items, callback,
        (key) => (typeof key === "symbol" ? key : String(key)),
        (key, value) => { (hasOwn.call(result, key) ? result[key] : (result[key] = [])).push(value); });
      return result;
    },
  }.groupBy);
  define(Map, "groupBy", {
    groupBy(items, callback) {
      const map = new Map();
      groupInto(items, callback,
        (key) => (Object.is(key, -0) ? 0 : key),
        (key, value) => { const g = map.get(key); if (g) g.push(value); else map.set(key, [value]); });
      return map;
    },
  }.groupBy);

  // ---- Promise.withResolvers (ES2024) ------------------------------------
  define(Promise, "withResolvers", {
    withResolvers() {
      let resolve, reject;
      const promise = new this((res, rej) => { resolve = res; reject = rej; });
      return { promise, resolve, reject };
    },
  }.withResolvers);

  // ---- String.prototype.isWellFormed / toWellFormed (ES2024) -------------
  const LONE_SURROGATE = /[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(^|[^\uD800-\uDBFF])[\uDC00-\uDFFF]/;
  const thisString = (v, name) => {
    if (v == null) throw new TypeError(`String.prototype.${name} called on null or undefined`);
    return String(v);
  };
  define(String.prototype, "isWellFormed", {
    isWellFormed() { return !LONE_SURROGATE.test(thisString(this, "isWellFormed")); },
  }.isWellFormed);
  define(String.prototype, "toWellFormed", {
    toWellFormed() {
      const s = thisString(this, "toWellFormed");
      let out = "";
      for (let i = 0; i < s.length; i++) {
        const c = s.charCodeAt(i);
        if (c >= 0xd800 && c <= 0xdbff) {
          const d = s.charCodeAt(i + 1);
          if (d >= 0xdc00 && d <= 0xdfff) { out += s[i] + s[i + 1]; i++; continue; }
          out += "�"; continue;
        }
        out += (c >= 0xdc00 && c <= 0xdfff) ? "�" : s[i];
      }
      return out;
    },
  }.toWellFormed);

  // ---- Array.fromAsync (ES2024) ------------------------------------------
  define(Array, "fromAsync", {
    async fromAsync(asyncItems, mapfn = undefined, thisArg = undefined) {
      if (mapfn !== undefined && !isCallable(mapfn)) throw new TypeError("mapfn is not a function");
      const C = this;
      const make = (len) => (isCallable(C) && C !== Array ? (len === undefined ? new C() : new C(len)) : (len === undefined ? [] : new Array(len)));
      const usingAsync = asyncItems != null ? asyncItems[Symbol.asyncIterator] : undefined;
      const usingSync = asyncItems != null ? asyncItems[Symbol.iterator] : undefined;
      if (usingAsync != null || usingSync != null) {
        const A = make();
        let k = 0;
        const iterable = usingAsync != null ? asyncItems : { [Symbol.asyncIterator]: async function* () { for (const v of asyncItems) yield await v; } };
        for await (const v of iterable) {
          const mapped = mapfn === undefined ? v : await mapfn.call(thisArg, v, k);
          Object.defineProperty(A, k, { value: mapped, writable: true, enumerable: true, configurable: true });
          k++;
        }
        A.length = k;
        return A;
      }
      const arrayLike = Object(asyncItems);
      const len = Math.min(Math.max(toIntegerOrInfinity(arrayLike.length), 0), Number.MAX_SAFE_INTEGER);
      const A = make(len);
      for (let k = 0; k < len; k++) {
        const v = await arrayLike[k];
        const mapped = mapfn === undefined ? v : await mapfn.call(thisArg, v, k);
        Object.defineProperty(A, k, { value: mapped, writable: true, enumerable: true, configurable: true });
      }
      A.length = len;
      return A;
    },
  }.fromAsync);

  // ---- Set methods (ES2025) ----------------------------------------------
  // GetSetRecord: the argument only needs size, has() and keys().
  function getSetRecord(obj) {
    if (!isObject(obj)) throw new TypeError("argument must be an object");
    const rawSize = obj.size;
    const numSize = Number(rawSize);
    if (Number.isNaN(numSize)) throw new TypeError("size is not a number");
    const size = toIntegerOrInfinity(numSize);
    if (size < 0) throw new RangeError("size must not be negative");
    const has = obj.has;
    if (!isCallable(has)) throw new TypeError("has is not a function");
    const keys = obj.keys;
    if (!isCallable(keys)) throw new TypeError("keys is not a function");
    return { obj, size, has: (v) => Boolean(has.call(obj, v)), keys: () => keys.call(obj) };
  }
  const thisSet = (s, name) => {
    if (!(s instanceof Set)) throw new TypeError(`Set.prototype.${name} called on incompatible receiver`);
    return s;
  };
  function* iterKeys(rec) {
    const it = rec.keys();
    if (!isObject(it)) throw new TypeError("keys() did not return an object");
    const next = it.next;
    for (;;) {
      const r = next.call(it);
      if (!isObject(r)) throw new TypeError("iterator result is not an object");
      if (r.done) return;
      yield r.value;
    }
  }
  const norm = (v) => (Object.is(v, -0) ? 0 : v);
  const setMethods = {
    union(other) { const s = thisSet(this, "union"); const rec = getSetRecord(other); const r = new Set(s); for (const k of iterKeys(rec)) r.add(norm(k)); return r; },
    intersection(other) {
      const s = thisSet(this, "intersection"); const rec = getSetRecord(other); const r = new Set();
      if (s.size <= rec.size) { for (const v of [...s]) if (rec.has(v)) r.add(v); }
      else { for (const k of iterKeys(rec)) { const v = norm(k); if (s.has(v)) r.add(v); } }
      return r;
    },
    difference(other) {
      const s = thisSet(this, "difference"); const rec = getSetRecord(other); const r = new Set(s);
      if (s.size <= rec.size) { for (const v of [...s]) if (rec.has(v)) r.delete(v); }
      else { for (const k of iterKeys(rec)) r.delete(norm(k)); }
      return r;
    },
    symmetricDifference(other) {
      const s = thisSet(this, "symmetricDifference"); const rec = getSetRecord(other); const r = new Set(s);
      for (const k of iterKeys(rec)) { const v = norm(k); if (s.has(v)) r.delete(v); else r.add(v); }
      return r;
    },
    isSubsetOf(other) { const s = thisSet(this, "isSubsetOf"); const rec = getSetRecord(other); if (s.size > rec.size) return false; for (const v of [...s]) if (!rec.has(v)) return false; return true; },
    isSupersetOf(other) { const s = thisSet(this, "isSupersetOf"); const rec = getSetRecord(other); if (s.size < rec.size) return false; for (const k of iterKeys(rec)) if (!s.has(k)) return false; return true; },
    isDisjointFrom(other) {
      const s = thisSet(this, "isDisjointFrom"); const rec = getSetRecord(other);
      if (s.size <= rec.size) { for (const v of [...s]) if (rec.has(v)) return false; }
      else { for (const k of iterKeys(rec)) if (s.has(k)) return false; }
      return true;
    },
  };
  for (const name of Object.keys(setMethods)) define(Set.prototype, name, setMethods[name]);
})();
