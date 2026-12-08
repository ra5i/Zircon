// AsyncSequence.Failure and AsyncIteratorProtocol.Failure (Swift 6, iOS 18) on the iOS 16 runtime.
//
// The iOS 16 Swift runtime's AsyncSequence and AsyncIteratorProtocol have no Failure associated type.
// Their requirement descriptors ($s7FailureSciTl, $s7FailureScITl, $sScI7FailureScI_s5ErrorTn) are
// bound to NULL so the runtime skips them when it builds witness tables: a non-NULL descriptor outside
// the protocol's requirements is a fatal error there (initializeResilientWitnessTable). Code built for
// iOS 18 also passes those descriptors to swift_getAssociatedTypeWitness and
// swift_getAssociatedConformanceWitness, which index the witness table with
// `unsigned(assocType - reqBase)`. With a NULL descriptor that index is garbage, and the read faults.
//
// The app's imports of those two entry points are routed here. Every call with a non-NULL descriptor
// goes to the iOS 16 runtime unchanged. A NULL descriptor with the AsyncSequence or
// AsyncIteratorProtocol requirement base can only be Failure (the one associated type iOS 18 added
// to each protocol), and is answered with the type iOS 18 gives:
//
//  1. A conformance built for iOS 18 still carries its Failure witness in its resilient witness list,
//     with a requirement that reads as NULL here. The patcher marks that entry: its witness points at
//     a "ZRFAILW1" record holding the original mangled name, or the generic parameter whose Failure
//     it is (`Base.Failure`, which the iOS 16 demangler cannot evaluate).
//  2. AsyncSequence.Failure == AsyncIterator.Failure (a requirement of the protocol), so a sequence
//     with no marked witness is answered through its iterator.
//  3. The iOS 16 concurrency library's own iterators have no witness. Their iOS 18 Failure, from the
//     iOS 18 SDK interface, is in `known` below.
//  4. A conformance in the app compiled before Swift 6 has no Failure witness at all; iOS 18 uses the
//     protocol's default, `any Error`.
// Anything else stops the process with a message naming the type, instead of guessing.
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define SWIFTCC __attribute__((swiftcall))
#define EXPORT __attribute__((visibility("default")))

typedef struct { const void *value; size_t state; } md_response;
typedef struct { const char *data; size_t length; } type_name;

typedef SWIFTCC md_response (*assoc_type_fn)(size_t, const void *, const void *, const void *, const void *);
typedef SWIFTCC const void *(*assoc_conf_fn)(const void *, const void *, const void *, const void *, const void *);
typedef SWIFTCC const void *(*by_name_fn)(size_t, const char *, size_t, const void *, const void *const *);
typedef const void *(*conforms_fn)(const void *, const void *);
typedef void (*report_fn)(uint32_t, const char *);
typedef SWIFTCC type_name (*type_name_fn)(const void *, _Bool);

enum { K_NEVER = 1, K_ANY_ERROR, K_PARAM0_SEQUENCE, K_PARAM1 };
static const struct { const char *symbol; int kind; } known[] = {
    {"$sScS8IteratorVMn", K_NEVER},                       // AsyncStream.Iterator
    {"$sScG8IteratorVMn", K_NEVER},                       // TaskGroup.Iterator
    {"$sScs8IteratorVMn", K_PARAM1},                      // AsyncThrowingStream<Element, Failure>.Iterator
    {"$sScg8IteratorVMn", K_PARAM1},                      // ThrowingTaskGroup<ChildTaskResult, Failure>.Iterator
    {"$ss16AsyncMapSequenceV8IteratorVMn", K_PARAM0_SEQUENCE},       // Failure = Base.Failure
    {"$ss19AsyncFilterSequenceV8IteratorVMn", K_PARAM0_SEQUENCE},
    {"$ss19AsyncPrefixSequenceV8IteratorVMn", K_PARAM0_SEQUENCE},
    {"$ss20AsyncFlatMapSequenceV8IteratorVMn", K_PARAM0_SEQUENCE},
    {"$ss22AsyncDropFirstSequenceV8IteratorVMn", K_PARAM0_SEQUENCE},
    {"$ss22AsyncDropWhileSequenceV8IteratorVMn", K_PARAM0_SEQUENCE},
    {"$ss23AsyncCompactMapSequenceV8IteratorVMn", K_PARAM0_SEQUENCE},
    {"$ss24AsyncPrefixWhileSequenceV8IteratorVMn", K_PARAM0_SEQUENCE},
    {"$ss24AsyncThrowingMapSequenceV8IteratorVMn", K_ANY_ERROR},
    {"$ss27AsyncThrowingFilterSequenceV8IteratorVMn", K_ANY_ERROR},
    {"$ss28AsyncThrowingFlatMapSequenceV8IteratorVMn", K_ANY_ERROR},
    {"$ss30AsyncThrowingDropWhileSequenceV8IteratorVMn", K_ANY_ERROR},
    {"$ss31AsyncThrowingCompactMapSequenceV8IteratorVMn", K_ANY_ERROR},
    {"$ss32AsyncThrowingPrefixWhileSequenceV8IteratorVMn", K_ANY_ERROR},
};
#define NKNOWN (sizeof known / sizeof known[0])

static struct {
    assoc_type_fn assoc_type;
    assoc_conf_fn assoc_conf;
    by_name_fn by_name;
    conforms_fn conforms;
    report_fn report;
    type_name_fn name_of;
    const void *seq_base, *iter_base, *seq_proto, *iter_proto, *error_proto;
    const void *iterator_assoc, *iterator_conformance;
    const void *known_desc[NKNOWN];
} R;
static pthread_once_t once = PTHREAD_ONCE_INIT;

static void load(void) {
    void *core = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_NOW | RTLD_NOLOAD);
    void *conc = dlopen("/usr/lib/swift/libswift_Concurrency.dylib", RTLD_NOW);
    if (!core) abort();
    R.assoc_type = (assoc_type_fn)dlsym(core, "swift_getAssociatedTypeWitness");
    R.assoc_conf = (assoc_conf_fn)dlsym(core, "swift_getAssociatedConformanceWitness");
    R.by_name = (by_name_fn)dlsym(core, "swift_getTypeByMangledNameInContextInMetadataState");
    R.conforms = (conforms_fn)dlsym(core, "swift_conformsToProtocol");
    R.report = (report_fn)dlsym(core, "swift_reportError");
    R.name_of = (type_name_fn)dlsym(core, "swift_getTypeName");
    R.error_proto = dlsym(core, "$ss5ErrorMp");
    if (conc) {
        R.seq_base = dlsym(conc, "$sSciTL");
        R.iter_base = dlsym(conc, "$sScITL");
        R.seq_proto = dlsym(conc, "$sSciMp");
        R.iter_proto = dlsym(conc, "$sScIMp");
        R.iterator_assoc = dlsym(conc, "$s13AsyncIteratorSciTl");
        R.iterator_conformance = dlsym(conc, "$sSci13AsyncIteratorSci_ScITn");
        for (size_t i = 0; i < NKNOWN; i++) R.known_desc[i] = dlsym(conc, known[i].symbol);
    }
    if (!R.assoc_type || !R.assoc_conf) abort();
}

static void init(void) { pthread_once(&once, load); }

__attribute__((noreturn)) static void die(const char *what, const void *type) {
    char msg[512];
    const char *tn = "?";
    size_t tl = 1;
    if (type && R.name_of) {
        type_name n = R.name_of(type, 1);
        if (n.data) { tn = n.data; tl = n.length; }
    }
    snprintf(msg, sizeof msg, "Zircon: %s (type: %.*s). This needs the iOS 18 Swift runtime.\n", what, (int)tl, tn);
    if (R.report) R.report(0, msg);
    else fputs(msg, stderr);
    abort();
}

// ---- reading runtime records ----------------------------------------------------------------
static const void *rel_direct(const void *field) {
    int32_t off = *(const int32_t *)field;
    return off ? (const char *)field + off : NULL;
}

static const void *rel_indirectable(const void *field) {
    int32_t off = *(const int32_t *)field;
    if (!off) return NULL;
    const char *p = (const char *)field + (off & ~1);
    return (off & 1) ? *(const void *const *)p : p;
}

// The record the patcher writes for a Failure witness (library/engine/zircon_engine.py).
struct zr_failure_witness {
    char magic[8];                  // "ZRFAILW1"
    uint8_t kind, protocol, reserved0, reserved1;   // kind: 1 name, 2 generic parameter's Failure, 3 unsupported;
                                    // protocol (kind 2): the one the parameter's Failure belongs to
    uint16_t param, reserved2;      // generic parameter (flat index), for kind 2
    int32_t name;                   // relative to this field: the witness's mangled name
    uint32_t name_length;
};
enum { W_NAME = 1, W_PARAM = 2, W_UNSUPPORTED = 3 };
enum { P_SEQUENCE = 0, P_ITERATOR = 1 };

// The marked Failure witness of a conformance descriptor; *nulls counts resilient witnesses whose
// requirement is NULL here (requirements this runtime does not have).
static const struct zr_failure_witness *marked_witness(const char *conf, int *nulls) {
    uint32_t flags = *(const uint32_t *)(conf + 12);
    const char *p = conf + 16;
    *nulls = 0;
    if (flags & 0x40) p += 4;                       // retroactive context
    p += 12 * ((flags >> 8) & 0xFF);                // conditional requirements
    p += 8 * ((flags >> 24) & 0xFF);                // conditional pack shape descriptors
    if (!(flags & 0x10000)) return NULL;            // no resilient witnesses
    uint32_t n = *(const uint32_t *)p;
    p += 4;
    const struct zr_failure_witness *found = NULL;
    for (uint32_t i = 0; i < n; i++) {
        const char *e = p + 8 * i;
        if (rel_indirectable(e)) continue;
        ++*nulls;
        const char *w = rel_direct(e + 4);
        if (w && !((uintptr_t)w & 3) && !memcmp(w, "ZRFAILW1", 8)) found = (const void *)w;
    }
    return found;
}

// The type descriptor a conformance is declared on (NULL for an Objective-C class).
static const void *conformance_type(const char *conf) {
    uint32_t kind = (*(const uint32_t *)(conf + 12) >> 3) & 7;
    if (kind == 0) return rel_direct(conf + 4);
    if (kind == 1) { const void *const *p = rel_direct(conf + 4); return p ? *p : NULL; }
    return NULL;
}

// The generic arguments of `type` as the conformance's type (walking up a class hierarchy).
static const void *const *generic_args(const void *type, const void *desc) {
    if (!desc) return NULL;
    uintptr_t kind = *(const uintptr_t *)type;
    if (kind == 0x200 || kind == 0x201 || kind == 0x202) {     // struct, enum, optional
        if (((const void *const *)type)[1] != desc) die("Failure witness on an unexpected type", type);
        return (const void *const *)type + 2;
    }
    if (kind > 0x7FF || kind == 0) {                           // class (isa pointer)
        for (const char *cls = type; cls; cls = ((const char *const *)cls)[1]) {
            uintptr_t data = *(const uintptr_t *)(cls + 32);
            if (!(data & 3)) break;                            // not a Swift class
            if (*(const void *const *)(cls + 64) != desc) continue;
            const char *d = desc;
            uint32_t flags = *(const uint32_t *)d;
            if (!(flags & 0x80)) return NULL;                  // not generic
            if (flags & (1u << 29)) die("Failure witness on a class with a resilient superclass", type);
            int32_t off = (flags & (1u << 28)) ? -(int32_t)*(const uint32_t *)(d + 24)
                                               : (int32_t)(*(const uint32_t *)(d + 28) - *(const uint32_t *)(d + 32));
            return (const void *const *)cls + off;
        }
        die("Failure witness on a class outside its conforming hierarchy", type);
    }
    die("Failure witness on an unexpected kind of type", type);
}

static const void *by_name(size_t state, const char *name, size_t len, const void *ctx, const void *const *args,
                           const void *type) {
    const void *t = R.by_name(state, name, len, ctx, args);
    if (!t) die("could not resolve a Failure witness", type);
    return t;
}

static const void *failure_of(size_t request, const void *type, const void *const *wtable, int proto, int depth);

static const void *param_failure(size_t request, const void *base, int proto, int depth) {
    const void *pw = R.conforms(base, proto == P_SEQUENCE ? R.seq_proto : R.iter_proto);
    if (!pw) die("a generic parameter's Failure has no conformance", base);
    return failure_of(request, base, pw, proto, depth + 1);
}

static int in_system_image(const void *p) {
    Dl_info info;
    if (!dladdr(p, &info) || !info.dli_fname) return 0;
    return !strncmp(info.dli_fname, "/System/", 8) || !strncmp(info.dli_fname, "/usr/lib/", 9) ||
           strstr(info.dli_fname, "/RuntimeRoot/") != NULL;
}

static const void *failure_of(size_t request, const void *type, const void *const *wtable, int proto, int depth) {
    size_t state = request & 0xFF;
    if (depth > 32) die("Failure is nested too deeply", type);
    const char *conf = wtable[0];
    int nulls;
    const struct zr_failure_witness *w = marked_witness(conf, &nulls);
    if (w) {
        const void *desc = conformance_type(conf);
        const void *const *args = generic_args(type, desc);
        const char *name = rel_direct(&w->name);
        switch (w->kind) {
        case W_NAME:
            return by_name(state, name, w->name_length, desc, args, type);
        case W_PARAM:
            if (!args) die("Failure witness names a generic parameter of a non-generic type", type);
            return param_failure(request, args[w->param], w->protocol, depth);
        default:
            die("this Failure witness has a form Zircon does not support", type);
        }
    }
    if (proto == P_SEQUENCE) {
        if (!R.iterator_assoc || !R.iterator_conformance) die("AsyncSequence is unavailable", type);
        const void *it = R.assoc_type(request, wtable, type, R.seq_base, R.iterator_assoc).value;
        const void *iw = R.assoc_conf(wtable, type, it, R.seq_base, R.iterator_conformance);
        return failure_of(request, it, iw, P_ITERATOR, depth + 1);
    }
    const void *desc = conformance_type(conf);
    for (size_t i = 0; desc && i < NKNOWN; i++) {
        if (R.known_desc[i] != desc) continue;
        const void *const *args = generic_args(type, desc);
        switch (known[i].kind) {
        case K_NEVER: return by_name(0, "s5NeverO", 8, NULL, NULL, type);
        case K_ANY_ERROR: return by_name(0, "s5Error_p", 9, NULL, NULL, type);
        case K_PARAM1: return args[1];
        case K_PARAM0_SEQUENCE: return param_failure(request, args[0], P_SEQUENCE, depth);
        }
    }
    if (nulls == 0 && !in_system_image(conf))
        return by_name(0, "s5Error_p", 9, NULL, NULL, type);   // pre-Swift 6 conformance: the default
    die("AsyncIteratorProtocol.Failure of this iterator is not known on iOS 16", type);
}

// ---- the routed entry points ----------------------------------------------------------------
EXPORT SWIFTCC md_response zircon_getAssociatedTypeWitness(size_t request, const void *wtable,
                                                          const void *type, const void *reqBase,
                                                          const void *assocType) {
    init();
    if (__builtin_expect(assocType != NULL, 1))
        return R.assoc_type(request, wtable, type, reqBase, assocType);
    if (reqBase && reqBase == R.seq_base) {
        const void *t = failure_of(request, type, wtable, P_SEQUENCE, 0);
        return (md_response){t, request & 0xFF};
    }
    if (reqBase && reqBase == R.iter_base) {
        const void *t = failure_of(request, type, wtable, P_ITERATOR, 0);
        return (md_response){t, request & 0xFF};
    }
    die("an associated type this app uses does not exist on this iOS version", type);
}

EXPORT SWIFTCC const void *zircon_getAssociatedConformanceWitness(const void *wtable, const void *type,
                                                                 const void *assocType, const void *reqBase,
                                                                 const void *assocConformance) {
    init();
    if (__builtin_expect(assocConformance != NULL, 1))
        return R.assoc_conf(wtable, type, assocType, reqBase, assocConformance);
    // Failure: Error, the one associated conformance iOS 18 added to these protocols.
    if (reqBase && (reqBase == R.iter_base || reqBase == R.seq_base)) {
        const void *e = R.conforms(assocType, R.error_proto);
        if (!e) die("Failure does not conform to Error", assocType);
        return e;
    }
    die("an associated conformance this app uses does not exist on this iOS version", type);
}

// For the AsyncIteratorProtocol.next(isolation:) stand-in: the iterator's Failure type.
EXPORT const void *zircon_iteratorFailure(const void *type) {
    init();
    const void *w = R.iter_proto ? R.conforms(type, R.iter_proto) : NULL;
    if (!w) die("not an AsyncIteratorProtocol type", type);
    return failure_of(0, type, w, P_ITERATOR, 0);
}
