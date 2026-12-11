#include <CommonCrypto/CommonCryptor.h>
#include <CommonCrypto/CommonHMAC.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <sys/uio.h>
#include <unistd.h>
#include "wire.h"

void pw(uint8_t *p, uint16_t v) { p[0] = v >> 8; p[1] = (uint8_t)v; }
void pd(uint8_t *p, uint32_t v) { p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = (uint8_t)v; }
void pq(uint8_t *p, uint64_t v) { pd(p, v >> 32); pd(p + 4, (uint32_t)v); }
uint16_t gw(const uint8_t *p) { return (uint16_t)(p[0] << 8 | p[1]); }
uint32_t gd(const uint8_t *p) { return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]; }

int rdn(int fd, void *p, size_t n)
{
    uint8_t *b = p;
    while (n) {
        ssize_t r = read(fd, b, n);
        if (r < 0 && errno == EINTR) continue;
        if (r <= 0) return -1;
        b += r;
        n -= (size_t)r;
    }
    return 0;
}

void hm(const uint8_t *key, const void *parts[], const size_t lens[], int n, uint8_t out[32])
{
    CCHmacContext c;
    CCHmacInit(&c, kCCHmacAlgSHA256, key, 32);
    for (int i = 0; i < n; i++) CCHmacUpdate(&c, parts[i], lens[i]);
    CCHmacFinal(&c, out);
}

void hlab(const uint8_t *key, const char *label, uint8_t out[32])
{
    const void *p[] = {label};
    size_t l[] = {strlen(label)};
    hm(key, p, l, 1, out);
}

void mkhd(uint8_t h[ZR_HEADER], uint8_t kind, uint32_t ep, uint32_t seq, uint32_t len)
{
    h[0] = 'Z';
    h[1] = 'R';
    h[2] = ZR_VERSION;
    h[3] = kind;
    pd(h + 4, ep);
    pd(h + 8, seq);
    pd(h + 12, len);
}

int putf(int fd, uint8_t kind, uint32_t ep, uint32_t seq, const void *body, uint32_t len)
{
    uint8_t h[ZR_HEADER];
    mkhd(h, kind, ep, seq, len);
    struct iovec v[2] = {{h, ZR_HEADER}, {(void *)body, len}};
    size_t left = ZR_HEADER + len;
    while (left) {
        int at = v[0].iov_len ? 0 : 1;
        ssize_t w = writev(fd, v + at, at || !len ? 1 : 2);
        if (w < 0 && errno == EINTR) continue;
        if (w <= 0) return -1;
        left -= (size_t)w;
        for (int i = 0; i < 2 && w; i++) {
            size_t take = (size_t)w < v[i].iov_len ? (size_t)w : v[i].iov_len;
            v[i].iov_base = (uint8_t *)v[i].iov_base + take;
            v[i].iov_len -= take;
            w -= (ssize_t)take;
        }
    }
    return 0;
}

int getf(int fd, uint8_t hd[ZR_HEADER], uint8_t *buf, uint32_t cap, uint32_t *len)
{
    if (rdn(fd, hd, ZR_HEADER)) return -1;
    if (hd[0] != 'Z' || hd[1] != 'R' || hd[2] != ZR_VERSION) return -1;
    *len = gd(hd + 12);
    if (*len > cap) return -1;
    if (*len && rdn(fd, buf, *len)) return -1;
    return hd[3];
}

void ctrraw(const uint8_t key[32], const uint8_t iv[16], uint8_t *buf, size_t n)
{
    if (!n) return;
    CCCryptorRef c;
    if (CCCryptorCreateWithMode(kCCEncrypt, kCCModeCTR, kCCAlgorithmAES, ccNoPadding, iv, key, 32, NULL, 0, 0,
                                kCCModeOptionCTR_BE, &c)) abort();
    size_t moved = 0;
    CCCryptorUpdate(c, buf, n, buf, n, &moved);
    CCCryptorRelease(c);
}

void ctr(const uint8_t key[32], uint32_t ep, uint32_t seq, uint8_t dir, uint8_t *buf, size_t n)
{
    uint8_t iv[16] = {0};
    pd(iv, ep);
    pd(iv + 4, seq);
    iv[8] = dir;
    ctrraw(key, iv, buf, n);
}

void tagof(const uint8_t key[32], const uint8_t hd[ZR_HEADER], const uint8_t *body, uint32_t len, uint8_t out[ZR_TAG])
{
    uint8_t h[ZR_HEADER], full[32];
    memcpy(h, hd, ZR_HEADER);
    pd(h + 12, len);
    const void *p[] = {h, body};
    size_t l[] = {ZR_HEADER, len};
    hm(key, p, l, 2, full);
    memcpy(out, full, ZR_TAG);
}

bool tagok(const uint8_t key[32], const uint8_t hd[ZR_HEADER], const uint8_t *buf, uint32_t len)
{
    if (len < ZR_TAG) return false;
    uint8_t t[ZR_TAG];
    tagof(key, hd, buf, len - ZR_TAG, t);
    return timingsafe_bcmp(t, buf + len - ZR_TAG, ZR_TAG) == 0;
}
