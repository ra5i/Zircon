// swift_coroFrameAlloc (Swift 6.2: frames of yield-once coroutines, i.e. _read/_modify accessors
// compiled with the newer coroutine ABI). The Swift runtime allocates typed memory with
// malloc_type_malloc on iOS 17 and later and falls back to plain malloc below that
// (stdlib/public/runtime/Heap.cpp), so on iOS 16 this is exactly what it does. Frames are freed by
// the caller with free().
#include <stdlib.h>

__attribute__((visibility("default")))
void *zircon_coroFrameAlloc(size_t size, unsigned long long typeId) {
    (void)typeId;
    return malloc(size ? size : 1);
}
