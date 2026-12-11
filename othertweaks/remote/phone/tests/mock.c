#include <arpa/inet.h>
#include <dns_sd.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
#include "../wire.h"

static uint8_t key[32];
static const char *cid = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
static uint8_t sk[32], mk[32], ck[32];
static uint32_t ep;

static int lsn(int port)
{
    int s = socket(AF_INET, SOCK_STREAM, 0), one = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons(port), .sin_addr.s_addr = htonl(INADDR_ANY)};
    if (bind(s, (struct sockaddr *)&a, sizeof a) || listen(s, 4)) exit(1);
    return s;
}

static void *ctl(void *arg)
{
    int fd = (int)(intptr_t)arg;
    uint8_t hd[ZR_HEADER], buf[ZR_CONTROL_MAX], np[32], nc[32];
    uint32_t len, last = 0;
    if (getf(fd, hd, buf, sizeof buf, &len) != ZR_HELLO || len != 64) goto out;
    int known = !memcmp(buf, cid, 32);
    memcpy(nc, buf + 32, 32);
    arc4random_buf(np, 32);
    uint8_t ack[33 + 11];
    ack[0] = known ? 0 : 1;
    memcpy(ack + 1, np, 32);
    memcpy(ack + 33, "Mock iPhone", 11);
    putf(fd, ZR_HELLO_ACK, 0, 0, ack, sizeof ack);
    if (!known) goto out;
    if (getf(fd, hd, buf, sizeof buf, &len) != ZR_AUTH || len != 32) goto out;
    const void *pa[] = {"zrc-auth-mac", nc, np, cid};
    size_t la[] = {12, 32, 32, 32};
    uint8_t want[32], proof[32];
    hm(key, pa, la, 4, want);
    if (memcmp(want, buf, 32)) { puts("mock: bad auth"); goto out; }
    const void *pb[] = {"zrc-auth-phone", nc, np};
    size_t lb[] = {14, 32, 32};
    hm(key, pb, lb, 3, proof);
    const void *pc[] = {"zrc-session", nc, np};
    size_t lc[] = {11, 32, 32};
    hm(key, pc, lc, 3, sk);
    hlab(sk, "zrc-enc-med", mk);
    hlab(sk, "zrc-enc-ctl", ck);
    static uint32_t n;
    ep = ++n;
    uint8_t ok[36];
    memcpy(ok, proof, 32);
    pd(ok + 32, ep);
    putf(fd, ZR_AUTH_OK, ep, 0, ok, 36);
    puts("mock: session up");
    fflush(stdout);
    for (;;) {
        int k = getf(fd, hd, buf, sizeof buf, &len);
        if (k < 0) break;
        uint32_t seq = gd(hd + 8);
        if (seq <= last || !tagok(sk, hd, buf, len)) { puts("mock: bad tag"); break; }
        last = seq;
        ctr(ck, ep, seq, ZR_DIR_CONTROL, buf, len - ZR_TAG);
        if (k == ZR_TOUCH) printf("mock: touch phase=%d id=%d x=%u y=%u\n", buf[0], buf[1], gw(buf + 2), gw(buf + 4));
        if (k == ZR_KEY) printf("mock: key usage=%u down=%d\n", gw(buf + 2), buf[4]);
        if (k == ZR_PING) {
            uint8_t pong[16 + 2] = {0};
            memcpy(pong, buf, 8);
            memcpy(pong + 16, "{}", 2);
            putf(fd, ZR_PONG, ep, 0, pong, sizeof pong);
        }
        fflush(stdout);
    }
    puts("mock: session ended");
out:
    fflush(stdout);
    close(fd);
    return NULL;
}

static void *med(void *arg)
{
    int fd = (int)(intptr_t)arg;
    uint8_t hd[ZR_HEADER], buf[64];
    uint32_t len;
    if (getf(fd, hd, buf, sizeof buf, &len) != ZR_MEDIA_OPEN) { close(fd); return NULL; }
    uint8_t eb[4], tag[32];
    pd(eb, gd(buf));
    const void *p[] = {"zrc-media", eb};
    size_t l[] = {9, 4};
    hm(sk, p, l, 2, tag);
    if (memcmp(tag, buf + 4, 32)) { puts("mock: bad media"); close(fd); return NULL; }
    puts("mock: media up");
    fflush(stdout);
    for (uint32_t s = 1; s < 4; s++) {
        uint8_t *d = calloc(1, 40 + ZR_TAG);
        ctr(mk, ep, s, ZR_DIR_MEDIA, d, 40);
        uint8_t h[ZR_HEADER];
        mkhd(h, ZR_VIDEO, ep, s, 40);
        tagof(sk, h, d, 40, d + 40);
        putf(fd, ZR_VIDEO, ep, s, d, 40 + ZR_TAG);
        free(d);
        usleep(200000);
    }
    sleep(30);
    close(fd);
    return NULL;
}

static void *acc(void *arg)
{
    int port = (int)(intptr_t)arg, s = lsn(port);
    for (;;) {
        int c = accept(s, NULL, NULL);
        pthread_t t;
        pthread_create(&t, NULL, port == ZR_PORT_CONTROL ? ctl : med, (void *)(intptr_t)c);
        pthread_detach(t);
    }
}

int main(void)
{
    memset(key, 0x11, 32);
    DNSServiceRef r;
    DNSServiceRegister(&r, 0, 0, "Mock iPhone", ZR_SERVICE, NULL, NULL, htons(ZR_PORT_CONTROL), 0, NULL, NULL, NULL);
    DNSServiceSetDispatchQueue(r, dispatch_get_global_queue(0, 0));
    pthread_t t;
    pthread_create(&t, NULL, acc, (void *)(intptr_t)ZR_PORT_MEDIA);
    acc((void *)(intptr_t)ZR_PORT_CONTROL);
}
