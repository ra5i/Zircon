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

// swift_retain_xN / swift_release_xN (iOS 18): the object is in register xN.
// The iOS 18 implementations move it to x0 and run swift_retain / swift_release
// (their slow paths call those functions), so callers already treat all
// caller-saved registers as clobbered.  Same here.
    .globl _zircon_retain_x1
_zircon_retain_x1:
    mov x0, x1
    b _swift_retain

    .globl _zircon_retain_x2
_zircon_retain_x2:
    mov x0, x2
    b _swift_retain

    .globl _zircon_retain_x3
_zircon_retain_x3:
    mov x0, x3
    b _swift_retain

    .globl _zircon_retain_x4
_zircon_retain_x4:
    mov x0, x4
    b _swift_retain

    .globl _zircon_retain_x5
_zircon_retain_x5:
    mov x0, x5
    b _swift_retain

    .globl _zircon_retain_x6
_zircon_retain_x6:
    mov x0, x6
    b _swift_retain

    .globl _zircon_retain_x7
_zircon_retain_x7:
    mov x0, x7
    b _swift_retain

    .globl _zircon_retain_x9
_zircon_retain_x9:
    mov x0, x9
    b _swift_retain

    .globl _zircon_retain_x10
_zircon_retain_x10:
    mov x0, x10
    b _swift_retain

    .globl _zircon_retain_x11
_zircon_retain_x11:
    mov x0, x11
    b _swift_retain

    .globl _zircon_retain_x12
_zircon_retain_x12:
    mov x0, x12
    b _swift_retain

    .globl _zircon_retain_x13
_zircon_retain_x13:
    mov x0, x13
    b _swift_retain

    .globl _zircon_retain_x14
_zircon_retain_x14:
    mov x0, x14
    b _swift_retain

    .globl _zircon_retain_x15
_zircon_retain_x15:
    mov x0, x15
    b _swift_retain

    .globl _zircon_retain_x19
_zircon_retain_x19:
    mov x0, x19
    b _swift_retain

    .globl _zircon_retain_x20
_zircon_retain_x20:
    mov x0, x20
    b _swift_retain

    .globl _zircon_retain_x21
_zircon_retain_x21:
    mov x0, x21
    b _swift_retain

    .globl _zircon_retain_x22
_zircon_retain_x22:
    mov x0, x22
    b _swift_retain

    .globl _zircon_retain_x23
_zircon_retain_x23:
    mov x0, x23
    b _swift_retain

    .globl _zircon_retain_x24
_zircon_retain_x24:
    mov x0, x24
    b _swift_retain

    .globl _zircon_retain_x25
_zircon_retain_x25:
    mov x0, x25
    b _swift_retain

    .globl _zircon_retain_x26
_zircon_retain_x26:
    mov x0, x26
    b _swift_retain

    .globl _zircon_retain_x27
_zircon_retain_x27:
    mov x0, x27
    b _swift_retain

    .globl _zircon_retain_x28
_zircon_retain_x28:
    mov x0, x28
    b _swift_retain

    .globl _zircon_release_x1
_zircon_release_x1:
    mov x0, x1
    b _swift_release

    .globl _zircon_release_x2
_zircon_release_x2:
    mov x0, x2
    b _swift_release

    .globl _zircon_release_x3
_zircon_release_x3:
    mov x0, x3
    b _swift_release

    .globl _zircon_release_x4
_zircon_release_x4:
    mov x0, x4
    b _swift_release

    .globl _zircon_release_x5
_zircon_release_x5:
    mov x0, x5
    b _swift_release

    .globl _zircon_release_x6
_zircon_release_x6:
    mov x0, x6
    b _swift_release

    .globl _zircon_release_x7
_zircon_release_x7:
    mov x0, x7
    b _swift_release

    .globl _zircon_release_x9
_zircon_release_x9:
    mov x0, x9
    b _swift_release

    .globl _zircon_release_x10
_zircon_release_x10:
    mov x0, x10
    b _swift_release

    .globl _zircon_release_x11
_zircon_release_x11:
    mov x0, x11
    b _swift_release

    .globl _zircon_release_x12
_zircon_release_x12:
    mov x0, x12
    b _swift_release

    .globl _zircon_release_x13
_zircon_release_x13:
    mov x0, x13
    b _swift_release

    .globl _zircon_release_x14
_zircon_release_x14:
    mov x0, x14
    b _swift_release

    .globl _zircon_release_x15
_zircon_release_x15:
    mov x0, x15
    b _swift_release

    .globl _zircon_release_x19
_zircon_release_x19:
    mov x0, x19
    b _swift_release

    .globl _zircon_release_x20
_zircon_release_x20:
    mov x0, x20
    b _swift_release

    .globl _zircon_release_x21
_zircon_release_x21:
    mov x0, x21
    b _swift_release

    .globl _zircon_release_x22
_zircon_release_x22:
    mov x0, x22
    b _swift_release

    .globl _zircon_release_x23
_zircon_release_x23:
    mov x0, x23
    b _swift_release

    .globl _zircon_release_x24
_zircon_release_x24:
    mov x0, x24
    b _swift_release

    .globl _zircon_release_x25
_zircon_release_x25:
    mov x0, x25
    b _swift_release

    .globl _zircon_release_x26
_zircon_release_x26:
    mov x0, x26
    b _swift_release

    .globl _zircon_release_x27
_zircon_release_x27:
    mov x0, x27
    b _swift_release

    .globl _zircon_release_x28
_zircon_release_x28:
    mov x0, x28
    b _swift_release

// __swiftImmortalRefCount (Swift 5.9+): refcount word of statically allocated
// objects. Low 32 bits all ones with UseSlowRC set is also how the iOS 16
// runtime recognises an immortal object.
    .globl __swiftImmortalRefCount
    .set __swiftImmortalRefCount, 0x80000004ffffffff
