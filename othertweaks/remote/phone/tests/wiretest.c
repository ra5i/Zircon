#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "../wire.h"

static void hex(const char *s, uint8_t *out)
{
    for (; s[0] && s[1]; s += 2, out++) {
        unsigned v;
        sscanf(s, "%2x", &v);
        *out = (uint8_t)v;
    }
}

int main(void)
{
    uint8_t key[32], iv[16], buf[16], want[16];
    hex("603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4", key);
    hex("f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff", iv);
    hex("6bc1bee22e409f96e93d7e117393172a", buf);
    hex("601ec313775789a5b7a7f504bbf3d228", want);
    ctrraw(key, iv, buf, 16);
    assert(!memcmp(buf, want, 16));

    uint8_t a[100], b[100];
    for (int i = 0; i < 100; i++) a[i] = b[i] = (uint8_t)i;
    ctr(key, 7, 9, ZR_DIR_MEDIA, a, 100);
    assert(memcmp(a, b, 100));
    ctr(key, 7, 9, ZR_DIR_MEDIA, a, 100);
    assert(!memcmp(a, b, 100));
    ctr(key, 7, 9, ZR_DIR_MEDIA, a, 100);
    ctr(key, 7, 10, ZR_DIR_MEDIA, b, 100);
    assert(memcmp(a, b, 100));

    uint8_t hd[ZR_HEADER], msg[40];
    memset(msg, 5, 24);
    mkhd(hd, ZR_TOUCH, 3, 4, 40);
    tagof(key, hd, msg, 24, msg + 24);
    assert(tagok(key, hd, msg, 40));
    msg[2] ^= 1;
    assert(!tagok(key, hd, msg, 40));

    assert(gd(hd + 12) == 40 && hd[2] == ZR_VERSION);
    puts("wire ok");
    return 0;
}
