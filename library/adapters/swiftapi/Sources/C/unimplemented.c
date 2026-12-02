// Called by the generated stubs for APIs this library does not implement.
#include <os/log.h>
#include <stdio.h>
#include <stdlib.h>

__attribute__((noreturn, visibility("hidden")))
void zircon_swiftapi_unimplemented(const char *what) {
    os_log_fault(OS_LOG_DEFAULT, "ZIRCON: %{public}s is not available on this iOS version", what);
    fprintf(stderr, "ZIRCON: %s is not available on this iOS version\n", what);
    abort();
}
