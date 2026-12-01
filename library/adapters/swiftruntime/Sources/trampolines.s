// ZirconSwiftRuntimeCompat — Swift runtime entry points that apps built for
// iOS 18 call and the iOS 16 runtime does not export. Each one is forwarded to
// the older entry point with identical semantics (arm64, no pointer auth):
//
//  * swift_conformsToProtocol2, swift_getOpaqueTypeMetadata2,
//    swift_getOpaqueTypeConformance2, swift_getTypeByMangledNameInContext2,
//    swift_getTypeByMangledNameInContextInMetadataState2:
//    in the Swift runtime source each "2" variant authenticates its descriptor
//    pointer (a no-op without pointer authentication) and then runs the same
//    implementation as the unsuffixed function, with the same arguments.
//  * swift_retain_x8 / swift_release_x8: the object is passed in x8 instead of
//    x0. The iOS 18 implementation moves it to x0 and performs swift_retain /
//    swift_release (it tail-calls them on its slow path), clobbering only
//    caller-saved registers. Same here.
//
// Exported under zircon_* names; build.sh aliases them to the Swift names.

    .text
    .p2align 2

    .globl _zircon_conformsToProtocol2
_zircon_conformsToProtocol2:
    b _swift_conformsToProtocol

    .globl _zircon_getOpaqueTypeMetadata2
_zircon_getOpaqueTypeMetadata2:
    b _swift_getOpaqueTypeMetadata

    .globl _zircon_getOpaqueTypeConformance2
_zircon_getOpaqueTypeConformance2:
    b _swift_getOpaqueTypeConformance

    .globl _zircon_getTypeByMangledNameInContext2
_zircon_getTypeByMangledNameInContext2:
    b _swift_getTypeByMangledNameInContext

    .globl _zircon_getTypeByMangledNameInContextInMetadataState2
_zircon_getTypeByMangledNameInContextInMetadataState2:
    b _swift_getTypeByMangledNameInContextInMetadataState

    .globl _zircon_retain_x8
_zircon_retain_x8:
    mov x0, x8
    b _swift_retain

    .globl _zircon_release_x8
_zircon_release_x8:
    mov x0, x8
    b _swift_release
