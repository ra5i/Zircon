// ZirconLibcxxCompat — provides std::__libcpp_verbose_abort(const char*, ...)
// (libc++ from LLVM 15, first shipped in iOS 16.3) for older iOS releases.
// Semantics match libc++: format the message to stderr, then abort().
// The libc++ header itself falls back to a plain abort on systems without it.
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>

__attribute__((visibility("default"), noreturn, format(printf, 1, 2)))
void zircon_libcpp_verbose_abort(const char *format, ...) __asm__("__ZNSt3__122__libcpp_verbose_abortEPKcz");

void zircon_libcpp_verbose_abort(const char *format, ...) {
    va_list ap;
    va_start(ap, format);
    vfprintf(stderr, format, ap);
    va_end(ap);
    fputc('\n', stderr);
    abort();
}
