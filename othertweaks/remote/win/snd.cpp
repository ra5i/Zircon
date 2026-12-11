#include <initguid.h>
#include <winsock2.h>
#include <windows.h>
#include <audioclient.h>
#include <mmdeviceapi.h>
#include <functiondiscoverykeys_devpkey.h>
#include <avrt.h>
#include "snd.h"
#include <cstring>

#ifndef AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM
#define AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM 0x80000000
#endif
#ifndef AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY
#define AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY 0x08000000
#endif

template <class T> static void off(T *&p)
{
    if (p) p->Release();
    p = nullptr;
}

static std::wstring idof(IMMDevice *d)
{
    LPWSTR s = nullptr;
    std::wstring r;
    if (d && SUCCEEDED(d->GetId(&s))) {
        r = s;
        CoTaskMemFree(s);
    }
    return r;
}

std::vector<Out> Audio::all()
{
    std::vector<Out> v;
    IMMDeviceEnumerator *e = nullptr;
    IMMDeviceCollection *c = nullptr;
    if (FAILED(CoCreateInstance(CLSID_MMDeviceEnumerator, nullptr, CLSCTX_ALL, IID_PPV_ARGS(&e)))) return v;
    if (SUCCEEDED(e->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, &c))) {
        UINT n = 0;
        c->GetCount(&n);
        for (UINT i = 0; i < n; i++) {
            IMMDevice *d = nullptr;
            IPropertyStore *s = nullptr;
            if (SUCCEEDED(c->Item(i, &d)) && SUCCEEDED(d->OpenPropertyStore(STGM_READ, &s))) {
                PROPVARIANT p;
                PropVariantInit(&p);
                if (SUCCEEDED(s->GetValue(PKEY_Device_FriendlyName, &p)) && p.vt == VT_LPWSTR) v.push_back({idof(d), p.pwszVal});
                PropVariantClear(&p);
            }
            off(s);
            off(d);
        }
    }
    off(c);
    off(e);
    return v;
}

void Audio::play(const std::wstring &id, bool wifi)
{
    stop();
    want = id;
    lead = wifi ? 5300 : 2400;
    end = false;
    th = std::thread([this] { run(); });
}

void Audio::stop()
{
    end = true;
    if (th.joinable()) th.join();
    ok = false;
    std::lock_guard<std::mutex> g(lk);
    rd = wr = 0;
    on = false;
    cut = 0;
}

void Audio::run()
{
    CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    DWORD ix = 0;
    HANDLE mm = AvSetMmThreadCharacteristicsW(L"Pro Audio", &ix);
    while (!end) {
        bool again = turn();
        ok = false;
        for (int i = 0; i < (again ? 1 : 10) && !end; i++) Sleep(100);
    }
    if (mm) AvRevertMmThreadCharacteristics(mm);
    CoUninitialize();
}

bool Audio::turn()
{
    IMMDeviceEnumerator *e = nullptr;
    IMMDevice *d = nullptr;
    IAudioClient *c = nullptr;
    IAudioRenderClient *r = nullptr;
    HANDLE ev = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    bool ran = false;
    std::wstring used;
    UINT32 cap = 0;
    if (FAILED(CoCreateInstance(CLSID_MMDeviceEnumerator, nullptr, CLSCTX_ALL, IID_PPV_ARGS(&e)))) goto out;
    if (!want.empty() && FAILED(e->GetDevice(want.c_str(), &d))) d = nullptr;
    if (d) {
        DWORD st = 0;
        if (FAILED(d->GetState(&st)) || st != DEVICE_STATE_ACTIVE) off(d);
    }
    {
        bool dflt = !d;
        if (!d && FAILED(e->GetDefaultAudioEndpoint(eRender, eConsole, &d))) goto out;
        used = idof(d);
        if (FAILED(d->Activate(IID_IAudioClient, CLSCTX_ALL, nullptr, (void **)&c))) goto out;
        WAVEFORMATEX f = {WAVE_FORMAT_PCM, 2, 44100, 44100 * 4, 4, 16, 0};
        if (FAILED(c->Initialize(AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_EVENTCALLBACK | AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
                                 300000, 0, &f, nullptr))) goto out;
        if (FAILED(c->SetEventHandle(ev)) || FAILED(c->GetBufferSize(&cap)) || FAILED(c->GetService(IID_IAudioRenderClient, (void **)&r))) goto out;
        if (FAILED(c->Start())) goto out;
        ran = ok = true;
        double look = zr::now();
        while (!end) {
            WaitForSingleObject(ev, 200);
            UINT32 pad = 0;
            if (FAILED(c->GetCurrentPadding(&pad))) break;
            UINT32 n = cap - pad;
            if (n) {
                BYTE *p = nullptr;
                if (FAILED(r->GetBuffer(n, &p))) break;
                take((int32_t *)p, n);
                if (FAILED(r->ReleaseBuffer(n, 0))) break;
            }
            if (zr::now() - look > 1) {
                look = zr::now();
                IMMDevice *x = nullptr;
                bool move = false;
                if (dflt && SUCCEEDED(e->GetDefaultAudioEndpoint(eRender, eConsole, &x))) move = want.empty() && idof(x) != used;
                off(x);
                if (dflt && !want.empty() && SUCCEEDED(e->GetDevice(want.c_str(), &x))) {
                    DWORD st = 0;
                    move = SUCCEEDED(x->GetState(&st)) && st == DEVICE_STATE_ACTIVE;
                    off(x);
                }
                if (move) break;
            }
        }
        c->Stop();
    }
out:
    off(r);
    off(c);
    off(d);
    off(e);
    CloseHandle(ev);
    return ran;
}

void Audio::feed(const uint8_t *p, size_t n)
{
    n /= 4;
    std::lock_guard<std::mutex> g(lk);
    for (size_t i = 0; i < n; i++) {
        int32_t v;
        memcpy(&v, p + i * 4, 4);
        ring[(wr + i) & (SZ - 1)] = v;
        int a = (int16_t)v;
        if (a < 0) a = -a;
        if (a > peak) peak = a;
    }
    wr += n;
    if (wr - rd > lead * 3) rd = wr - lead;
    else if (on && wr - rd > lead * 5 / 4) rd += 12;
    if (!on && wr - rd >= lead) on = true;
}

void Audio::take(int32_t *o, size_t n)
{
    std::lock_guard<std::mutex> g(lk);
    size_t k = on ? (n < wr - rd ? n : wr - rd) : 0;
    for (size_t i = 0; i < k; i++) o[i] = ring[(rd + i) & (SZ - 1)];
    for (size_t i = k; i < n; i++) o[i] = 0;
    rd += k;
    if (k < n && on) {
        cut++;
        on = false;
    }
}

void Audio::look(int &ms, double &loud, int &cuts, bool &good)
{
    std::lock_guard<std::mutex> g(lk);
    ms = (int)((wr - rd) * 1000 / 44100);
    loud = peak / 32768.0;
    peak = 0;
    cuts = cut;
    good = ok;
}
