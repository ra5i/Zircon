// Four generic pre-specializations <AnyObject> whose generic originals the
// iOS 16 libswiftCore does not export (see swiftruntime for the other eight).
// They are defined with the exact symbol names, as concrete (Element ==
// AnyObject) methods, which lower like the pre-specializations: formal
// arguments, then self in the context register.
//
// _ArrayBuffer<AnyObject> and _ContiguousArrayBuffer<AnyObject> are one
// reference word, the same representation as [AnyObject] and
// ContiguousArray<AnyObject>, whose public API is used here.

// Standard-library growth rule (_growArrayCapacity).
@inline(__always)
func zrGrownCapacity(old: Int, minimum: Int, growForAppend: Bool) -> Int {
    if growForAppend { return old < minimum ? Swift.max(minimum, 2 * old) : old }
    return minimum
}

extension Array where Element == AnyObject {
    // Array._createNewBuffer(bufferIsUnique:minimumCapacity:growForAppend:):
    // replace the buffer with a new unique one of at least the grown capacity.
    @_silgen_name("$sSa16_createNewBuffer14bufferIsUnique15minimumCapacity13growForAppendySb_SiSbtFyXl_Ts5")
    public mutating func _zrCreateNewBuffer(bufferIsUnique: Bool, minimumCapacity: Int, growForAppend: Bool) {
        let cap = Swift.max(count, zrGrownCapacity(old: capacity, minimum: minimumCapacity, growForAppend: growForAppend))
        var copy = [AnyObject]()
        copy.reserveCapacity(cap)
        copy.append(contentsOf: self)
        self = copy
    }

    // _ArrayBuffer._consumeAndCreateNew(...) -> _ArrayBuffer (same representation).
    @_silgen_name("$ss12_ArrayBufferV20_consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtFyXl_Ts5")
    public __consuming func _zrArrayBufferConsumeAndCreateNew(bufferIsUnique: Bool, minimumCapacity: Int, growForAppend: Bool) -> [AnyObject] {
        let cap = Swift.max(count, zrGrownCapacity(old: capacity, minimum: minimumCapacity, growForAppend: growForAppend))
        var copy = [AnyObject]()
        copy.reserveCapacity(cap)
        copy.append(contentsOf: self)
        return copy
    }
}

extension ContiguousArray where Element == AnyObject {
    // _ContiguousArrayBuffer._consumeAndCreateNew(...) -> _ContiguousArrayBuffer.
    @_silgen_name("$ss22_ContiguousArrayBufferV20_consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtFyXl_Ts5")
    public __consuming func _zrContiguousBufferConsumeAndCreateNew(bufferIsUnique: Bool, minimumCapacity: Int, growForAppend: Bool) -> ContiguousArray<AnyObject> {
        let cap = Swift.max(count, zrGrownCapacity(old: capacity, minimum: minimumCapacity, growForAppend: growForAppend))
        var copy = ContiguousArray<AnyObject>()
        copy.reserveCapacity(cap)
        copy.append(contentsOf: self)
        return copy
    }

    // ContiguousArray._endMutation(): only the debug-only COW checker acts on it.
    @_silgen_name("$ss15ContiguousArrayV12_endMutationyyFyXl_Ts5")
    public mutating func _zrEndMutation() {}
}
