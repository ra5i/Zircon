#include "core.h"
#include <chrono>
#include <cstdlib>
#include <cstring>

#ifdef _WIN32
#include <windows.h>
#include <bcrypt.h>
#include <iphlpapi.h>
#define ERR WSAGetLastError()
#define AGAIN WSAEWOULDBLOCK
#define NOSIG 0
#else
#include <CommonCrypto/CommonCrypto.h>
#include <arpa/inet.h>
#include <cerrno>
#include <fcntl.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#define ERR errno
#define AGAIN EINPROGRESS
#define NOSIG 0
#endif

namespace zr {

const char *nopair = "nopair";

static void p4(uint8_t *p, uint32_t v) { for (int i = 0; i < 4; i++) p[i] = uint8_t(v >> (24 - 8 * i)); }
static uint32_t g4(const uint8_t *p) { return uint32_t(p[0]) << 24 | p[1] << 16 | p[2] << 8 | p[3]; }
static uint16_t g2(const uint8_t *p) { return uint16_t(p[0] << 8 | p[1]); }

double now()
{
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

#ifdef _WIN32
static BCRYPT_ALG_HANDLE aes, hsh;

void init()
{
    WSADATA d;
    WSAStartup(MAKEWORD(2, 2), &d);
    BCryptOpenAlgorithmProvider(&aes, BCRYPT_AES_ALGORITHM, nullptr, 0);
    BCryptSetProperty(aes, BCRYPT_CHAINING_MODE, (PUCHAR)BCRYPT_CHAIN_MODE_ECB, sizeof BCRYPT_CHAIN_MODE_ECB, 0);
    BCryptOpenAlgorithmProvider(&hsh, BCRYPT_SHA256_ALGORITHM, nullptr, BCRYPT_ALG_HANDLE_HMAC_FLAG);
}

void rnd(uint8_t *p, size_t n)
{
    if (BCryptGenRandom(nullptr, p, (ULONG)n, BCRYPT_USE_SYSTEM_PREFERRED_RNG)) abort();
}

void hmac(const uint8_t *k, size_t kn, const std::vector<std::pair<const void *, size_t>> &parts, uint8_t out[32])
{
    BCRYPT_HASH_HANDLE h;
    if (BCryptCreateHash(hsh, &h, nullptr, 0, (PUCHAR)k, (ULONG)kn, 0)) abort();
    for (auto &p : parts) BCryptHashData(h, (PUCHAR)p.first, (ULONG)p.second, 0);
    BCryptFinishHash(h, out, 32, 0);
    BCryptDestroyHash(h);
}

Ctr::Ctr(const uint8_t k[32])
{
    memcpy(key, k, 32);
    if (BCryptGenerateSymmetricKey(aes, (BCRYPT_KEY_HANDLE *)&h, nullptr, 0, key, 32, 0)) abort();
}

Ctr::~Ctr() { BCryptDestroyKey((BCRYPT_KEY_HANDLE)h); }

static void ecb(void *h, const uint8_t *in, uint8_t *out, size_t n)
{
    ULONG got = 0;
    if (BCryptEncrypt((BCRYPT_KEY_HANDLE)h, (PUCHAR)in, (ULONG)n, nullptr, nullptr, 0, out, (ULONG)n, &got, 0) || got != n) abort();
}
#else
void init() {}
void rnd(uint8_t *p, size_t n) { arc4random_buf(p, n); }

void hmac(const uint8_t *k, size_t kn, const std::vector<std::pair<const void *, size_t>> &parts, uint8_t out[32])
{
    CCHmacContext c;
    CCHmacInit(&c, kCCHmacAlgSHA256, k, kn);
    for (auto &p : parts) CCHmacUpdate(&c, p.first, p.second);
    CCHmacFinal(&c, out);
}

Ctr::Ctr(const uint8_t k[32])
{
    memcpy(key, k, 32);
    CCCryptorCreate(kCCEncrypt, kCCAlgorithmAES, kCCOptionECBMode, key, 32, nullptr, (CCCryptorRef *)&h);
}

Ctr::~Ctr() { CCCryptorRelease((CCCryptorRef)h); }

static void ecb(void *h, const uint8_t *in, uint8_t *out, size_t n)
{
    size_t got = 0;
    CCCryptorUpdate((CCCryptorRef)h, in, n, out, n, &got);
}
#endif

void Ctr::run(uint32_t ep, uint32_t seq, uint8_t dir, uint8_t *p, size_t n)
{
    const size_t B = 4096;
    uint8_t in[B] = {0}, ks[B];
    uint64_t c = 0;
    for (size_t o = 0; o < n; o += B) {
        size_t k = n - o < B ? n - o : B, blk = (k + 15) / 16;
        for (size_t i = 0; i < blk; i++, c++) {
            uint8_t *b = in + i * 16;
            p4(b, ep);
            p4(b + 4, seq);
            b[8] = dir;
            for (int j = 0; j < 7; j++) b[15 - j] = uint8_t(c >> (8 * j));
        }
        ecb(h, in, ks, blk * 16);
        for (size_t i = 0; i < k; i++) p[o + i] ^= ks[i];
    }
}

Ident Ident::make()
{
    Ident m;
    uint8_t r[16];
    rnd(r, 16);
    rnd(m.key, 32);
    for (int i = 0; i < 16; i++) {
        m.id += "0123456789abcdef"[r[i] >> 4];
        m.id += "0123456789abcdef"[r[i] & 15];
    }
    return m;
}

void shut(Fd f)
{
#ifdef _WIN32
    shutdown(f, SD_BOTH);
#else
    shutdown(f, SHUT_RDWR);
#endif
}

void done(Fd f)
{
    if (f == NOFD) return;
#ifdef _WIN32
    closesocket(f);
#else
    close(f);
#endif
}

void put(Fd f, const void *p, size_t n)
{
    const char *c = (const char *)p;
    while (n) {
        auto k = ::send(f, c, (int)(n > 1 << 20 ? 1 << 20 : n), NOSIG);
        if (k <= 0) throw Bad{"The connection was lost"};
        c += k;
        n -= (size_t)k;
    }
}

void get(Fd f, void *p, size_t n)
{
    char *c = (char *)p;
    while (n) {
        auto k = ::recv(f, c, (int)(n > 1 << 20 ? 1 << 20 : n), 0);
        if (k <= 0) throw Bad{"The connection was lost"};
        c += k;
        n -= (size_t)k;
    }
}

void wait(Fd f, int ms)
{
#ifdef _WIN32
    DWORD v = (DWORD)ms;
    setsockopt(f, SOL_SOCKET, SO_RCVTIMEO, (const char *)&v, sizeof v);
    v = 4000;
    setsockopt(f, SOL_SOCKET, SO_SNDTIMEO, (const char *)&v, sizeof v);
#else
    timeval v = {ms / 1000, (ms % 1000) * 1000};
    setsockopt(f, SOL_SOCKET, SO_RCVTIMEO, &v, sizeof v);
    v = {4, 0};
    setsockopt(f, SOL_SOCKET, SO_SNDTIMEO, &v, sizeof v);
#endif
}

static void flag(Fd f, bool nb)
{
#ifdef _WIN32
    u_long v = nb;
    ioctlsocket(f, FIONBIO, &v);
#else
    int v = fcntl(f, F_GETFL);
    fcntl(f, F_SETFL, nb ? v | O_NONBLOCK : v & ~O_NONBLOCK);
#endif
}

Fd Net::open(const std::string &host, int port, int ms)
{
    sockaddr_in a = {};
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t)port);
    if (inet_pton(AF_INET, host.c_str(), &a.sin_addr) != 1) throw Bad{"That is not an address like 192.168.1.20."};
    Fd f = socket(AF_INET, SOCK_STREAM, 0);
    if (f == NOFD) throw Bad{"Can't open a network connection"};
    int one = 1;
#ifndef _WIN32
    setsockopt(f, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
#endif
    flag(f, true);
    if (connect(f, (sockaddr *)&a, sizeof a)) {
        if (ERR != AGAIN) {
            done(f);
            throw Bad{"Can't reach the iPhone. Check that both are on the same Wi-Fi."};
        }
        fd_set w, e;
        FD_ZERO(&w);
        FD_ZERO(&e);
        FD_SET(f, &w);
        FD_SET(f, &e);
        timeval t = {ms / 1000, (ms % 1000) * 1000};
        int n = select((int)f + 1, nullptr, &w, &e, &t);
        int err = 0;
        socklen_t l = sizeof err;
        getsockopt(f, SOL_SOCKET, SO_ERROR, (char *)&err, &l);
        if (n <= 0 || err) {
            done(f);
#ifdef _WIN32
            bool no = err == WSAECONNREFUSED;
#else
            bool no = err == ECONNREFUSED;
#endif
            if (no) throw Bad{"The iPhone is not hosting. Tap Host in Zircon RC on the iPhone."};
            throw Bad{"Can't reach the iPhone. Check that Host is on and both are on the same Wi-Fi."};
        }
    }
    flag(f, false);
    setsockopt(f, IPPROTO_TCP, TCP_NODELAY, (const char *)&one, sizeof one);
    return f;
}

std::string Net::text(uint32_t ip)
{
    return std::to_string(ip >> 24) + "." + std::to_string(ip >> 16 & 255) + "." + std::to_string(ip >> 8 & 255) + "." + std::to_string(ip & 255);
}

std::vector<std::pair<uint32_t, uint32_t>> Net::mine()
{
    std::vector<std::pair<uint32_t, uint32_t>> out;
#ifdef _WIN32
    ULONG n = 64 * 1024;
    Buf b(n);
    auto *p = (IP_ADAPTER_ADDRESSES *)b.data();
    ULONG fl = GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER;
    ULONG r = GetAdaptersAddresses(AF_INET, fl, nullptr, p, &n);
    if (r == ERROR_BUFFER_OVERFLOW) {
        b.resize(n);
        p = (IP_ADAPTER_ADDRESSES *)b.data();
        r = GetAdaptersAddresses(AF_INET, fl, nullptr, p, &n);
    }
    if (r) return out;
    for (; p; p = p->Next) {
        if (p->OperStatus != IfOperStatusUp || p->IfType == IF_TYPE_SOFTWARE_LOOPBACK || p->IfType == IF_TYPE_TUNNEL) continue;
        for (auto *u = p->FirstUnicastAddress; u; u = u->Next) {
            uint32_t ip = ntohl(((sockaddr_in *)u->Address.lpSockaddr)->sin_addr.s_addr);
            if (ip >> 16 == 0xA9FE || !u->OnLinkPrefixLength) continue;
            out.push_back({ip, 0xFFFFFFFFu << (32 - u->OnLinkPrefixLength)});
        }
    }
#else
    ifaddrs *all, *p;
    if (getifaddrs(&all)) return out;
    for (p = all; p; p = p->ifa_next) {
        if (!p->ifa_addr || p->ifa_addr->sa_family != AF_INET || strncmp(p->ifa_name, "en", 2)) continue;
        uint32_t ip = ntohl(((sockaddr_in *)p->ifa_addr)->sin_addr.s_addr);
        if (ip >> 16 != 0xA9FE) out.push_back({ip, ntohl(((sockaddr_in *)p->ifa_netmask)->sin_addr.s_addr)});
    }
    freeifaddrs(all);
#endif
    return out;
}

Fd Mux::open()
{
#ifdef _WIN32
    const char *e = getenv("ZRC_MUX");
    try {
        return Net::open(e ? e : "127.0.0.1", 27015, 1500);
    } catch (Bad &) {
        throw Bad{"nomux"};
    }
#else
    Fd f = socket(AF_UNIX, SOCK_STREAM, 0);
    sockaddr_un a = {};
    a.sun_family = AF_UNIX;
    strcpy(a.sun_path, "/var/run/usbmuxd");
    int one = 1;
    setsockopt(f, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
    if (connect(f, (sockaddr *)&a, sizeof a)) {
        done(f);
        throw Bad{"nomux"};
    }
    return f;
#endif
}

static std::string ask(Fd f, const std::string &in)
{
    std::string m = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\"><dict>"
                    "<key>ClientVersionString</key><string>zircon-rc</string><key>ProgName</key><string>Zircon RC</string>" + in + "</dict></plist>\n";
    uint32_t h[4] = {uint32_t(16 + m.size()), 1, 8, 1};
    put(f, h, 16);
    put(f, m.data(), m.size());
    get(f, h, 16);
    if (h[0] < 16 || h[0] > 1 << 20) throw Bad{"Unexpected reply from the Apple USB service"};
    std::string r(h[0] - 16, 0);
    get(f, &r[0], r.size());
    return r;
}

static std::string val(const std::string &d, const char *k)
{
    auto i = d.find(std::string("<key>") + k + "</key>");
    if (i == std::string::npos) return "";
    i = d.find('>', d.find('<', i + strlen(k) + 11));
    if (i == std::string::npos) return "";
    return d.substr(i + 1, d.find('<', i) - i - 1);
}

std::vector<Dev> Mux::devs()
{
    Fd f = open();
    wait(f, 4000);
    std::string r;
    try {
        r = ask(f, "<key>MessageType</key><string>ListDevices</string>");
    } catch (...) {
        done(f);
        throw;
    }
    done(f);
    std::vector<Dev> out;
    size_t i = 0;
    const std::string t = "<key>MessageType</key>";
    while ((i = r.find("<key>DeviceID</key>", i)) != std::string::npos) {
        size_t a = r.rfind("<dict>", i), b = r.find(t, i);
        a = r.rfind("<dict>", i);
        if (b == std::string::npos) b = r.size();
        std::string d = r.substr(a == std::string::npos ? i : a, b - (a == std::string::npos ? i : a));
        if (val(d, "ConnectionType") == "USB") {
            int id = atoi(val(d, "DeviceID").c_str());
            bool dup = false;
            for (auto &x : out) dup |= x.id == id;
            if (!dup) out.push_back({id, val(d, "SerialNumber")});
        }
        i = b;
    }
    return out;
}

Fd Mux::join(int dev, int port)
{
    Fd f = open();
    wait(f, 5000);
    std::string r;
    try {
        r = ask(f, "<key>MessageType</key><string>Connect</string><key>DeviceID</key><integer>" + std::to_string(dev) +
                       "</integer><key>PortNumber</key><integer>" + std::to_string(htons((uint16_t)port)) + "</integer>");
    } catch (...) {
        done(f);
        throw;
    }
    std::string n = val(r, "Number");
    if (n != "0") {
        done(f);
        if (n == "3") throw Bad{"Zircon RC is not answering on the iPhone. Is it installed?"};
        if (n == "2") throw Bad{"The iPhone was disconnected"};
        throw Bad{"The Apple USB service refused the connection"};
    }
    return f;
}

Fd reach(const Via &v, int port) { return v.usb ? Mux::join(v.dev, port) : Net::open(v.host, port); }

static void head(uint8_t h[16], int kind, uint32_t ep, uint32_t seq, uint32_t n)
{
    h[0] = 'Z';
    h[1] = 'R';
    h[2] = 2;
    h[3] = (uint8_t)kind;
    p4(h + 4, ep);
    p4(h + 8, seq);
    p4(h + 12, n);
}

Buf frame(int kind, const Buf &body)
{
    Buf b(16 + body.size());
    head(b.data(), kind, 0, 0, (uint32_t)body.size());
    if (!body.empty()) memcpy(&b[16], body.data(), body.size());
    return b;
}

Frame read(Fd f, uint32_t max)
{
    uint8_t h[16];
    get(f, h, 16);
    uint32_t n = g4(h + 12);
    if (h[0] != 'Z' || h[1] != 'R' || h[2] != 2 || n > max) throw Bad{"The iPhone runs a different Zircon RC version"};
    Frame r{h[3], g4(h + 4), g4(h + 8), Buf(n)};
    if (n) get(f, r.body.data(), n);
    return r;
}

static bool same(const uint8_t *a, const uint8_t *b, size_t n)
{
    uint8_t x = 0;
    while (n--) x |= *a++ ^ *b++;
    return !x;
}

std::string probe(const std::string &host, int ms)
{
    Fd f = NOFD;
    try {
        f = Net::open(host, cport, ms);
        wait(f, 2000);
        Buf b(64, 0);
        memset(b.data(), '0', 32);
        Buf m = frame(Hello, b);
        put(f, m.data(), m.size());
        Frame r = read(f, cmax);
        done(f);
        if (r.kind != Ack || r.body.size() < 33) return "";
        std::string n((char *)&r.body[0] + 33, r.body.size() - 33);
        return n.empty() ? "iPhone" : n;
    } catch (Bad &) {
        done(f);
        return "";
    }
}

std::string code(const Ident &me)
{
    uint8_t h[32];
    hmac(me.key, 32, {{"zrc-pair", 8}, {me.id.data(), 32}}, h);
    char b[8];
    snprintf(b, sizeof b, "%06u", g4(h) % 1000000);
    return b;
}

void pair(int dev, const Ident &me)
{
    Fd f = Mux::join(dev, cport);
    try {
        wait(f, 60000);
        Buf b(me.id.begin(), me.id.end());
        b.insert(b.end(), me.key, me.key + 32);
        Buf m = frame(Pair, b);
        put(f, m.data(), m.size());
        Frame r = read(f, cmax);
        done(f);
        f = NOFD;
        int st = r.kind == Paired && !r.body.empty() ? r.body[0] : 9;
        if (st == 1) throw Bad{"Pairing was not allowed on the iPhone."};
        if (st == 2) throw Bad{"The iPhone is busy pairing. Try again in a moment."};
        if (st == 4) throw Bad{"No one answered on the iPhone. Unlock it and try again."};
        if (st) throw Bad{"The iPhone could not save the pairing."};
    } catch (Bad &e) {
        if (f != NOFD) {
            done(f);
            throw Bad{"Update Zircon RC on the iPhone, then try again."};
        }
        throw;
    }
}

void Finder::run(std::function<void(Peer)> hit, std::function<void()> end)
{
    auto me = shared_from_this();
    std::thread([me, hit, end] {
        auto all = std::make_shared<std::vector<uint32_t>>();
        std::set<uint32_t> seen;
        for (auto &n : Net::mine()) {
            uint32_t m = n.second < 0xFFFFFC00u ? 0xFFFFFF00u : n.second, base = n.first & m, top = base | ~m;
            for (uint32_t h = base + 1; h < top; h++)
                if (h != n.first && seen.insert(h).second) all->push_back(h);
        }
        std::atomic<size_t> at{0};
        std::vector<std::thread> ts;
        for (int i = 0; i < 64; i++)
            ts.emplace_back([&] {
                size_t k;
                while (!me->over && (k = at++) < all->size()) {
                    std::string h = Net::text((*all)[k]);
                    Fd f;
                    try {
                        f = Net::open(h, cport, 700);
                    } catch (Bad &) {
                        continue;
                    }
                    done(f);
                    std::string n = probe(h, 1500);
                    if (!n.empty() && !me->over) hit({n, h});
                }
            });
        for (auto &t : ts) t.join();
        if (!me->over) end();
    }).detach();
}

std::shared_ptr<Sess> Sess::open(const Via &v, const Ident &me)
{
    auto s = std::shared_ptr<Sess>(new Sess);
    s->wifi = !v.usb;
    s->ctl = reach(v, cport);
    wait(s->ctl, 8000);
    uint8_t nc[32], mac[32];
    rnd(nc, 32);
    Buf b(me.id.begin(), me.id.end());
    b.insert(b.end(), nc, nc + 32);
    Buf m = frame(Hello, b);
    put(s->ctl, m.data(), m.size());
    Frame a = read(s->ctl, cmax);
    if (a.kind != Ack || a.body.size() < 33) throw Bad{"The iPhone runs a different Zircon RC version"};
    if (a.body[0]) throw Bad{nopair};
    const uint8_t *np = &a.body[1];
    s->name.assign((char *)a.body.data() + 33, a.body.size() - 33);
    hmac(me.key, 32, {{"zrc-auth-mac", 12}, {nc, 32}, {np, 32}, {me.id.data(), 32}}, mac);
    m = frame(Auth, Buf(mac, mac + 32));
    put(s->ctl, m.data(), m.size());
    Frame o = read(s->ctl, cmax);
    hmac(me.key, 32, {{"zrc-auth-phone", 14}, {nc, 32}, {np, 32}}, mac);
    if (o.kind != Ok || o.body.size() != 36 || !same(mac, o.body.data(), 32)) throw Bad{"The iPhone rejected this PC's pairing"};
    s->ep = g4(&o.body[32]);
    hmac(me.key, 32, {{"zrc-session", 11}, {nc, 32}, {np, 32}}, s->sk);
    hmac(s->sk, 32, {{"zrc-enc-ctl", 11}}, s->ck);
    hmac(s->sk, 32, {{"zrc-enc-med", 11}}, s->mk);
    s->cc.reset(new Ctr(s->ck));
    s->mc.reset(new Ctr(s->mk));
    s->med = reach(v, mport);
    wait(s->med, 0);
    int big = 4 << 20;
    setsockopt(s->med, SOL_SOCKET, SO_RCVBUF, (const char *)&big, sizeof big);
    Buf e(36);
    p4(e.data(), s->ep);
    hmac(s->sk, 32, {{"zrc-media", 9}, {e.data(), 4}}, &e[4]);
    m = frame(Open, e);
    put(s->med, m.data(), m.size());
    wait(s->ctl, 6000);
    return s;
}

Sess::~Sess()
{
    done(ctl);
    done(med);
}

void Sess::go(Cbs c)
{
    cb = std::move(c);
    auto me = shared_from_this();
    std::thread([me] { me->oloop(); }).detach();
    std::thread([me] { me->cloop(); }).detach();
    std::thread([me] {
#ifdef _WIN32
        SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST);
#endif
        me->mloop();
    }).detach();
    std::thread([me] {
        while (!me->over) {
            uint64_t t = (uint64_t)(now() * 1e6);
            Buf b(8);
            p4(b.data(), uint32_t(t >> 32));
            p4(&b[4], uint32_t(t));
            me->send(Ping, b);
            for (int i = 0; i < 10 && !me->over; i++) std::this_thread::sleep_for(std::chrono::milliseconds(100));
        }
    }).detach();
}

void Sess::send(int kind, Buf body)
{
    {
        std::lock_guard<std::mutex> g(lk);
        if (over) return;
        q.emplace_back(kind, std::move(body));
    }
    cv.notify_one();
}

void Sess::oloop()
{
    for (;;) {
        std::unique_lock<std::mutex> g(lk);
        cv.wait(g, [&] { return over || !q.empty(); });
        if (over) return;
        auto it = std::move(q.front());
        q.pop_front();
        g.unlock();
        uint32_t s = ++seq, n = (uint32_t)it.second.size();
        Buf b(16 + n + 16);
        head(b.data(), it.first, ep, s, n);
        if (n) {
            memcpy(&b[16], it.second.data(), n);
            cc->run(ep, s, 1, &b[16], n);
        }
        uint8_t t[32];
        hmac(sk, 32, {{b.data(), 16 + n}}, t);
        memcpy(&b[16 + n], t, 16);
        p4(&b[12], n + 16);
        try {
            put(ctl, b.data(), b.size());
        } catch (Bad &) {
            stop("The connection to the iPhone was lost");
            return;
        }
    }
}

void Sess::tap(int ph, int id, double x, double y, double at)
{
    auto u = [](double v) { return (uint16_t)((v < 0 ? 0 : v > 1 ? 1 : v) * 65535 + 0.5); };
    uint16_t a = u(x), b = u(y);
    Buf d = {(uint8_t)ph, (uint8_t)id, uint8_t(a >> 8), uint8_t(a), uint8_t(b >> 8), uint8_t(b), 0, 0, 0, 0};
    p4(&d[6], (uint32_t)(uint64_t)(at * 1e6));
    send(Tap, d);
}

void Sess::key(int page, int use, bool down)
{
    send(Kbd, {uint8_t(page >> 8), uint8_t(page), uint8_t(use >> 8), uint8_t(use), uint8_t(down)});
}

void Sess::stop(const std::string &why, bool held)
{
    {
        std::lock_guard<std::mutex> g(lk);
        if (over.exchange(true)) return;
    }
    cv.notify_all();
    shut(ctl);
    shut(med);
    if (cb.end) cb.end(why, held);
}

void Sess::cloop()
{
    try {
        while (!over) {
            Frame f = read(ctl, cmax);
            if (f.kind == Pong && f.body.size() >= 16) {
                uint64_t t = (uint64_t)g4(&f.body[0]) << 32 | g4(&f.body[4]);
                if (cb.pong) cb.pong(now() * 1000 - t / 1000.0, std::string((char *)&f.body[0] + 16, f.body.size() - 16));
            } else if (f.kind == Err) {
                std::string w((char *)f.body.data(), f.body.size());
                if (w == "stop") stop("Control was stopped on the iPhone", true);
                else if (w == "taken") stop("Another computer took over", true);
                else if (w == "off") stop("Hosting was turned off on the iPhone", true);
                else stop("The iPhone ended the session");
                return;
            }
        }
    } catch (Bad &) {
        stop("The iPhone ended the session");
    }
}

void Sess::mloop()
{
    uint32_t last = 0;
    try {
        while (!over) {
            Frame f = read(med, mmax);
            if (f.kind == Err) {
                stop("The iPhone refused the video stream");
                return;
            }
            if (f.kind != Fmt && f.kind != Vid && f.kind != Snd) continue;
            size_t n = f.body.size();
            uint8_t h[16], t[32];
            bool ok = f.ep == ep && f.seq > last && n >= 16;
            if (ok) {
                n -= 16;
                head(h, f.kind, f.ep, f.seq, (uint32_t)n);
                hmac(sk, 32, {{h, 16}, {f.body.data(), n}}, t);
                ok = same(t, &f.body[n], 16);
            }
            if (!ok) {
                stop("The video stream failed its check");
                return;
            }
            last = f.seq;
            uint8_t *p = f.body.data();
            mc->run(ep, f.seq, 2, p, n);
            if (f.kind == Snd) {
                if (cb.snd) cb.snd(p, n);
            } else if (f.kind == Fmt) {
                if (n < 6) continue;
                Fmt_ m{g2(p), g2(p + 2), p[4] == 1, {}};
                size_t o = 6;
                bool good = true;
                for (int i = 0; i < p[5] && good; i++) {
                    good = o + 2 <= n && o + 2 + g2(p + o) <= n;
                    if (!good) break;
                    size_t l = g2(p + o);
                    m.sets.emplace_back(p + o + 2, p + o + 2 + l);
                    o += 2 + l;
                }
                if (good && cb.fmt) cb.fmt(m);
            } else if (n > 16 && cb.vid) {
                cb.vid(p + 16, n - 16, p[0] == 1);
            }
        }
    } catch (Bad &) {
        if (!over) std::this_thread::sleep_for(std::chrono::milliseconds(1500));
        stop("The video stream stopped");
    }
}

double num(const std::string &js, const char *k)
{
    auto i = js.find(std::string("\"") + k + "\":");
    return i == std::string::npos ? 0 : atof(js.c_str() + i + strlen(k) + 3);
}
}
