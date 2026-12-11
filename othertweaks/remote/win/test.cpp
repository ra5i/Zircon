#include "core.h"
#include <cstdio>
#include <cstring>
#include <cstdlib>
using namespace zr;

static void hex(const char *s, uint8_t *o, int n)
{
    for (int i = 0; i < n; i++) {
        unsigned v;
        sscanf(s + 2 * i, "%2x", &v);
        o[i] = (uint8_t)v;
    }
}

int main(int c, char **v)
{
    init();
    uint8_t k[32], p[32];
    for (int i = 0; i < 32; i++) k[i] = (uint8_t)i, p[i] = (uint8_t)(i * 3);
    Ctr t(k);
    t.run(7, 9, 2, p, 32);
    uint8_t w[32];
    hex("5073b2f873d2d405331479b9db832022f8b285a2a6ab6f22b5a7fba89b236565", w, 32);
    printf("ctr %s\n", memcmp(p, w, 32) ? "FAIL" : "ok");
    if (memcmp(p, w, 32)) return 1;
    if (c < 2) return 0;
    if (c == 2 && !strcmp(v[1], "pair")) {
        Ident n = Ident::make();
        try {
            auto d = Mux::devs();
            printf("code %s\n", code(n).c_str());
            fflush(stdout);
            pair(d.at(0).id, n);
            puts("paired");
        } catch (Bad &e) {
            printf("bad %s\n", e.msg.c_str());
        }
        return 0;
    }
    FILE *f = fopen(v[1], "rb");
    Ident me;
    char id[33] = {0};
    if (!f || fread(id, 1, 32, f) != 32 || fread(me.key, 1, 32, f) != 32) return 2;
    fclose(f);
    me.id = id;
    try {
        Via via{true, 0, ""};
        if (c > 2 && strcmp(v[2], "usb")) via = {false, 0, v[2]};
        else {
            auto d = Mux::devs();
            printf("usb devices %zu\n", d.size());
            if (d.empty()) return 3;
            via.dev = d[0].id;
        }
        auto s = Sess::open(via, me);
        std::atomic<int> nv{0}, ns{0}, nk{0};
        std::atomic<size_t> nb{0};
        FILE *o = c > 4 ? fopen(v[4], "wb") : nullptr;
        std::atomic<bool> asked{false}, hv{true};
        std::vector<Buf> sets;
        Cbs cb;
        cb.fmt = [&](const Fmt_ &m) {
            hv = m.hevc;
            sets = m.sets;
            printf("format %dx%d %s %zu sets\n", m.w, m.h, m.hevc ? "hevc" : "h264", m.sets.size());
        };
        cb.vid = [&](const uint8_t *p, size_t n, bool key) {
            nv++;
            nk += key;
            nb += n;
            if (!o || hv) return;
            const uint8_t sc[4] = {0, 0, 0, 1};
            if (key) for (auto &x : sets) fwrite(sc, 1, 4, o), fwrite(x.data(), 1, x.size(), o);
            for (size_t i = 0; i + 4 <= n;) {
                size_t l = size_t(p[i]) << 24 | p[i + 1] << 16 | p[i + 2] << 8 | p[i + 3];
                if (i + 4 + l > n) break;
                fwrite(sc, 1, 4, o);
                fwrite(p + i + 4, 1, l, o);
                i += 4 + l;
            }
        };
        cb.snd = [&](const uint8_t *, size_t n) { ns += (int)n; };
        int mode = c > 5 ? atoi(v[5]) : 1;
        auto sp = s.get();
        cb.pong = [&, sp](double r, const std::string &js) {
            printf("rtt %.1f v=%d k=%d kB=%zu snd=%d %s\n", r, nv.exchange(0), nk.load(), nb.exchange(0) / 1024, ns.exchange(0), js.c_str());
            if (!asked.exchange(true)) sp->send(Mode, num(js, "rev") >= 4 ? Buf{1, 1, (uint8_t)mode} : Buf{1, 1});
        };
        cb.end = [](const std::string &e, bool h) { printf("end %s %d\n", e.c_str(), h); };
        s->go(cb);
        std::this_thread::sleep_for(std::chrono::seconds(c > 3 ? atoi(v[3]) : 5));
        if (getenv("HOME_KEY")) {
            s->key(0x0C, 0x40, true);
            s->key(0x0C, 0x40, false);
            std::this_thread::sleep_for(std::chrono::seconds(2));
        }
        for (int i = 6; i + 1 < c; i += 2) {
            double x = atof(v[i]), y = atof(v[i + 1]);
            s->tap(Down, 0, x, y, now());
            std::this_thread::sleep_for(std::chrono::milliseconds(80));
            s->tap(Up, 0, x, y, now());
            std::this_thread::sleep_for(std::chrono::milliseconds(700));
        }
        s->stop("bye");
        std::this_thread::sleep_for(std::chrono::milliseconds(1800));
        if (o) fclose(o);
    } catch (Bad &e) {
        printf("bad %s\n", e.msg.c_str());
        return 4;
    }
}
