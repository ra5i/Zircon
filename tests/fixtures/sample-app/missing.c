// Sample 1.3: strongly imports os_sync_wait_on_address (libSystem, iOS 17.4), which iOS 16 lacks and no Zircon
// framework provides. The universal engine must refuse the app rather than make the import weak by default.
#include <os/os_sync_wait_on_address.h>
#include <stdint.h>

int main(void) {
    uint64_t word = 1;
    return os_sync_wait_on_address(&word, 0, sizeof word, OS_SYNC_WAIT_ON_ADDRESS_NONE) < 0;
}
