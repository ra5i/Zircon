// swift_willThrowTypedImpl (Swift 6, typed throws) for the iOS 16 runtime.
// It is a debugger/instrumentation hook: with no handler installed it does
// nothing. When the older `_swift_willThrow` hook is set (the iOS 16 runtime
// has it), the error is boxed, handed to that hook, and the box released,
// matching the Swift 6 runtime's fallback path. Typed-throw handlers
// (_swift_willThrowTypedImpl) do not exist on iOS 16, so that branch is absent.
#include <stdbool.h>

typedef struct { void *object; void *buffer; } BoxPair;

extern void (*_swift_willThrow)(void *error) __attribute__((weak_import));
extern __attribute__((swiftcall)) BoxPair swift_allocError(const void *type, const void *conformance,
                                                           void *value, bool isTake);
extern void swift_errorRelease(void *error);

__attribute__((swiftcall, visibility("default")))
void zircon_willThrowTypedImpl(void *value, const void *type, const void *errorConformance) {
    if (&_swift_willThrow == 0) return;
    void (*handler)(void *) = __atomic_load_n(&_swift_willThrow, __ATOMIC_ACQUIRE);
    if (__builtin_expect(handler == 0, 1)) return;
    BoxPair box = swift_allocError(type, errorConformance, value, false);
    handler(box.object);
    swift_errorRelease(box.object);
}
