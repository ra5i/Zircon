
// Generic pre-specializations <AnyObject> (Swift 5.9+ libswiftCore) of Array /
// ContiguousArray internals that inlined code calls, forwarded to the generic
// methods iOS 16 exports (the other four are in ZirconSwiftAPICompat).
// Calling convention of the generic methods (verified with swiftc IR):
//  * mutating:     formal args, metadata of the full Self type, self in x20;
//  * non-mutating: formal args, self, then the element (AnyObject) metadata.
// Self metadata comes from the type's metadata accessor, AnyObject metadata
// from zircon_anyobject_metadata (both cached by the runtime). An element
// passed by value (owned class reference) is passed to the generic method
// indirectly: stored on the stack, its address passed; the callee consumes it.
    .p2align 2
    .globl _zircon_ps_0
_zircon_ps_0:
    stp x29, x30, [sp, #-64]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    stp x2, x3, [sp, #32]
    bl _zircon_anyobject_metadata
    mov x1, x0
    mov x0, #0
    bl _$sSaMa
    mov x9, x0
    ldp x0, x1, [sp, #16]
    ldp x2, x3, [sp, #32]
    mov x0, x9
    ldp x29, x30, [sp], #64
    b _$sSa034_makeUniqueAndReserveCapacityIfNotB0yyF

    .globl _zircon_ps_1
_zircon_ps_1:
    stp x29, x30, [sp, #-64]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    stp x2, x3, [sp, #32]
    bl _zircon_anyobject_metadata
    mov x1, x0
    mov x0, #0
    bl _$sSaMa
    mov x9, x0
    ldp x0, x1, [sp, #16]
    ldp x2, x3, [sp, #32]
    mov x2, x9
    str x1, [sp, #48]
    add x1, sp, #48
    bl _$sSa37_appendElementAssumeUniqueAndCapacity_03newB0ySi_xntF
    ldp x29, x30, [sp], #64
    ret

    .globl _zircon_ps_2
_zircon_ps_2:
    stp x29, x30, [sp, #-64]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    stp x2, x3, [sp, #32]
    bl _zircon_anyobject_metadata
    mov x9, x0
    ldp x0, x1, [sp, #16]
    ldp x2, x3, [sp, #32]
    mov x3, x9
    ldp x29, x30, [sp], #64
    b _$ss12_ArrayBufferV13_copyContents12initializings16IndexingIteratorVyAByxGG_SitSryxG_tF

    .globl _zircon_ps_3
_zircon_ps_3:
    stp x29, x30, [sp, #-64]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    stp x2, x3, [sp, #32]
    bl _zircon_anyobject_metadata
    mov x9, x0
    ldp x0, x1, [sp, #16]
    ldp x2, x3, [sp, #32]
    mov x2, x9
    ldp x29, x30, [sp], #64
    b _$ss12_ArrayBufferV19_getElementSlowPathyyXlSiF

    .globl _zircon_ps_4
_zircon_ps_4:
    stp x29, x30, [sp, #-64]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    stp x2, x3, [sp, #32]
    bl _zircon_anyobject_metadata
    mov x1, x0
    mov x0, #0
    bl _$ss15ContiguousArrayVMa
    mov x9, x0
    ldp x0, x1, [sp, #16]
    ldp x2, x3, [sp, #32]
    mov x0, x9
    ldp x29, x30, [sp], #64
    b _$ss15ContiguousArrayV034_makeUniqueAndReserveCapacityIfNotD0yyF

    .globl _zircon_ps_5
_zircon_ps_5:
    stp x29, x30, [sp, #-64]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    stp x2, x3, [sp, #32]
    bl _zircon_anyobject_metadata
    mov x1, x0
    mov x0, #0
    bl _$ss15ContiguousArrayVMa
    mov x9, x0
    ldp x0, x1, [sp, #16]
    ldp x2, x3, [sp, #32]
    mov x1, x9
    ldp x29, x30, [sp], #64
    b _$ss15ContiguousArrayV15reserveCapacityyySiF

    .globl _zircon_ps_6
_zircon_ps_6:
    stp x29, x30, [sp, #-64]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    stp x2, x3, [sp, #32]
    bl _zircon_anyobject_metadata
    mov x1, x0
    mov x0, #0
    bl _$ss15ContiguousArrayVMa
    mov x9, x0
    ldp x0, x1, [sp, #16]
    ldp x2, x3, [sp, #32]
    mov x1, x9
    ldp x29, x30, [sp], #64
    b _$ss15ContiguousArrayV36_reserveCapacityAssumingUniqueBuffer8oldCountySi_tF

    .globl _zircon_ps_7
_zircon_ps_7:
    stp x29, x30, [sp, #-64]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    stp x2, x3, [sp, #32]
    bl _zircon_anyobject_metadata
    mov x1, x0
    mov x0, #0
    bl _$ss15ContiguousArrayVMa
    mov x9, x0
    ldp x0, x1, [sp, #16]
    ldp x2, x3, [sp, #32]
    mov x2, x9
    str x1, [sp, #48]
    add x1, sp, #48
    bl _$ss15ContiguousArrayV37_appendElementAssumeUniqueAndCapacity_03newD0ySi_xntF
    ldp x29, x30, [sp], #64
    ret

