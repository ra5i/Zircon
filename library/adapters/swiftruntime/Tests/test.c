// Differential test: each ZIRCON entry point vs Apple's native implementation
// (the macOS Swift runtime exports both the new and the old names).
#include <dlfcn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct { const void *value; uintptr_t state; } MetadataResponse;
typedef struct { void *object; void *buffer; } BoxPair;

typedef const void *(*conforms_fn)(const void *type, const void *proto);
typedef __attribute__((swiftcall)) MetadataResponse (*opaque_md_fn)(uintptr_t req, const void *const *args, const void *desc, uintptr_t idx);
typedef __attribute__((swiftcall)) const void *(*opaque_wt_fn)(const void *const *args, const void *desc, uintptr_t idx);
typedef __attribute__((swiftcall)) const void *(*byname_fn)(const char *name, size_t len, const void *ctx, const void *const *args);
typedef __attribute__((swiftcall)) const void *(*byname_state_fn)(size_t state, const char *name, size_t len, const void *ctx, const void *const *args);
typedef __attribute__((swiftcall)) void (*will_throw_fn)(void *value, const void *type, const void *conf);

static int fails, passes;
#define CHECK(cond, ...) do { if (cond) passes++; else { fails++; printf("FAIL: " __VA_ARGS__); printf("\n"); } } while (0)

static void *z, *n;   // zircon dylib, native (RTLD_DEFAULT)
static void *sym(void *h, const char *s) { void *p = dlsym(h, s); if (!p) { printf("missing %s\n", s); fails++; } return p; }

static int hook_calls; static void *hook_last;
static void hook(void *err) { hook_calls++; hook_last = err; }

extern size_t swift_retainCount(void *);
extern void *ztest_new_box(void);

// Call a function whose argument is in x8, the way Swift 6 code calls swift_retain_x8.
static void *call_x8(void *fn, void *obj) {
    void *ret;
    __asm__ volatile("mov x8, %[o]\n\tblr %[f]\n\tmov %[r], x0"
                     : [r] "=r"(ret) : [o] "r"(obj), [f] "r"(fn)
                     : "x0","x1","x2","x3","x4","x5","x6","x7","x8","x9","x10","x11","x12","x13","x14","x15","x16","x17","x30","memory");
    return ret;
}

// Call a function whose argument is in x1 / x19.
static void *call_x1(void *fn, void *obj) {
    void *ret;
    __asm__ volatile("mov x1, %[o]\n\tblr %[f]\n\tmov %[r], x0"
                     : [r] "=r"(ret) : [o] "r"(obj), [f] "r"(fn)
                     : "x0","x1","x2","x3","x4","x5","x6","x7","x8","x9","x10","x11","x12","x13","x14","x15","x16","x17","x30","memory");
    return ret;
}
static void *call_x19(void *fn, void *obj) {
    void *ret;
    __asm__ volatile("mov x19, %[o]\n\tblr %[f]\n\tmov %[r], x0"
                     : [r] "=r"(ret) : [o] "r"(obj), [f] "r"(fn)
                     : "x0","x1","x2","x3","x4","x5","x6","x7","x8","x9","x10","x11","x12","x13","x14","x15","x16","x17","x19","x30","memory");
    return ret;
}
// Call fn(x0, x1) with self in x20, as Swift methods are called.
static void *call_self(void *fn, void *self, uintptr_t a0, uintptr_t a1) {
    register uintptr_t r0 __asm__("x0") = a0;
    register uintptr_t r1 __asm__("x1") = a1;
    register void *r20 __asm__("x20") = self;
    __asm__ volatile("blr %[f]" : "+r"(r0), "+r"(r1), "+r"(r20) : [f] "r"(fn)
                     : "x2","x3","x4","x5","x6","x7","x8","x9","x10","x11","x12","x13","x14","x15","x16","x17","x30","memory");
    return (void *)r0;
}
extern void ztest_ca_reset(intptr_t); extern void *ztest_ca_ptr(intptr_t);
extern intptr_t ztest_ca_count(intptr_t), ztest_ca_capacity(intptr_t); extern _Bool ztest_ca_same(void);
extern void *ztest_new_elem(void); extern void ztest_ca_share(void);
typedef const void *(*ext_fn_t)(uintptr_t, uintptr_t, const void *const *, const uint32_t *, const void *, const void *, uint32_t, const void *);

int main(int argc, char **argv) {
    z = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!z) { printf("dlopen failed: %s\n", dlerror()); return 2; }
    n = RTLD_DEFAULT;
    void *fixture = dlopen(argv[2], RTLD_NOW | RTLD_GLOBAL);
    if (!fixture) { printf("fixture dlopen failed: %s\n", dlerror()); return 2; }

    const void *intT = sym(n, "$sSiN"), *strT = sym(n, "$sSSN");
    const void *hashable = sym(n, "$sSHMp"), *errorP = sym(n, "$ss5ErrorMp");

    // conformsToProtocol2
    conforms_fn zc = sym(z, "zircon_conformsToProtocol2"), nc = sym(n, "swift_conformsToProtocol2");
    CHECK(zc(intT, hashable) == nc(intT, hashable) && zc(intT, hashable) != NULL, "conformsToProtocol2 Int:Hashable");
    CHECK(zc(intT, errorP) == nc(intT, errorP) && zc(intT, errorP) == NULL, "conformsToProtocol2 Int:Error (none)");
    CHECK(zc(strT, hashable) == nc(strT, hashable), "conformsToProtocol2 String:Hashable");

    // getTypeByMangledNameInContext2 / InMetadataState2
    byname_fn zb = sym(z, "zircon_getTypeByMangledNameInContext2"), nb = sym(n, "swift_getTypeByMangledNameInContext2");
    CHECK(zb("Si", 2, NULL, NULL) == nb("Si", 2, NULL, NULL) && zb("Si", 2, NULL, NULL) == intT, "getTypeByMangledNameInContext2 Si");
    CHECK(zb("SaySSG", 6, NULL, NULL) == nb("SaySSG", 6, NULL, NULL), "getTypeByMangledNameInContext2 [String]");
    byname_state_fn zs = sym(z, "zircon_getTypeByMangledNameInContextInMetadataState2"), ns = sym(n, "swift_getTypeByMangledNameInContextInMetadataState2");
    CHECK(zs(0, "Si", 2, NULL, NULL) == ns(0, "Si", 2, NULL, NULL), "…InMetadataState2 Si");

    // getOpaqueTypeMetadata2 / Conformance2, with the fixture's `some Hashable`
    const void *desc = sym(fixture, "$s5ztest5zmakeQryFQOMQ");
    opaque_md_fn zm = sym(z, "zircon_getOpaqueTypeMetadata2"), nm = sym(n, "swift_getOpaqueTypeMetadata2");
    MetadataResponse a = zm(0, NULL, desc, 0), b = nm(0, NULL, desc, 0);
    CHECK(a.value == b.value && a.value == intT, "getOpaqueTypeMetadata2 -> Int");
    opaque_wt_fn zw = sym(z, "zircon_getOpaqueTypeConformance2"), nw = sym(n, "swift_getOpaqueTypeConformance2");
    CHECK(zw(NULL, desc, 1) == nw(NULL, desc, 1) && zw(NULL, desc, 1) != NULL, "getOpaqueTypeConformance2 Hashable witness");

    // retain_x8 / release_x8: object passed in x8
    void *box = ztest_new_box();
    size_t rc0 = swift_retainCount(box);
    void *r = call_x8(sym(z, "zircon_retain_x8"), box);
    CHECK(swift_retainCount(box) == rc0 + 1 && r == box, "retain_x8 +1 and returns object in x0");
    call_x8(sym(z, "zircon_release_x8"), box);
    CHECK(swift_retainCount(box) == rc0, "release_x8 -1");

    // retain_x1 / release_x1 / retain_x19 / release_x19
    size_t rc1 = swift_retainCount(box);
    CHECK(call_x1(sym(z, "zircon_retain_x1"), box) == box && swift_retainCount(box) == rc1 + 1, "retain_x1 +1");
    call_x1(sym(z, "zircon_release_x1"), box);
    CHECK(swift_retainCount(box) == rc1, "release_x1 -1");
    CHECK(call_x19(sym(z, "zircon_retain_x19"), box) == box && swift_retainCount(box) == rc1 + 1, "retain_x19 +1");
    call_x19(sym(z, "zircon_release_x19"), box);
    CHECK(swift_retainCount(box) == rc1, "release_x19 -1");

    // getExtendedFunctionTypeMetadata: without extended information it must
    // return exactly what the native runtime returns: (Int) -> String, (Int) throws -> String
    ext_fn_t ze = sym(z, "zircon_getExtendedFunctionTypeMetadata"), ne = sym(n, "swift_getExtendedFunctionTypeMetadata");
    const void *params[1] = { intT };
    uintptr_t plain = 1 /*1 param*/ | 0x04000000 /*escaping*/;
    CHECK(ze(plain, 0, params, NULL, strT, NULL, 0, NULL) == ne(plain, 0, params, NULL, strT, NULL, 0, NULL), "extended metadata (Int) -> String");
    CHECK(ze(plain | 0x01000000, 0, params, NULL, strT, NULL, 0, NULL) == ne(plain | 0x01000000, 0, params, NULL, strT, NULL, 0, NULL), "extended metadata (Int) throws -> String");
    // typed throws(ZError) becomes plain `throws` (documented difference)
    const void *zerrT = sym(fixture, "$s5ztest6ZErrorON");
    CHECK(ze(plain | 0x80000000, 0, params, NULL, strT, NULL, 1, zerrT) == ne(plain | 0x01000000, 0, params, NULL, strT, NULL, 0, NULL), "typed throws -> throws");

    // Pre-specializations <AnyObject>: thunk (index 1) vs native (index 0) on equal arrays.
    {
        const char *rc = "$ss15ContiguousArrayV15reserveCapacityyySiFyXl_Ts5";
        ztest_ca_reset(3);
        call_self(sym(n, rc), ztest_ca_ptr(0), 50, 0);
        call_self(sym(z, rc), ztest_ca_ptr(1), 50, 0);
        CHECK(ztest_ca_capacity(0) == ztest_ca_capacity(1) && ztest_ca_capacity(1) >= 50 && ztest_ca_same(), "ContiguousArray.reserveCapacity<AnyObject>");
        const char *ap = "$ss15ContiguousArrayV37_appendElementAssumeUniqueAndCapacity_03newD0ySi_xntFyXl_Ts5";
        void *e = ztest_new_elem();
        size_t erc = swift_retainCount(e);
        call_self(sym(z, ap), ztest_ca_ptr(1), 3, (uintptr_t)e);   // thunk consumes the +1
        void *e2 = e; swift_retainCount(e2);
        CHECK(ztest_ca_count(1) == 4 && swift_retainCount(e) == erc, "ContiguousArray._appendElementAssumeUniqueAndCapacity<AnyObject> (indirect element, owned)");
        const char *mk = "$ss15ContiguousArrayV034_makeUniqueAndReserveCapacityIfNotD0yyFyXl_Ts5";
        ztest_ca_reset(2); ztest_ca_share();                       // not unique: both must copy
        call_self(sym(n, mk), ztest_ca_ptr(0), 0, 0);
        call_self(sym(z, mk), ztest_ca_ptr(1), 0, 0);
        CHECK(ztest_ca_same() && ztest_ca_capacity(0) == ztest_ca_capacity(1), "ContiguousArray._makeUniqueAndReserveCapacityIfNotUnique<AnyObject>");
    }

    // willThrowTypedImpl
    will_throw_fn zt = sym(z, "zircon_willThrowTypedImpl");
    const void *zerr = sym(fixture, "$s5ztest6ZErrorON");
    const void *zerrConf = nc(zerr, errorP);   // witness table, looked up the way Swift does
    void (**willThrow)(void *) = sym(n, "_swift_willThrow");
    unsigned char storage[8] = {0};
    *willThrow = NULL; hook_calls = 0;
    zt(storage, zerr, zerrConf);
    CHECK(hook_calls == 0, "willThrowTypedImpl without hook does nothing");
    *willThrow = hook;
    zt(storage, zerr, zerrConf);
    CHECK(hook_calls == 1 && hook_last != NULL, "willThrowTypedImpl calls the _swift_willThrow hook once with a box");
    *willThrow = NULL;

    printf("%d passed, %d failed\n", passes, fails);
    return fails ? 1 : 0;
}
