// swift_getExtendedFunctionTypeMetadata (Swift 6 / iOS 18) for the iOS 16 runtime.
//
// The extended form adds ExtendedFunctionTypeFlags (typed throws, @isolated(any),
// sending results) and a thrown-error type to a function type. The iOS 16 runtime
// cannot represent them, so the type is built without them:
//  * the HasExtendedFlags bit is cleared from FunctionTypeFlags;
//  * a typed throw keeps the Throws bit, so the function type is `throws`;
//  * @isolated(any) and sending-result information is dropped.
// Two function types that differ only in that information get the same metadata.
#include <stddef.h>
#include <stdint.h>

typedef struct Metadata Metadata;
extern const Metadata *swift_getFunctionTypeMetadataGlobalActor(
    uintptr_t flags, uintptr_t diffKind, const Metadata *const *parameters,
    const uint32_t *parameterFlags, const Metadata *result, const Metadata *globalActor);

#define FUNCTION_HAS_EXTENDED_FLAGS 0x80000000u
#define FUNCTION_THROWS             0x01000000u

__attribute__((visibility("default")))
const Metadata *zircon_getExtendedFunctionTypeMetadata(
    uintptr_t flags, uintptr_t diffKind, const Metadata *const *parameters,
    const uint32_t *parameterFlags, const Metadata *result, const Metadata *globalActor,
    uint32_t extendedFlags, const Metadata *thrownError) {
    flags &= ~(uintptr_t)FUNCTION_HAS_EXTENDED_FLAGS;
    if (thrownError) flags |= FUNCTION_THROWS;
    return swift_getFunctionTypeMetadataGlobalActor(flags, diffKind, parameters, parameterFlags, result, globalActor);
}

// Metadata of AnyObject (a class-constrained existential with no protocols),
// for the pre-specialization thunks. swift_getExistentialTypeMetadata uniques
// it; the result is cached here as well.
extern const Metadata *swift_getExistentialTypeMetadata(uintptr_t classConstraint, const Metadata *superclass,
                                                        size_t numProtocols, const void *protocols);
__attribute__((visibility("hidden")))
const Metadata *zircon_anyobject_metadata(void) {
    static const Metadata *md;
    const Metadata *m = __atomic_load_n(&md, __ATOMIC_ACQUIRE);
    if (!m) {
        m = swift_getExistentialTypeMetadata(0 /* ProtocolClassConstraint::Class */, NULL, 0, NULL);
        __atomic_store_n(&md, m, __ATOMIC_RELEASE);
    }
    return m;
}
