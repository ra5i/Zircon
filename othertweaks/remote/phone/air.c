#include <net/if.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <unistd.h>
#include "air.h"

static const char *const ifs[] = {"awdl0", "llw0"};
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static bool low;

static int flag(const char *nm, int set)
{
    struct ifreq r;
    memset(&r, 0, sizeof r);
    strlcpy(r.ifr_name, nm, sizeof r.ifr_name);
    int s = socket(AF_INET, SOCK_DGRAM, 0);
    if (s < 0) return -1;
    int up = -1;
    if (!ioctl(s, SIOCGIFFLAGS, &r)) {
        up = (r.ifr_flags & IFF_UP) != 0;
        if (set >= 0 && set != up) {
            if (set) r.ifr_flags |= IFF_UP;
            else r.ifr_flags &= ~IFF_UP;
            if (ioctl(s, SIOCSIFFLAGS, &r)) perror("zircon-rcd: awdl");
        }
    }
    close(s);
    return up;
}

void airup(void)
{
    for (int i = 0; i < 2; i++) flag(ifs[i], 1);
}

void airset(bool quiet)
{
    pthread_mutex_lock(&lock);
    if (quiet && !low) {
        for (int i = 0; i < 2; i++) flag(ifs[i], 0);
        low = true;
    } else if (!quiet && low) {
        low = false;
        airup();
    }
    pthread_mutex_unlock(&lock);
}

void airchk(void)
{
    pthread_mutex_lock(&lock);
    if (low)
        for (int i = 0; i < 2; i++) flag(ifs[i], 0);
    pthread_mutex_unlock(&lock);
}
