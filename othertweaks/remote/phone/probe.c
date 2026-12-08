// zircon-rc-probe: phone side of the Zircon RC USB probe (protocol 1, probe subset).
//
// Listens on 127.0.0.1 only, so the Mac reaches it through usbmuxd and the network cannot. It
// answers HELLO with HELLO_ACK and does nothing else: no screen capture, no input, no state.
// It runs only while started by hand; nothing launches it at boot.
//
//   zircon-rc-probe [port]        default port 47100
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

enum { HEADER = 16, CONTROL_MAX = 64 * 1024 };
enum { HELLO = 1, HELLO_ACK = 2, ERROR = 3, RELEASE_ALL = 4 };
static const char ACK[] = "{\"proto\":1,\"role\":\"phone\",\"required\":[\"probe.hello\"],\"optional\":[]}";

static uint32_t be32(const uint8_t *p) { return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]; }
static void put32(uint8_t *p, uint32_t v) { p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = v; }

static int read_exact(int fd, uint8_t *buf, size_t n) {
    size_t got = 0;
    while (got < n) {
        ssize_t r = read(fd, buf + got, n - got);
        if (r == 0) return 0;
        if (r < 0) { if (errno == EINTR) continue; return -1; }
        got += (size_t)r;
    }
    return 1;
}

static int write_all(int fd, const uint8_t *buf, size_t n) {
    while (n) {
        ssize_t w = write(fd, buf, n);
        if (w < 0) { if (errno == EINTR) continue; return -1; }
        buf += w; n -= (size_t)w;
    }
    return 0;
}

static int send_frame(int fd, uint8_t kind, uint32_t epoch, uint32_t seq, const char *payload) {
    size_t len = strlen(payload);
    uint8_t h[HEADER] = {'Z', 'R', 1, kind};
    put32(h + 4, epoch); put32(h + 8, seq); put32(h + 12, (uint32_t)len);
    if (write_all(fd, h, HEADER) < 0) return -1;
    return write_all(fd, (const uint8_t *)payload, len);
}

// Serve one connection until it closes or sends something invalid.
static void serve(int fd) {
    static uint8_t payload[CONTROL_MAX];
    uint8_t h[HEADER];
    for (;;) {
        int r = read_exact(fd, h, HEADER);
        if (r <= 0) return;
        uint32_t epoch = be32(h + 4), seq = be32(h + 8), len = be32(h + 12);
        if (h[0] != 'Z' || h[1] != 'R') { fprintf(stderr, "probe: bad magic\n"); return; }
        if (h[2] != 1) { send_frame(fd, ERROR, epoch, seq, "{\"error\":\"unsupported protocol version\"}"); return; }
        if (len > CONTROL_MAX) { send_frame(fd, ERROR, epoch, seq, "{\"error\":\"frame too large\"}"); return; }
        if (len && read_exact(fd, payload, len) <= 0) return;
        switch (h[3]) {
        case HELLO:
            if (send_frame(fd, HELLO_ACK, epoch, seq, ACK) < 0) return;
            fprintf(stderr, "probe: hello answered (epoch %u)\n", epoch);
            break;
        case RELEASE_ALL:  // the probe never holds input, so there is nothing to release
            break;
        default:
            send_frame(fd, ERROR, epoch, seq, "{\"error\":\"unsupported frame kind\"}");
            return;
        }
    }
}

int main(int argc, char **argv) {
    long port = argc > 1 ? strtol(argv[1], NULL, 10) : 47100;
    if (port <= 0 || port > 65535) { fprintf(stderr, "usage: %s [port]\n", argv[0]); return 2; }
    signal(SIGPIPE, SIG_IGN);
    int s = socket(AF_INET, SOCK_STREAM, 0);
    if (s < 0) { perror("socket"); return 1; }
    int one = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    struct sockaddr_in a = {0};
    a.sin_len = sizeof a; a.sin_family = AF_INET; a.sin_port = htons((uint16_t)port);
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(s, (struct sockaddr *)&a, sizeof a) < 0) { perror("bind"); return 1; }
    if (listen(s, 1) < 0) { perror("listen"); return 1; }
    fprintf(stderr, "probe: listening on 127.0.0.1:%ld\n", port);
    for (;;) {
        int c = accept(s, NULL, NULL);
        if (c < 0) { if (errno == EINTR) continue; perror("accept"); return 1; }
        struct timeval tv = {30, 0};  // drop a silent peer instead of holding the only slot
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
        serve(c);
        close(c);
    }
}
