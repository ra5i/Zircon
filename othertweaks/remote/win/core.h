#pragma once
#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <functional>
#include <memory>
#include <mutex>
#include <set>
#include <string>
#include <thread>
#include <vector>

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
typedef SOCKET Fd;
#define NOFD INVALID_SOCKET
#else
typedef int Fd;
#define NOFD (-1)
#endif

typedef std::vector<uint8_t> Buf;

namespace zr {

enum Kind { Hello = 1, Ack, Err, Rel, Auth, Ok, Ping, Pong, Pair, Paired, Open = 16, Fmt, Vid, Key, Mode, Snd, Idle, Tap = 32, Kbd };
enum Phase { Down, Move, Up, Cancel };
const int cport = 47101, mport = 47102;
const uint32_t cmax = 64 * 1024, mmax = 8 * 1024 * 1024;

struct Bad { std::string msg; };

void init();
void rnd(uint8_t *p, size_t n);
void hmac(const uint8_t *k, size_t kn, const std::vector<std::pair<const void *, size_t>> &parts, uint8_t out[32]);

struct Ctr {
    uint8_t key[32];
    void *h = nullptr;
    explicit Ctr(const uint8_t k[32]);
    ~Ctr();
    void run(uint32_t ep, uint32_t seq, uint8_t dir, uint8_t *p, size_t n);
};

struct Ident {
    std::string id;
    uint8_t key[32];
    static Ident make();
};

struct Dev { int id; std::string serial; };
struct Peer { std::string name, host; };
struct Via { bool usb; int dev; std::string host; };

struct Mux {
    static Fd open();
    static std::vector<Dev> devs();
    static Fd join(int dev, int port);
};

struct Net {
    static Fd open(const std::string &host, int port, int ms = 5000);
    static std::vector<std::pair<uint32_t, uint32_t>> mine();
    static std::string text(uint32_t ip);
};

Fd reach(const Via &v, int port);
void shut(Fd f);
void done(Fd f);
void put(Fd f, const void *p, size_t n);
void get(Fd f, void *p, size_t n);
void wait(Fd f, int ms);
Buf frame(int kind, const Buf &body);
double now();

struct Frame { int kind; uint32_t ep, seq; Buf body; };
Frame read(Fd f, uint32_t max);

std::string probe(const std::string &host, int ms);
std::string code(const Ident &me);
void pair(int dev, const Ident &me);

class Finder : public std::enable_shared_from_this<Finder> {
public:
    void run(std::function<void(Peer)> hit, std::function<void()> end);
    void halt() { over = true; }
    std::atomic<bool> over{false};
};

struct Fmt_ { int w, h; bool hevc; std::vector<Buf> sets; };

struct Cbs {
    std::function<void(const Fmt_ &)> fmt;
    std::function<void(const uint8_t *, size_t, bool)> vid;
    std::function<void(const uint8_t *, size_t)> snd;
    std::function<void(double, const std::string &)> pong;
    std::function<void(const std::string &, bool)> end;
};

class Sess : public std::enable_shared_from_this<Sess> {
public:
    static std::shared_ptr<Sess> open(const Via &v, const Ident &me);
    ~Sess();
    void go(Cbs c);
    void send(int kind, Buf body = {});
    void tap(int ph, int id, double x, double y, double at);
    void key(int page, int use, bool down);
    void stop(const std::string &why = "", bool held = false);
    std::string name;
    bool wifi = false;

private:
    void cloop();
    void mloop();
    void oloop();
    Fd ctl = NOFD, med = NOFD;
    uint32_t ep = 0, seq = 0;
    uint8_t sk[32], ck[32], mk[32];
    std::unique_ptr<Ctr> cc, mc;
    std::atomic<bool> over{false};
    std::mutex lk;
    std::condition_variable cv;
    std::deque<std::pair<int, Buf>> q;
    Cbs cb;
};

double num(const std::string &js, const char *k);
extern const char *nopair;
}
