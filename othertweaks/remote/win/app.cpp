#include <set>
#include "gfx.h"
#include "snd.h"
#include <windowsx.h>
#include <commctrl.h>
#include <dpapi.h>
#include <dwmapi.h>
#include <shellapi.h>
#include <shlobj.h>
#include <timeapi.h>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>

using namespace zr;

static const UINT WTASK = WM_APP + 1, WPIC = WM_APP + 2;
static const float BAR = 40;

struct Pal { uint32_t top, seg, sel, fg, dim, card, lift, line, field; };
static const Pal night = {0x202426, 0x2E3234, 0x53585B, 0xF2F2F2, 0xA0A4A6, 0x232323, 0x3A3A3A, 0x2A2E30, 0x2E2E2E};
static const Pal day = {0xF4F4F4, 0xE4E5E6, 0xFFFFFF, 0x1C1C1E, 0x66696B, 0xF4F4F4, 0xDADADC, 0xDCDCDC, 0xFFFFFF};
static const uint32_t BLUE = 0x0A84FF;
static Pal pal = night;
#define FG pal.fg
#define DIM pal.dim
#define LIFT pal.lift

enum St { Look, Nodev, Nomux, Nopair, Pairing, Join, Wait, Off, Live, Fail, Show };
enum Id { None, IClose, IMin, IMax, IMir, IUsb, IWifi, ISpk, IApps, IHome, ITyp, IInfo, IGear, IWasd, IFlip, IMain, IFind, IField, IGo, IPeer = 100 };

struct Hit { D2D1_RECT_F r; int id; };

static std::wstring W(const std::string &s)
{
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0);
    std::wstring w(n, 0);
    MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), &w[0], n);
    return w;
}

static std::string U(const std::wstring &s)
{
    int n = WideCharToMultiByte(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0, nullptr, nullptr);
    std::string u(n, 0);
    WideCharToMultiByte(CP_UTF8, 0, s.data(), (int)s.size(), &u[0], n, nullptr, nullptr);
    return u;
}

static std::wstring fstr(const wchar_t *f, ...)
{
    wchar_t b[256];
    va_list a;
    va_start(a, f);
    _vsnwprintf(b, 255, f, a);
    va_end(a);
    b[255] = 0;
    return b;
}

struct Store {
    std::wstring dir, ini;

    void up()
    {
        PWSTR p = nullptr;
        if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &p))) dir = std::wstring(p) + L"\\Zircon RC";
        CoTaskMemFree(p);
        CreateDirectoryW(dir.c_str(), nullptr);
        ini = dir + L"\\settings.ini";
    }

    std::wstring get(const wchar_t *k, const wchar_t *d = L"")
    {
        wchar_t b[512];
        GetPrivateProfileStringW(L"rc", k, d, b, 512, ini.c_str());
        return b;
    }

    void set(const wchar_t *k, const std::wstring &v) { WritePrivateProfileStringW(L"rc", k, v.c_str(), ini.c_str()); }

    bool load(Ident &me)
    {
        HANDLE f = CreateFileW((dir + L"\\pair").c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
        if (f == INVALID_HANDLE_VALUE) return false;
        BYTE b[4096];
        DWORD n = 0;
        ReadFile(f, b, sizeof b, &n, nullptr);
        CloseHandle(f);
        DATA_BLOB in = {n, b}, out = {};
        if (!CryptUnprotectData(&in, nullptr, nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out)) return false;
        bool ok = out.cbData == 64;
        if (ok) {
            me.id.assign((char *)out.pbData, 32);
            memcpy(me.key, out.pbData + 32, 32);
        }
        SecureZeroMemory(out.pbData, out.cbData);
        LocalFree(out.pbData);
        return ok;
    }

    bool save(const Ident &me)
    {
        BYTE b[64];
        memcpy(b, me.id.data(), 32);
        memcpy(b + 32, me.key, 32);
        DATA_BLOB in = {64, b}, out = {};
        bool ok = CryptProtectData(&in, L"Zircon RC", nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out);
        SecureZeroMemory(b, sizeof b);
        if (!ok) return false;
        HANDLE f = CreateFileW((dir + L"\\pair").c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, 0, nullptr);
        DWORD n = 0;
        ok = f != INVALID_HANDLE_VALUE && WriteFile(f, out.pbData, out.cbData, &n, nullptr) && n == out.cbData;
        if (f != INVALID_HANDLE_VALUE) CloseHandle(f);
        LocalFree(out.pbData);
        return ok;
    }
};

struct App {
    HWND wnd = nullptr, tip = nullptr;
    Gfx gfx;
    Audio snd;
    Store cfg;
    float k = 1;
    int cw = 0, ch = 0;
    bool usb = true, act_ = true;
    int tab = 1;
    St st = Look;
    std::string msg;
    std::shared_ptr<Sess> ses;
    Ident me;
    bool own = false, work = false, busy = false, sought = false, old = false;
    int gen = 0, tries = 0, dev = 0;
    std::atomic<int> sid{0};
    std::shared_ptr<Finder> fin;
    std::vector<Peer> list;
    std::string host, addr, auth;
    bool mute = false, info = false, track = false;
    std::wstring out;
    Buf told;
    std::vector<Hit> hits;
    int hot = 0, foc = 0, down = 0;
    bool keyed = false, dirty = false;
    double ang = 0;
    int vw = 1064, vh = 2304, sw = 0, sh = 0;
    std::mutex pk;
    std::shared_ptr<Pic> next, cur;
    bool posted = false;
    std::atomic<int> nf{0}, nerr{0}, nkey{0};
    std::atomic<size_t> nb{0};
    std::atomic<double> lastf{0}, dms{0};
    double rtt = 0, fps = 0, mbps = 0, mark = 0, rate = 0;
    int ms = 0, cuts = 0;
    double loud = 0;
    bool sok = false;
    bool held = false, scr = false;
    double mx = 0, my = 0, ax = 0, ay = 0, bx = 0, by = 0, px = 0, py = 0, wt = 0;
    struct Pt { double t, x, y; };
    std::vector<Pt> hist;
    std::thread tail;
    std::wstring log;
    std::string want;
    double t0 = 0, tt = 0, ox = 0, oy = 0;
    float selx = -1;
    bool typing = false, more = false, wasd = true, flip = false, gear = false;
    std::set<WPARAM> navd;

    void post(std::function<void()> f)
    {
        auto *p = new std::function<void()>(std::move(f));
        if (!PostMessageW(wnd, WTASK, 0, (LPARAM)p)) delete p;
    }

    void bg(std::function<void()> f) { std::thread(std::move(f)).detach(); }

    void redo()
    {
        if (!dirty) {
            dirty = true;
            InvalidateRect(wnd, nullptr, FALSE);
        }
    }

    void set(St s, const std::string &m = "")
    {
        if (s == st && m == msg) return;
        bool was = st == Live;
        if (s != st) t0 = now();
        st = s;
        msg = m;
        if (was != (st == Live)) {
            tips();
            SetThreadExecutionState(st == Live ? ES_CONTINUOUS | ES_DISPLAY_REQUIRED : ES_CONTINUOUS);
        }
        redo();
    }

    void close()
    {
        auto s = ses;
        ses = nullptr;
        sid++;
        if (tail.joinable()) tail.join();
        held = scr = false;
        snd.stop();
        if (s) s->stop("bye");
        gfx.wipe();
        std::lock_guard<std::mutex> g(pk);
        next = cur = nullptr;
    }

    void pick(int n)
    {
        if (n == tab || st == Pairing) return;
        t0 = now();
        gen++;
        work = busy = sought = false;
        if (fin) fin->halt();
        fin = nullptr;
        list.clear();
        tries = 0;
        host.clear();
        tab = n;
        usb = n == 1;
        foc = 0;
        cfg.set(L"tab", n == 1 ? L"usb" : n == 2 ? L"wifi" : L"mirror");
        close();
        set(n == 1 ? Look : n == 2 ? Wait : Show);
        redo();
    }

    void fail(const std::string &m, bool halt = false)
    {
        if (m == nopair) {
            tries = 0;
            set(Nopair, st == Nopair ? msg : "");
        } else if (m == "nomux") {
            set(Nomux);
        } else if (halt) {
            tries = 0;
            set(Off, m);
        } else {
            set(Fail, m);
        }
    }

    void step()
    {
        if (ses || work || st == Pairing) return;
        if (st == Off || st == Show) return;
        if (usb) scan();
        else if (st == Fail && tries > 0 && !host.empty()) {
            tries--;
            link(host);
        }
    }

    void scan()
    {
        work = true;
        int g = gen;
        bool has = own;
        Ident id = me;
        bg([=] {
            std::string e;
            int d = 0;
            std::shared_ptr<Sess> s;
            try {
                auto v = Mux::devs();
                if (!v.empty()) {
                    d = v[0].id;
                    if (!has) e = nopair;
                    else s = Sess::open({true, d, ""}, id);
                }
            } catch (Bad &b) {
                e = b.msg;
            }
            post([=] {
                if (g != gen) {
                    if (s) s->stop("bye");
                    return;
                }
                work = false;
                dev = d;
                if (s) live(s);
                else if (!e.empty()) fail(e);
                else set(Nodev);
            });
        });
    }

    void link(const std::string &h)
    {
        if (!own) {
            fail(nopair);
            return;
        }
        if (fin) fin->halt();
        fin = nullptr;
        busy = false;
        host = h;
        work = true;
        set(Join);
        int g = gen;
        Ident id = me;
        bg([=] {
            std::string e;
            std::shared_ptr<Sess> s;
            try {
                s = Sess::open({false, 0, h}, id);
            } catch (Bad &b) {
                e = b.msg;
            }
            post([=] {
                if (g != gen) {
                    if (s) s->stop("bye");
                    return;
                }
                work = false;
                if (s) {
                    tries = 5;
                    cfg.set(L"host", W(h));
                    live(s);
                } else {
                    fail(e);
                }
            });
        });
    }

    void seek()
    {
        if (tab != 2 || busy || work || ses) return;
        if (fin) fin->halt();
        list.clear();
        busy = true;
        sought = false;
        tries = 0;
        set(Wait);
        redo();
        fin = std::make_shared<Finder>();
        auto f = fin;
        f->run([this, f](Peer p) { post([=] {
            if (fin != f) return;
            for (auto &q : list) if (q.host == p.host) return;
            list.push_back(p);
            redo();
        }); }, [this, f] { post([=] {
            if (fin != f) return;
            busy = false;
            sought = true;
            redo();
        }); });
    }

    void pair()
    {
        if (!dev || st == Pairing) return;
        Ident id = own ? me : Ident::make();
        auth = code(id);
        gen++;
        work = false;
        set(Pairing);
        int g = gen, d = dev;
        bg([=] {
            std::string e;
            try {
                zr::pair(d, id);
            } catch (Bad &b) {
                e = b.msg;
            }
            post([=] {
                if (g != gen) return;
                if (e.empty() && cfg.save(id)) {
                    me = id;
                    own = true;
                    set(Join);
                    step();
                } else {
                    set(Nopair, e.empty() ? "Windows could not save the pairing." : e);
                }
            });
        });
    }

    void live(std::shared_ptr<Sess> s)
    {
        ses = s;
        int id = ++sid;
        told.clear();
        nf = 0;
        nb = 0;
        nerr = 0;
        nkey = 0;
        lastf = now();
        old = false;
        struct Ctx {
            Dec dec;
            std::atomic<bool> ok{false};
            bool com = false, need = true, hv = false;
        };
        auto c = std::make_shared<Ctx>();
        Sess *p = s.get();
        Cbs cb;
        cb.fmt = [this, c, id](const Fmt_ &f) {
            if (!c->com) {
                CoInitializeEx(nullptr, COINIT_MULTITHREADED);
                c->com = true;
            }
            c->hv = f.hevc;
            if (f.hevc) return;
            if (!c->dec.open(f)) {
                nerr++;
                post([this, id] {
                    if (sid != id) return;
                    close();
                    fail("Windows could not start its video decoder. On Windows N, install the Media Feature Pack.", true);
                });
            }
        };
        cb.vid = [this, c, p, id](const uint8_t *d, size_t n, bool key) {
            nb += n;
            if (c->hv) return;
            if (key) {
                nkey++;
                c->need = false;
            }
            if (c->need) return;
            double t = now();
            bool ok = c->dec.feed(d, n, key, [this, id](std::shared_ptr<Pic> q) {
                nf++;
                lastf = now();
                bool go = false;
                {
                    std::lock_guard<std::mutex> g(pk);
                    if (sid != id) return;
                    next = q;
                    go = !posted;
                    posted = true;
                }
                if (go) PostMessageW(wnd, WPIC, 0, 0);
            });
            dms = dms * 0.95 + (now() - t) * 50;
            if (!ok) {
                nerr++;
                c->need = true;
                p->send(Key);
            }
        };
        cb.snd = [this](const uint8_t *d, size_t n) { snd.feed(d, n); };
        cb.pong = [this, id](double r, const std::string &js) {
            int rev = (int)num(js, "rev");
            double br = num(js, "rate");
            post([=] {
                if (sid != id) return;
                rtt = r;
                rate = br / 1e6;
                if (rev < 4) {
                    close();
                    fail("Update Zircon RC on the iPhone to 0.3.0 or newer. Windows needs it for video.", true);
                } else {
                    ask();
                }
            });
        };
        cb.end = [this, id](const std::string &e, bool h) {
            post([=] {
                if (sid != id) return;
                close();
                fail(e, h);
                if (!usb && st == Fail) step();
            });
        };
        sound();
        set(Live);
        s->go(cb);
    }

    void ask()
    {
        if (!ses) return;
        Buf m = {(uint8_t)(ses->wifi ? 1 : 0), (uint8_t)(mute ? 0 : 1), 1};
        if (m == told) return;
        told = m;
        ses->send(Mode, m);
    }

    void sound()
    {
        if (ses && !mute) snd.play(out, ses->wifi);
        else snd.stop();
        redo();
    }

    void speak()
    {
        auto v = Audio::all();
        HMENU m = CreatePopupMenu();
        AppendMenuW(m, MF_STRING | (out.empty() && !mute ? MF_CHECKED : 0), 1, L"System Default");
        AppendMenuW(m, MF_SEPARATOR, 0, nullptr);
        for (size_t i = 0; i < v.size(); i++) AppendMenuW(m, MF_STRING | (v[i].id == out && !mute ? MF_CHECKED : 0), 10 + i, v[i].name.c_str());
        AppendMenuW(m, MF_SEPARATOR, 0, nullptr);
        AppendMenuW(m, MF_STRING | (mute ? MF_CHECKED : 0), 2, L"Mute");
        POINT p = {0, 0};
        for (auto &h : hits) if (h.id == ISpk) p = {(LONG)(h.r.left * k), (LONG)(h.r.bottom * k)};
        ClientToScreen(wnd, &p);
        int r = TrackPopupMenu(m, TPM_RETURNCMD | TPM_LEFTALIGN, p.x, p.y, 0, wnd, nullptr);
        DestroyMenu(m);
        if (!r) return;
        if (r == 2) mute = !mute;
        else {
            mute = false;
            out = r == 1 ? L"" : v[r - 10].id;
            cfg.set(L"out", out);
        }
        cfg.set(L"mute", mute ? L"1" : L"0");
        sound();
        ask();
    }

    void menu(int n)
    {
        if (!ses) return;
        auto s = ses;
        bg([=] {
            for (int i = 0; i < n; i++) {
                if (i) Sleep(120);
                s->key(0x0C, 0x40, true);
                s->key(0x0C, 0x40, false);
            }
        });
    }

    void act(int id)
    {
        if (id >= IPeer) {
            size_t i = id - IPeer;
            if (i < list.size()) {
                tries = 2;
                link(list[i].host);
            }
            return;
        }
        switch (id) {
        case IClose: PostMessageW(wnd, WM_CLOSE, 0, 0); break;
        case IMin: ShowWindow(wnd, SW_MINIMIZE); break;
        case IMax: ShowWindow(wnd, IsZoomed(wnd) ? SW_RESTORE : SW_MAXIMIZE); break;
        case IMir: pick(0); break;
        case IUsb: pick(1); break;
        case IWifi: pick(2); break;
        case ISpk: speak(); break;
        case ITyp:
            typing = !typing;
            tt = now();
            break;
        case IApps: menu(2); break;
        case IHome: menu(1); break;
        case IInfo: info = !info, gear = false; break;
        case IGear: gear = !gear, info = false; break;
        case IWasd: wasd = !wasd; cfg.set(L"wasd", wasd ? L"1" : L"0"); break;
        case IFlip: flip = !flip; cfg.set(L"flip", flip ? L"1" : L"0"); break;
        case IFind: seek(); break;
        case IField: foc = IField; break;
        case IGo:
            if (!addr.empty() && !work && !ses) {
                tries = 2;
                link(addr);
            }
            break;
        case IMain:
            if (st == Nopair) {
                if (usb) pair();
                else pick(1);
            } else if (st == Nomux) {
                ShellExecuteW(wnd, L"open", L"ms-windows-store://pdp/?ProductId=9NP83LWLPZ9K", nullptr, nullptr, SW_SHOWNORMAL);
            } else if (st == Show) {
                pick(2);
            } else if (st == Off) {
                set(usb ? Look : Wait);
            }
            break;
        }
        redo();
    }

    RECT area() const
    {
        int t = (int)(BAR * k), h = ch - t;
        if (cw < 1 || h < 1) return {0, t, 1, t + 1};
        double z = std::min((double)cw / vw, (double)h / vh);
        int w = (int)(vw * z + .5), g = (int)(vh * z + .5);
        int x = (cw - w) / 2, y = t + (h - g) / 2;
        return {x, y, x + w, y + g};
    }

    bool norm(int x, int y, double &u, double &v, bool clamp = false) const
    {
        RECT r = area();
        u = (double)(x - r.left) / (r.right - r.left);
        v = (double)(y - r.top) / (r.bottom - r.top);
        if (clamp) {
            u = std::clamp(u, 0.0, 1.0);
            v = std::clamp(v, 0.0, 1.0);
        }
        return u >= 0 && u <= 1 && v >= 0 && v <= 1;
    }

    void note(double x, double y)
    {
        double t = now();
        hist.push_back({t, x, y});
        while (!hist.empty() && t - hist[0].t > 0.08) hist.erase(hist.begin());
    }

    void fling(int id, double x, double y, double gain, double least)
    {
        double t = now(), dx = 0, dy = 0;
        if (hist.size() > 1) {
            Pt a = hist.front(), b = hist.back();
            if (b.t - a.t > 0.004 && t - b.t < 0.06) {
                dx = (b.x - a.x) / (b.t - a.t);
                dy = (b.y - a.y) / (b.t - a.t);
            }
        }
        hist.clear();
        auto s = ses;
        if (!s) return;
        if (id == 0) {
            double mx_ = x - ox, my_ = y - oy, d = hypot(mx_, my_), sp = hypot(dx, dy);
            if (d > 0.12 && sp > 0.25 && sp < 1.4 && (dx * mx_ + dy * my_) / (sp * d) > 0.5) {
                dx = mx_ / d * 1.4;
                dy = my_ / d * 1.4;
            }
        }
        if (hypot(dx, dy) <= least) {
            s->tap(Up, id, x, y, t);
            return;
        }
        if (tail.joinable()) tail.join();
        tail = std::thread([=] {
            double u = x, v = y;
            for (int i = 0; i < 3; i++) {
                Sleep(8);
                u = std::clamp(u + dx * gain * 0.008, 0.0, 1.0);
                v = std::clamp(v + dy * gain * 0.008, 0.0, 1.0);
                s->tap(Move, id, u, v, now());
            }
            s->tap(Up, id, u, v, now());
        });
    }

    void swipe(double d)
    {
        auto s = ses;
        if (!s) return;
        if (tail.joinable()) tail.join();
        tail = std::thread([=] {
            double a = 0.5 - d * 0.3, b = 0.5 + d * 0.3;
            s->tap(Down, 1, a, 0.55, now());
            for (int i = 1; i <= 9; i++) {
                Sleep(8);
                double q = i / 9.0, e = q * (2 - q);
                s->tap(Move, 1, a + (b - a) * e, 0.55, now());
            }
            s->tap(Up, 1, b, 0.55, now());
        });
    }

    void lift()
    {
        KillTimer(wnd, 3);
        if (!scr) return;
        scr = false;
        px = py = 0;
        if (ses) ses->tap(Up, 1, ax, ay, now());
    }

    void wheel(int x, int y, double dx, double dy)
    {
        if (!ses || held) return;
        double u, v;
        if (!scr) {
            if (!norm(x, y, u, v)) return;
            if (tail.joinable()) tail.join();
            ax = bx = std::clamp(u, 0.12, 0.88);
            ay = by = std::clamp(v, 0.12, 0.88);
            scr = true;
            px = py = 0;
            ses->tap(Down, 1, ax, ay, now());
            SetTimer(wnd, 3, 10, nullptr);
        }
        RECT r = area();
        px += dx * k / (r.right - r.left);
        py += dy * k / (r.bottom - r.top);
        wt = now();
    }

    void roll()
    {
        if (!scr || !ses) {
            lift();
            return;
        }
        double dx = px * 0.34, dy = py * 0.34;
        if (fabs(px) < 0.0008 && fabs(py) < 0.0008) {
            dx = px;
            dy = py;
            if (now() - wt > 0.09) {
                lift();
                return;
            }
        }
        if (dx == 0 && dy == 0) return;
        dx = std::clamp(dx, -0.25, 0.25);
        dy = std::clamp(dy, -0.25, 0.25);
        px -= dx;
        py -= dy;
        double nx = ax + dx, ny = ay + dy;
        if (nx < 0.03 || nx > 0.97 || ny < 0.03 || ny > 0.97) {
            ses->tap(Up, 1, ax, ay, now());
            ax = bx;
            ay = by;
            ses->tap(Down, 1, ax, ay, now());
            nx = ax + dx;
            ny = ay + dy;
        }
        ax = std::clamp(nx, 0.03, 0.97);
        ay = std::clamp(ny, 0.03, 0.97);
        ses->tap(Move, 1, ax, ay, now());
    }

    int at(int x, int y) const
    {
        float u = x / k, v = y / k;
        for (auto &h : hits) if (u >= h.r.left && u < h.r.right && v >= h.r.top && v < h.r.bottom) return h.id;
        return 0;
    }

    void mdown(int x, int y)
    {
        SetFocus(wnd);
        keyed = false;
        int id = at(x, y);
        foc = id == IField ? IField : 0;
        if (id) {
            down = id;
            SetCapture(wnd);
            redo();
            return;
        }
        double u, v;
        if (st == Live && ses && norm(x, y, u, v)) {
            lift();
            if (tail.joinable()) tail.join();
            held = true;
            SetCapture(wnd);
            hist.clear();
            note(u, v);
            ox = u;
            oy = v;
            mx = u;
            my = v;
            ses->tap(Down, 0, u, v, now());
        }
        redo();
    }

    void mmove(int x, int y)
    {
        if (held && ses) {
            norm(x, y, mx, my, true);
            note(mx, my);
            ses->tap(Move, 0, mx, my, now());
            return;
        }
        if (!track) {
            TRACKMOUSEEVENT t = {sizeof t, TME_LEAVE, wnd, 0};
            track = TrackMouseEvent(&t);
        }
        int id = at(x, y);
        if (id != hot) {
            hot = id;
            redo();
        }
    }

    void mup(int x, int y)
    {
        if (held) {
            held = false;
            ReleaseCapture();
            norm(x, y, mx, my, true);
            fling(0, mx, my, 1.25, 0.7);
            return;
        }
        int id = down;
        down = 0;
        if (GetCapture() == wnd) ReleaseCapture();
        if (id && id == at(x, y)) act(id);
        redo();
    }

    void halt()
    {
        if (held && ses) ses->tap(Cancel, 0, mx, my, now());
        held = false;
        lift();
        if (ses) ses->send(Rel);
    }

    static int hid(int sc, bool ex)
    {
        static const uint8_t t[0x59] = {
            0, 0x29, 0x1E, 0x1F, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x2D, 0x2E, 0x2A, 0x2B,
            0x14, 0x1A, 0x08, 0x15, 0x17, 0x1C, 0x18, 0x0C, 0x12, 0x13, 0x2F, 0x30, 0x28, 0xE3, 0x04, 0x16,
            0x07, 0x09, 0x0A, 0x0B, 0x0D, 0x0E, 0x0F, 0x33, 0x34, 0x35, 0xE1, 0x31, 0x1D, 0x1B, 0x06, 0x19,
            0x05, 0x11, 0x10, 0x36, 0x37, 0x38, 0xE5, 0x55, 0xE2, 0x2C, 0x39, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0x5F, 0x60, 0x61, 0x56, 0x5C, 0x5D, 0x5E, 0x57, 0x59,
            0x5A, 0x5B, 0x62, 0x63, 0, 0, 0x64, 0, 0};
        if (ex) {
            switch (sc) {
            case 0x1C: return 0x28;
            case 0x1D: return 0xE7;
            case 0x35: return 0x54;
            case 0x38: return 0xE6;
            case 0x47: return 0x4A;
            case 0x48: return 0x52;
            case 0x49: return 0x4B;
            case 0x4B: return 0x50;
            case 0x4D: return 0x4F;
            case 0x4F: return 0x4D;
            case 0x50: return 0x51;
            case 0x51: return 0x4E;
            case 0x53: return 0x4C;
            }
            return 0;
        }
        return sc > 0 && sc < 0x59 ? t[sc] : 0;
    }

    bool key(WPARAM vk, LPARAM lp, bool dn)
    {
        bool c = GetKeyState(VK_CONTROL) < 0, s = GetKeyState(VK_SHIFT) < 0, a = GetKeyState(VK_MENU) < 0;
        if (a && vk == VK_F4) return false;
        if (a && vk >= '1' && vk <= '3') {
            if (dn) pick((int)vk - '1');
            return true;
        }
        if (c && s && (vk == 'H' || vk == 'A' || vk == 'D')) {
            if (dn && !(lp & 0x40000000)) {
                if (ses) ses->send(Rel);
                act(vk == 'H' ? IHome : vk == 'A' ? IApps : IInfo);
            }
            return true;
        }
        if (st == Live && ses) {
            if (!dn && navd.erase(vk)) return true;
            bool rep = lp & 0x40000000;
            if (wasd && !c && !a && !s && !typing && (vk == 'W' || vk == 'A' || vk == 'S' || vk == 'D')) {
                if (dn) {
                    navd.insert(vk);
                    if (!rep) {
                        if (vk == 'W') act(IApps);
                        else if (vk == 'S') act(IHome);
                        else swipe((vk == 'D') != flip ? -1 : 1);
                    }
                }
                return true;
            }
            if (dn && rep) return true;
            int u = hid((lp >> 16) & 255, lp & 0x1000000);
            if (dn && vk == VK_ESCAPE) typing = false, redo();
            else if (dn && u >= 0x04 && u <= 0x38 && !c && !a) typing = true, tt = now(), redo();
            if (u) ses->key(7, u, dn);
            return true;
        }
        if (!dn) return false;
        if (vk == VK_TAB && !hits.empty()) {
            size_t i = 0;
            while (i < hits.size() && hits[i].id != foc) i++;
            if (i == hits.size()) i = s ? hits.size() - 1 : 0;
            else i = (i + (s ? hits.size() - 1 : 1)) % hits.size();
            foc = hits[i].id;
            keyed = true;
            redo();
            return true;
        }
        if (vk == VK_RETURN || vk == VK_SPACE) {
            if (foc == IField && vk == VK_RETURN) act(IGo);
            else if (foc) act(foc);
            return true;
        }
        if (foc == IField && c && vk == 'V' && OpenClipboard(wnd)) {
            HANDLE h = GetClipboardData(CF_UNICODETEXT);
            auto *p = h ? (const wchar_t *)GlobalLock(h) : nullptr;
            if (p) {
                for (int i = 0; p[i] && i < 64; i++) type(p[i]);
                GlobalUnlock(h);
            }
            CloseClipboard();
            return true;
        }
        return false;
    }

    void type(wchar_t c)
    {
        if (st == Live || foc != IField) return;
        if (c == 8 && !addr.empty()) addr.pop_back();
        else if (((c >= '0' && c <= '9') || c == '.') && addr.size() < 15) addr += (char)c;
        redo();
    }

    void tips()
    {
        if (!tip) return;
        struct { int id; const wchar_t *t; } all[] = {{IMir, L"Mirror (Alt+1)"}, {IUsb, L"USB (Alt+2)"}, {IWifi, L"Wireless (Alt+3)"}, {ISpk, L"Play sound on"}, {IHome, L"Home (Ctrl+Shift+H)"}, {ITyp, L"Typing mode. Off: W A S D swipe and navigate. Esc leaves it"}, {IGear, L"Settings and connection details"}};
        for (auto &e : all) {
            TOOLINFOW t = {};
            t.cbSize = TTTOOLINFOW_V1_SIZE;
            t.hwnd = wnd;
            t.uId = e.id;
            t.uFlags = TTF_SUBCLASS;
            t.lpszText = (LPWSTR)e.t;
            SendMessageW(tip, TTM_DELTOOLW, 0, (LPARAM)&t);
            for (auto &h : hits)
                if (h.id == e.id) {
                    t.rect = {(LONG)(h.r.left * k), (LONG)(h.r.top * k), (LONG)(h.r.right * k), (LONG)(h.r.bottom * k)};
                    SendMessageW(tip, TTM_ADDTOOLW, 0, (LPARAM)&t);
                }
        }
    }

    void cell(int id, const wchar_t *g, D2D1_RECT_F r, bool on, bool sel)
    {
        float q = (r.bottom - r.top) / 2;
        if (!sel && hot == id && on) gfx.box(r, q, pal.sel, 0.4f);
        gfx.mid(g, Icon, r, sel ? FG : DIM, on ? (act_ ? 1 : 0.6f) : 0.4f);
        if (foc == id && keyed) gfx.edge(r, q, BLUE);
        if (on) hits.push_back({r, id});
    }

    void pill(int id, const wchar_t *g, D2D1_RECT_F r, bool on, bool more)
    {
        float q = (r.bottom - r.top) / 2;
        gfx.box(r, q, hot == id && on ? pal.sel : pal.seg, down == id ? 0.7f : 1);
        D2D1_RECT_F a = r;
        if (more) a.right -= 14;
        gfx.mid(g, Icon, a, DIM, on ? (act_ ? 1 : 0.6f) : 0.4f);
        if (more) gfx.mid(L"\xE70D", Tiny, {r.right - 21, r.top, r.right - 7, r.bottom}, DIM);
        if (foc == id && keyed) gfx.edge(r, q, BLUE);
        if (on) hits.push_back({r, id});
    }

    void light(int id, float x, uint32_t c, const wchar_t *g)
    {
        bool lit = act_ || hot == IClose || hot == IMin || hot == IMax;
        D2D1_RECT_F r = {x - 6.5f, BAR / 2 - 6.5f, x + 6.5f, BAR / 2 + 6.5f};
        gfx.box(r, 6.5f, lit ? c : pal.sel, down == id ? 0.7f : 1);
        if (hot == IClose || hot == IMin || hot == IMax) gfx.mid(g, Tiny, r, 0x3A1A10, 0.75f);
        hits.push_back({{x - 11, BAR / 2 - 11, x + 11, BAR / 2 + 11}, id});
    }

    void button(int id, const std::wstring &s, float x, float y, float w, bool prime, bool on, bool dry)
    {
        if (dry) return;
        D2D1_RECT_F r = {x, y, x + w, y + 32};
        bool blue = prime && act_ && on;
        gfx.box(r, 16, blue ? BLUE : LIFT, !on ? 0.5f : down == id ? 0.75f : hot == id ? 0.88f : 1);
        gfx.mid(s, Body, r, blue ? 0xFFFFFF : FG, on ? 1 : 0.6f);
        if (foc == id && keyed) gfx.edge({r.left - 2, r.top - 2, r.right + 2, r.bottom + 2}, 18, blue ? FG : BLUE);
        if (on) hits.push_back({r, id});
    }

    std::wstring title() const
    {
        switch (st) {
        case Look: return L"Looking for your iPhone";
        case Nodev: return L"Connect your iPhone";
        case Nomux: return L"Install Apple Devices";
        case Nopair: return usb ? L"Pair this PC" : L"Pair over USB first";
        case Pairing: return L"Check the iPhone";
        case Join: return L"Connecting";
        case Wait: return L"Connect over Wi-Fi";
        case Off: return L"Disconnected";
        case Show: return L"Mirror needs a Mac";
        default: return L"Can't show the iPhone";
        }
    }

    std::wstring words() const
    {
        switch (st) {
        case Look: case Join: return usb ? L"Over USB" : L"Over Wi-Fi";
        case Nodev: return L"Use a data cable, unlock the iPhone and tap Trust";
        case Nomux: return L"Windows needs Apple's USB service. Install Apple Devices from the Microsoft Store and open it once. Wi-Fi works without it after pairing.";
        case Nopair:
            if (!msg.empty()) return W(msg);
            return usb ? L"Zircon RC only accepts computers you allow on the iPhone. This is done once." : L"A PC pairs once with a cable. After that Wi-Fi works without it.";
        case Pairing: return L"Tap Allow on the iPhone if it shows this code";
        case Wait:
            if (busy) return L"Searching";
            if (sought && list.empty()) return L"No iPhone found. Make sure Host is on and both are on the same Wi-Fi.";
            if (!list.empty()) return L"Choose an iPhone";
            return L"On the iPhone, open Zircon RC and tap Host. Both must be on the same Wi-Fi.";
        case Fail: {
            std::wstring s = W(msg);
            if (!s.empty() && s.back() != L'.') s += L'.';
            return s + (usb || tries > 0 ? L" Retrying." : L"");
        }
        case Show: return L"Apple's Screen Mirroring can't send to Windows. Wireless shows the same screen without a cable, with sound and touch.";
        default: return W(msg);
        }
    }

    const wchar_t *face() const
    {
        switch (st) {
        case Nodev: case Nomux: return L"\xE88E";
        case Nopair: case Pairing: return L"\xE72E";
        case Off: return L"\xE769";
        case Fail: return L"\xE7BA";
        case Show: return L"\xE7F4";
        default: return usb ? L"\xE8EA" : L"\xE701";
        }
    }

    float panel(float y, bool dry)
    {
        float W0 = cw / k, w = std::min(264.f, W0 - 72), x = (W0 - w) / 2, y0 = y;
        bool calm = !usb && (st == Wait || st == Off || (st == Fail && tries <= 0));
        if (!dry) {
            float h = panel(0, true);
            gfx.box({x - 24, y - 24, x + w + 24, y + h + 24}, 16, pal.card);
        }
        if (!dry) gfx.mid(face(), Big, {x, y, x + w, y + 36}, DIM);
        y += 48;
        y += gfx.text(title(), Head, x, y, w, FG, 1, dry) + 6;
        std::wstring s = words();
        if (!s.empty()) y += gfx.text(s, Body, x, y, w, DIM, 1, dry) + 4;
        y += 14;
        if (st == Pairing) {
            if (!dry) gfx.mid(W(auth), Head, {x, y, x + w, y + 28}, FG);
            y += 40;
        }
        if (st == Look || st == Join || st == Pairing || (st == Fail && (usb || tries > 0)) || busy) {
            if (!dry) gfx.spin(x + w / 2, y + 10, 8, (float)ang, FG);
            y += 32;
        }
        if (st == Nopair || st == Nomux || st == Show || (st == Off && usb)) {
            std::wstring t = st == Nopair ? (usb ? L"Pair with iPhone" : L"Use USB") : st == Nomux ? L"Get Apple Devices" : st == Show ? L"Use Wireless" : L"Connect";
            button(IMain, t, x + (w - 150) / 2, y, 150, true, true, dry);
            y += 32;
        }
        if (calm) {
            size_t n = std::min<size_t>(list.size(), 5);
            for (size_t i = 0; i < n; i++) {
                D2D1_RECT_F r = {x, y, x + w, y + 52};
                int id = IPeer + (int)i;
                if (!dry) {
                    if (hot == id) gfx.box(r, 6, LIFT);
                    gfx.mid(L"\xE8EA", Icon, {x + 8, y, x + 32, y + 52}, DIM);
                    gfx.text(W(list[i].name), Body, x + 44, y + 8, w - 76, FG, 2);
                    gfx.text(W(list[i].host), Small, x + 44, y + 27, w - 76, DIM, 2);
                    gfx.mid(L"\xE76C", Icon, {x + w - 32, y, x + w - 8, y + 52}, DIM);
                    if (foc == id && keyed) gfx.edge(r, 6, FG);
                    hits.push_back({r, id});
                }
                y += 52;
            }
            if (n) y += 12;
            button(IFind, busy ? L"Searching" : sought ? L"Search again" : L"Search nearby", x + (w - 130) / 2, y, 130, true, !busy, dry);
            y += 32 + 22;
            y += gfx.text(L"Or type the address shown on the iPhone", Small, x, y, w, DIM, 1, dry) + 8;
            D2D1_RECT_F r = {x + (w - 220) / 2, y, x + (w + 220) / 2 - 44, y + 36}, go = {r.right + 8, y, r.right + 44, y + 36};
            if (!dry) {
                gfx.box(r, 8, pal.field);
                gfx.edge(r, 8, foc == IField ? BLUE : LIFT);
                bool e = addr.empty() && foc != IField;
                std::wstring t = e ? L"192.168.1.20" : W(addr);
                gfx.text(t, Body, r.left + 12, y + 9, 150, e ? DIM : FG);
                if (foc == IField) {
                    float cx = r.left + 13 + gfx.wide(t, Body);
                    gfx.box({cx, y + 10, cx + 1, y + 26}, 0, FG);
                }
                hits.push_back({r, IField});
                bool on = !addr.empty();
                gfx.box(go, 8, LIFT, hot == IGo ? 1 : 0.7f);
                gfx.mid(L"\xE72A", Icon, go, FG, on ? 1 : 0.4f);
                if (foc == IGo && keyed) gfx.edge(go, 6, FG);
                if (on) hits.push_back({go, IGo});
            }
            y += 36;
        }
        return y - y0;
    }

    void diag()
    {
        double g = now() - lastf;
        std::wstring a = L"Video\nReceived\nDelay\nDecoder\nRecovery\nSound\nLast frame";
        std::wstring b = fstr(L"%d×%d H.264\n%.0f fps, %.1f of %.0f Mbit/s\n%.1f ms\n%.1f ms a frame\n%d keyframes, %d errors\n%s\n%.2f s ago", vw, vh, fps, mbps, rate, rtt,
                              dms.load(), nkey.load(), nerr.load(),
                              (mute ? std::wstring(L"Muted") : !sok ? std::wstring(L"No speaker") : fstr(L"%.0f%%, %d ms ahead, %d gaps", loud * 100, ms, cuts)).c_str(), g);
        float w = 300, x = 12, y = BAR + 12, h = gfx.text(b, Small, 0, 0, 200, FG, 0, true);
        gfx.box({x, y, x + w, y + h + 24}, 12, pal.card, 0.95f);
        gfx.text(a, Small, x + 14, y + 12, 80, DIM);
        gfx.text(b, Small, x + 94, y + 12, 200, FG);
    }

    void gearbox()
    {
        std::wstring a = L"iPhone\nOver\nAddress\nPorts\nRound trip\nVersion";
        std::wstring b = fstr(L"%s\n%s\n%s\n47101 control, 47102 video\n%.1f ms\n0.1.1", W(ses ? ses->name : std::string()).c_str(), ses && ses->wifi ? L"Wi-Fi" : L"USB", ses && ses->wifi ? W(host).c_str() : L"USB cable", rtt);
        float w = 320, x = 12, y = BAR + 12, h = gfx.text(b, Small, 0, 0, 210, FG, 0, true);
        gfx.box({x, y, x + w, y + h + 24 + 76}, 12, pal.card, 0.95f);
        gfx.text(a, Small, x + 14, y + 12, 90, DIM);
        gfx.text(b, Small, x + 104, y + 12, 210, FG);
        float yy = y + h + 24;
        struct { int id; const wchar_t *t; bool on; } rows[] = {{IWasd, L"W A S D keys", wasd}, {IFlip, L"Reverse A and D", flip}};
        for (auto &q : rows) {
            D2D1_RECT_F r = {x + 10, yy, x + w - 10, yy + 30};
            gfx.box(r, 9, hot == q.id ? pal.sel : pal.seg, down == q.id ? 0.7f : 1);
            gfx.text(q.t, Small, r.left + 12, r.top + 8, 160, FG);
            gfx.text(q.on ? L"On" : L"Off", Small, r.right - 52, r.top + 8, 40, q.on ? BLUE : DIM, 2);
            hits.push_back({r, q.id});
            yy += 34;
        }
    }

    void draw()
    {
        dirty = false;
        if (IsIconic(wnd) || cw < 1) return;
        std::shared_ptr<Pic> p;
        {
            std::lock_guard<std::mutex> g(pk);
            if (next) cur = next;
            p = next;
            next = nullptr;
            posted = false;
        }
        if (p) {
            gfx.pic(*p);
            if (p->w != vw || p->h != vh || sw != p->w || sh != p->h) {
                vw = sw = p->w;
                vh = sh = p->h;
                shape();
            }
        }
        if (!gfx.begin(0)) return;
        if (st == Live) gfx.video(area());
        gfx.open();
        size_t was = hits.size();
        hits.clear();
        float w = cw / k;
        gfx.box({0, 0, w, BAR}, 0, pal.top);
        bool l = st == Live, free = st != Pairing;
        light(IClose, 19, 0xFF5F57, L"\xE8BB");
        light(IMin, 42, 0xFEBC2E, L"\xE921");
        light(IMax, 65, 0x28C840, IsZoomed(wnd) ? L"\xE73F" : L"\xE740");
        gfx.box({88, 7, 220, 33}, 13, pal.seg);
        {
            float tg = 90 + 43.f * tab;
            if (selx < 0) selx = tg;
            selx += (tg - selx) * 0.28f;
            if (fabsf(tg - selx) < 0.3f) selx = tg;
            else more = true;
            gfx.box({selx, 9, selx + 42, 31}, 11, pal.sel);
        }
        cell(IMir, L"\xE7F4", {90, 9, 132, 31}, free, tab == 0);
        cell(IUsb, L"\xE88E", {133, 9, 175, 31}, free, tab == 1);
        cell(IWifi, L"\xE701", {176, 9, 218, 31}, free, tab == 2);
        pill(ISpk, mute ? L"\xE74F" : L"\xE767", {w - 98, 7, w - 46, 33}, true, true);
        pill(IHome, L"\xE80F", {w - 40, 7, w - 10, 33}, l, false);
        pill(IGear, L"\xE713", {w - 172, 7, w - 142, 33}, l, false);
        {
            D2D1_RECT_F r = {w - 136, 7, w - 104, 33};
            gfx.box(r, 13, typing ? BLUE : hot == ITyp && l ? pal.sel : pal.seg, down == ITyp ? 0.7f : 1);
            gfx.mid(L"\xE765", Icon, r, typing ? 0xFFFFFF : DIM, l ? (act_ ? 1 : 0.6f) : 0.4f);
            if (l) hits.push_back({r, ITyp});
        }
        if (!l) {
            float h = panel(0, true), top = BAR + ((ch / k - BAR) - h) / 2;
            float e = (float)std::min(1.0, (now() - t0) / 0.34);
            e = 1 - (1 - e) * (1 - e) * (1 - e);
            if (e < 1) {
                gfx.pushfx(e, 0.94f + 0.06f * e, w / 2, ch / k / 2);
                more = true;
            }
            panel(std::max(top, BAR + 16), false);
            if (e < 1) gfx.popfx();
        } else {
            if (now() - lastf > 3) {
                D2D1_RECT_F r = {w / 2 - 90, ch / k / 2 - 18, w / 2 + 90, ch / k / 2 + 18};
                gfx.box(r, 18, pal.card, 0.95f);
                gfx.mid(L"Waiting for the iPhone", Body, r, FG);
            }
            if (info) diag();
            if (gear) gearbox();
            float e = (float)std::min(1.0, (now() - t0) / 0.45);
            if (e < 1) {
                gfx.box({0, BAR, w, ch / k}, 0, 0x000000, 1 - e * e);
                more = true;
            }
        }
        bool ok = gfx.end();
        if (more) {
            more = false;
            redo();
        }
        if (was != hits.size()) tips();
        if (!ok) {
            gfx.up(wnd);
            gfx.size(cw, ch, 96 * k);
            if (cur) gfx.pic(*cur);
            InvalidateRect(wnd, nullptr, FALSE);
        }
    }

    void theme()
    {
        DWORD v = 0, n = sizeof v;
        RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", L"AppsUseLightTheme", RRF_RT_REG_DWORD, nullptr, &v, &n);
        pal = v ? day : night;
        BOOL dk = !v;
        DwmSetWindowAttribute(wnd, 20, &dk, sizeof dk);
        redo();
    }

    void shape()
    {
        if (IsZoomed(wnd)) return;
        RECT r, c;
        GetWindowRect(wnd, &r);
        GetClientRect(wnd, &c);
        int fw = (r.right - r.left) - c.right, fh = (r.bottom - r.top) - c.bottom, t = (int)(BAR * k);
        MONITORINFO m = {};
        m.cbSize = sizeof m;
        GetMonitorInfoW(MonitorFromWindow(wnd, MONITOR_DEFAULTTONEAREST), &m);
        int rh = m.rcWork.bottom - m.rcWork.top - fh - t;
        int w = std::min<int>(c.right, rh * vw / vh);
        int lo = (int)(400 * k);
        if (w < lo) w = std::min(lo, (int)(m.rcWork.right - m.rcWork.left) - fw);
        int h = std::min(w * vh / vw, rh);
        int y = std::max<int>(m.rcWork.top, std::min<int>(r.top, m.rcWork.bottom - (h + t + fh)));
        SetWindowPos(wnd, nullptr, r.left, y, w + fw, h + t + fh, SWP_NOZORDER | SWP_NOACTIVATE);
    }

    void sizing(WPARAM e, RECT *r)
    {
        if (st != Live) return;
        RECT a, c;
        GetWindowRect(wnd, &a);
        GetClientRect(wnd, &c);
        int fw = (a.right - a.left) - c.right, fh = (a.bottom - a.top) - c.bottom + (int)(BAR * k);
        int w = r->right - r->left - fw, h = r->bottom - r->top - fh;
        if (e == WMSZ_TOP || e == WMSZ_BOTTOM) r->right = r->left + h * vw / vh + fw;
        else if (e == WMSZ_TOPLEFT || e == WMSZ_TOPRIGHT) r->top = r->bottom - (w * vh / vw + fh);
        else r->bottom = r->top + w * vh / vw + fh;
    }

    void tick()
    {
        double t = now(), d = t - mark;
        if (d < 0.9) return;
        mark = t;
        fps = nf.exchange(0) / d;
        mbps = nb.exchange(0) * 8 / 1e6 / d;
        snd.look(ms, loud, cuts, sok);
        if (info || t - lastf > 3) redo();
        if (!log.empty()) {
            FILE *f = _wfopen(log.c_str(), L"a");
            if (f) {
                fprintf(f, "t=%.0f st=%d usb=%d fps=%.0f mbps=%.1f rtt=%.1f dec=%.1f err=%d key=%d ahead=%d loud=%.2f gaps=%d snd=%d %dx%d %s\n", t, st, usb, fps, mbps, rtt, dms.load(),
                        nerr.load(), nkey.load(), ms, loud, cuts, sok, vw, vh, msg.c_str());
                fclose(f);
            }
        }
    }

    LRESULT proc(UINT m, WPARAM wp, LPARAM lp)
    {
        switch (m) {
        case WM_NCCALCSIZE:
            if (wp) {
                if (IsZoomed(wnd)) {
                    UINT d = GetDpiForWindow(wnd);
                    int x = GetSystemMetricsForDpi(SM_CXSIZEFRAME, d) + GetSystemMetricsForDpi(SM_CXPADDEDBORDER, d);
                    RECT *q = &((NCCALCSIZE_PARAMS *)lp)->rgrc[0];
                    InflateRect(q, -x, -x);
                }
                return 0;
            }
            break;
        case WM_NCACTIVATE: return DefWindowProcW(wnd, m, wp, -1);
        case WM_NCHITTEST: {
            POINT p = {GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
            ScreenToClient(wnd, &p);
            if (at(p.x, p.y)) return HTCLIENT;
            int e = (int)(6 * k);
            if (!IsZoomed(wnd)) {
                bool lf = p.x < e, rt = p.x >= cw - e, tp = p.y < e, bt = p.y >= ch - e;
                if (tp) return lf ? HTTOPLEFT : rt ? HTTOPRIGHT : HTTOP;
                if (bt) return lf ? HTBOTTOMLEFT : rt ? HTBOTTOMRIGHT : HTBOTTOM;
                if (lf) return HTLEFT;
                if (rt) return HTRIGHT;
            }
            return p.y < BAR * k ? HTCAPTION : HTCLIENT;
        }
        case WM_ACTIVATE:
            act_ = LOWORD(wp) != WA_INACTIVE;
            redo();
            break;
        case WM_SETTINGCHANGE:
            theme();
            break;
        case WM_INITMENUPOPUP:
            if (HIWORD(lp)) {
                HMENU sm = GetSystemMenu(wnd, FALSE);
                for (int i : {0x10, 0x20, 0x40}) EnableMenuItem(sm, i, MF_BYCOMMAND | (st == Live ? MF_ENABLED : MF_GRAYED));
            }
            break;
        case WM_SYSCOMMAND:
            if (wp == 0x10) return act(IHome), 0;
            if (wp == 0x20) return act(IApps), 0;
            if (wp == 0x30) return act(IInfo), 0;
            if (wp == 0x40) {
                close();
                fail("Nothing is being shown or controlled", true);
                return 0;
            }
            break;
        case WTASK: {
            std::unique_ptr<std::function<void()>> f((std::function<void()> *)lp);
            (*f)();
            return 0;
        }
        case WPIC:
            draw();
            return 0;
        case WM_PAINT:
            ValidateRect(wnd, nullptr);
            draw();
            return 0;
        case WM_ERASEBKGND: return 1;
        case WM_SIZE:
            cw = LOWORD(lp);
            ch = HIWORD(lp);
            if (wp != SIZE_MINIMIZED) {
                gfx.size(cw, ch, 96 * k);
                draw();
                tips();
            }
            return 0;
        case WM_SIZING:
            sizing(wp, (RECT *)lp);
            return TRUE;
        case WM_GETMINMAXINFO: {
            auto *i = (MINMAXINFO *)lp;
            i->ptMinTrackSize = {(LONG)(340 * k), (LONG)(520 * k)};
            return 0;
        }
        case WM_DPICHANGED: {
            k = HIWORD(wp) / 96.f;
            auto *r = (RECT *)lp;
            SetWindowPos(wnd, nullptr, r->left, r->top, r->right - r->left, r->bottom - r->top, SWP_NOZORDER | SWP_NOACTIVATE);
            return 0;
        }
        case WM_TIMER:
            if (wp == 1) {
                step();
                tick();
            } else if (wp == 2) {
                if (st != Live && (busy || st == Look || st == Join || st == Pairing || (st == Fail && (usb || tries > 0)))) {
                    ang += 0.4;
                    redo();
                }
            } else if (wp == 3) {
                roll();
            }
            return 0;
        case WM_LBUTTONDOWN: mdown(GET_X_LPARAM(lp), GET_Y_LPARAM(lp)); return 0;
        case WM_MOUSEMOVE: mmove(GET_X_LPARAM(lp), GET_Y_LPARAM(lp)); return 0;
        case WM_LBUTTONUP: mup(GET_X_LPARAM(lp), GET_Y_LPARAM(lp)); return 0;
        case WM_CAPTURECHANGED:
            if (held && (HWND)lp != wnd) {
                held = false;
                if (ses) ses->tap(Up, 0, mx, my, now());
            }
            return 0;
        case WM_MOUSELEAVE:
            track = false;
            hot = 0;
            redo();
            return 0;
        case WM_MOUSEWHEEL:
        case WM_MOUSEHWHEEL: {
            POINT p = {GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
            ScreenToClient(wnd, &p);
            double d = GET_WHEEL_DELTA_WPARAM(wp) / 120.0 * 110;
            bool side = m == WM_MOUSEHWHEEL || (GET_KEYSTATE_WPARAM(wp) & MK_SHIFT);
            wheel(p.x, p.y, side ? (m == WM_MOUSEHWHEEL ? -d : d) : 0, side ? 0 : d);
            return 0;
        }
        case WM_KEYDOWN:
        case WM_SYSKEYDOWN:
            if (key(wp, lp, true)) return 0;
            break;
        case WM_KEYUP:
        case WM_SYSKEYUP:
            if (key(wp, lp, false)) return 0;
            break;
        case WM_CHAR: type((wchar_t)wp); return 0;
        case WM_SYSCHAR:
            if (st == Live || (wp >= '1' && wp <= '3')) return 0;
            break;
        case WM_KILLFOCUS: halt(); return 0;
        case WM_SETCURSOR:
            if (LOWORD(lp) == HTCLIENT) {
                SetCursor(LoadCursorW(nullptr, hot == IField ? IDC_IBEAM : IDC_ARROW));
                return TRUE;
            }
            break;
        case WM_DESTROY: {
            WINDOWPLACEMENT w = {};
            w.length = sizeof w;
            GetWindowPlacement(wnd, &w);
            auto &r = w.rcNormalPosition;
            cfg.set(L"x", std::to_wstring(r.left));
            cfg.set(L"y", std::to_wstring(r.top));
            close();
            if (fin) fin->halt();
            PostQuitMessage(0);
            return 0;
        }
        }
        return DefWindowProcW(wnd, m, wp, lp);
    }
};

static App *app;

static LRESULT CALLBACK wproc(HWND w, UINT m, WPARAM a, LPARAM b)
{
    if (!app->wnd) app->wnd = w;
    return app->proc(m, a, b);
}

int WINAPI wWinMain(HINSTANCE in, HINSTANCE, PWSTR, int show)
{
    HANDLE one = CreateMutexW(nullptr, TRUE, L"Local\\ZirconRC");
    if (one && GetLastError() == ERROR_ALREADY_EXISTS) {
        HWND w = FindWindowW(L"ZirconRC", nullptr);
        if (w) {
            if (IsIconic(w)) ShowWindow(w, SW_RESTORE);
            SetForegroundWindow(w);
        }
        return 0;
    }
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    timeBeginPeriod(1);
    init();
    MFStartup(MF_VERSION, MFSTARTUP_LITE);
    INITCOMMONCONTROLSEX ic = {sizeof ic, ICC_WIN95_CLASSES};
    InitCommonControlsEx(&ic);
    app = new App;
    App &z = *app;
    z.cfg.up();
    z.own = z.cfg.load(z.me);
    std::wstring tb = z.cfg.get(L"tab", L"usb");
    z.tab = tb == L"wifi" ? 2 : tb == L"mirror" ? 0 : 1;
    z.mute = z.cfg.get(L"mute") == L"1";
    z.wasd = z.cfg.get(L"wasd", L"1") == L"1";
    z.flip = z.cfg.get(L"flip") == L"1";
    z.out = z.cfg.get(L"out");
    z.addr = U(z.cfg.get(L"host"));
    int n = 0;
    LPWSTR *v = CommandLineToArgvW(GetCommandLineW(), &n);
    for (int i = 1; i + 1 < n; i += 2) {
        if (!wcscmp(v[i], L"/log")) z.log = v[i + 1];
        else if (!wcscmp(v[i], L"/host")) z.want = U(v[i + 1]);
        else if (!wcscmp(v[i], L"/mux")) _putenv(("ZRC_MUX=" + U(v[i + 1])).c_str());
        else if (!wcscmp(v[i], L"/tab")) z.tab = !wcscmp(v[i + 1], L"usb") ? 1 : 2;
    }
    LocalFree(v);
    if (!z.want.empty()) z.tab = 2;
    z.usb = z.tab == 1;
    z.st = z.tab == 1 ? Look : z.tab == 2 ? Wait : Show;
    WNDCLASSW wc = {};
    wc.lpfnWndProc = wproc;
    wc.hInstance = in;
    wc.lpszClassName = L"ZirconRC";
    wc.hIcon = LoadIconW(in, MAKEINTRESOURCEW(1));
    wc.hbrBackground = nullptr;
    RegisterClassW(&wc);
    POINT at = {CW_USEDEFAULT, CW_USEDEFAULT};
    std::wstring sx = z.cfg.get(L"x"), sy = z.cfg.get(L"y");
    if (!sx.empty() && !sy.empty()) {
        POINT p = {_wtoi(sx.c_str()), _wtoi(sy.c_str())};
        POINT q = {p.x + 60, p.y + 20};
        if (MonitorFromPoint(q, MONITOR_DEFAULTTONULL)) at = p;
    }
    HWND w = CreateWindowExW(0, L"ZirconRC", L"Zircon RC", WS_OVERLAPPEDWINDOW, at.x, at.y, 400, 860, nullptr, nullptr, in, nullptr);
    if (!w) return 1;
    z.k = GetDpiForWindow(w) / 96.f;
    z.theme();
    MARGINS mg = {0, 0, 0, 1};
    DwmExtendFrameIntoClientArea(w, &mg);
    DWORD rnd2 = 2;
    DwmSetWindowAttribute(w, 33, &rnd2, sizeof rnd2);
    HMENU sm = GetSystemMenu(w, FALSE);
    AppendMenuW(sm, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(sm, MF_STRING, 0x10, L"Home\tCtrl+Shift+H");
    AppendMenuW(sm, MF_STRING, 0x20, L"App Switcher\tCtrl+Shift+A");
    AppendMenuW(sm, MF_STRING, 0x30, L"Connection Details\tCtrl+Shift+D");
    AppendMenuW(sm, MF_STRING, 0x40, L"Disconnect");
    SetWindowPos(w, nullptr, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_FRAMECHANGED);
    if (!z.gfx.up(w)) {
        MessageBoxW(w, L"Zircon RC could not start graphics on this PC.", L"Zircon RC", MB_ICONERROR);
        return 1;
    }
    z.tip = CreateWindowExW(WS_EX_TOPMOST, TOOLTIPS_CLASSW, nullptr, WS_POPUP | TTS_ALWAYSTIP | TTS_NOPREFIX, 0, 0, 0, 0, w, nullptr, in, nullptr);
    SendMessageW(z.tip, TTM_SETDELAYTIME, TTDT_INITIAL, 500);
    MONITORINFO m = {};
    m.cbSize = sizeof m;
    GetMonitorInfoW(MonitorFromWindow(w, MONITOR_DEFAULTTONEAREST), &m);
    RECT r;
    GetWindowRect(w, &r);
    int ww = (int)(400 * z.k), hh = std::min((int)(900 * z.k), (int)(m.rcWork.bottom - m.rcWork.top));
    int y = std::max<int>(m.rcWork.top, std::min<int>(r.top, m.rcWork.bottom - hh));
    SetWindowPos(w, nullptr, r.left, y, ww, hh, SWP_NOZORDER);
    ShowWindow(w, show);
    SetTimer(w, 1, 500, nullptr);
    SetTimer(w, 2, 60, nullptr);
    z.mark = now();
    if (!z.want.empty()) z.link(z.want);
    MSG g;
    while (GetMessageW(&g, nullptr, 0, 0) > 0) {
        TranslateMessage(&g);
        DispatchMessageW(&g);
    }
    timeEndPeriod(1);
    ExitProcess(0);
}
