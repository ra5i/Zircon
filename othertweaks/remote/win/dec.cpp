#include <initguid.h>
#include "dec.h"
#include <cstring>
#include <mferror.h>
#include <mfidl.h>

static const GUID H264 = {0x62CE7E72, 0x4C71, 0x4D20, {0xB1, 0x5D, 0x45, 0x28, 0x31, 0xA8, 0x7D, 0x9D}};
static const GUID Low = {0x9C27891A, 0xED7A, 0x40E1, {0x88, 0xE8, 0xB2, 0x27, 0x27, 0xA0, 0x24, 0xEE}};
static const uint8_t sc[4] = {0, 0, 0, 1};

bool Dec::open(const zr::Fmt_ &f)
{
    head.clear();
    for (auto &s : f.sets) {
        head.insert(head.end(), sc, sc + 4);
        head.insert(head.end(), s.begin(), s.end());
    }
    if (mft && w == f.w && h == f.h) return true;
    shut();
    if (FAILED(CoCreateInstance(H264, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&mft)))) return false;
    IMFAttributes *a = nullptr;
    if (SUCCEEDED(mft->GetAttributes(&a))) {
        a->SetUINT32(Low, TRUE);
        a->Release();
    }
    IMFMediaType *m = nullptr;
    MFCreateMediaType(&m);
    m->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
    m->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_H264);
    MFSetAttributeSize(m, MF_MT_FRAME_SIZE, f.w, f.h);
    MFSetAttributeRatio(m, MF_MT_FRAME_RATE, 60, 1);
    m->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
    HRESULT r = mft->SetInputType(0, m, 0);
    m->Release();
    w = f.w;
    h = f.h;
    if (FAILED(r) || !pick()) {
        shut();
        return false;
    }
    mft->ProcessMessage(MFT_MESSAGE_NOTIFY_BEGIN_STREAMING, 0);
    mft->ProcessMessage(MFT_MESSAGE_NOTIFY_START_OF_STREAM, 0);
    ready = false;
    return true;
}

void Dec::shut()
{
    if (mft) mft->Release();
    mft = nullptr;
    w = h = 0;
    ready = false;
}

bool Dec::pick()
{
    for (DWORD i = 0;; i++) {
        IMFMediaType *m = nullptr;
        if (FAILED(mft->GetOutputAvailableType(0, i, &m))) return false;
        GUID g;
        if (FAILED(m->GetGUID(MF_MT_SUBTYPE, &g)) || g != MFVideoFormat_NV12) {
            m->Release();
            continue;
        }
        UINT32 a = 0, b = 0, v = 0;
        MFGetAttributeSize(m, MF_MT_FRAME_SIZE, &a, &b);
        rows = (int)b;
        pitch = (int)a;
        if (SUCCEEDED(m->GetUINT32(MF_MT_DEFAULT_STRIDE, &v)) && (int)v > 0) pitch = (int)v;
        cx = cy = 0;
        MFVideoArea ar;
        if (SUCCEEDED(m->GetBlob(MF_MT_MINIMUM_DISPLAY_APERTURE, (UINT8 *)&ar, sizeof ar, nullptr))) {
            cx = ar.OffsetX.value & ~1;
            cy = ar.OffsetY.value & ~1;
        }
        full = true;
        if (SUCCEEDED(m->GetUINT32(MF_MT_VIDEO_NOMINAL_RANGE, &v)) && v == MFNominalRange_16_235) full = false;
        HRESULT r = mft->SetOutputType(0, m, 0);
        m->Release();
        return SUCCEEDED(r);
    }
}

bool Dec::feed(const uint8_t *p, size_t n, bool key, const std::function<void(std::shared_ptr<Pic>)> &out)
{
    if (!mft) return false;
    if (!ready && !key) return false;
    nal.clear();
    if (key) nal = head;
    for (size_t i = 0; i + 4 <= n;) {
        size_t l = (size_t)p[i] << 24 | p[i + 1] << 16 | p[i + 2] << 8 | p[i + 3];
        if (l > n - i - 4) return false;
        nal.insert(nal.end(), sc, sc + 4);
        nal.insert(nal.end(), p + i + 4, p + i + 4 + l);
        i += 4 + l;
    }
    ready = true;
    IMFMediaBuffer *mb = nullptr;
    IMFSample *s = nullptr;
    if (FAILED(MFCreateMemoryBuffer((DWORD)nal.size(), &mb))) return false;
    BYTE *d = nullptr;
    mb->Lock(&d, nullptr, nullptr);
    memcpy(d, nal.data(), nal.size());
    mb->Unlock();
    mb->SetCurrentLength((DWORD)nal.size());
    MFCreateSample(&s);
    s->AddBuffer(mb);
    s->SetSampleTime(t);
    s->SetSampleDuration(166667);
    t += 166667;
    HRESULT r = mft->ProcessInput(0, s, 0);
    s->Release();
    mb->Release();
    if (FAILED(r) && r != MF_E_NOTACCEPTING) {
        shut();
        return false;
    }
    for (;;) {
        MFT_OUTPUT_STREAM_INFO si = {};
        mft->GetOutputStreamInfo(0, &si);
        bool own = !(si.dwFlags & (MFT_OUTPUT_STREAM_PROVIDES_SAMPLES | MFT_OUTPUT_STREAM_CAN_PROVIDE_SAMPLES));
        MFT_OUTPUT_DATA_BUFFER o = {};
        IMFSample *os = nullptr;
        if (own) {
            IMFMediaBuffer *ob = nullptr;
            DWORD sz = si.cbSize ? si.cbSize : (DWORD)(pitch * rows * 3 / 2);
            if (FAILED(MFCreateSample(&os)) || FAILED(MFCreateMemoryBuffer(sz, &ob))) {
                if (os) os->Release();
                return false;
            }
            os->AddBuffer(ob);
            ob->Release();
            o.pSample = os;
        }
        DWORD st = 0;
        r = mft->ProcessOutput(0, 1, &o, &st);
        if (o.pEvents) o.pEvents->Release();
        if (r == MF_E_TRANSFORM_STREAM_CHANGE) {
            if (o.pSample) o.pSample->Release();
            if (!pick()) {
                shut();
                return false;
            }
            continue;
        }
        if (FAILED(r)) {
            if (o.pSample) o.pSample->Release();
            if (r == MF_E_TRANSFORM_NEED_MORE_INPUT) return true;
            shut();
            return false;
        }
        IMFMediaBuffer *b = nullptr;
        if (o.pSample && SUCCEEDED(o.pSample->ConvertToContiguousBuffer(&b))) {
            BYTE *q = nullptr;
            DWORD len = 0;
            if (SUCCEEDED(b->Lock(&q, nullptr, &len))) {
                int wide = w & ~1, tall = h & ~1;
                if ((size_t)len >= (size_t)pitch * rows * 3 / 2 && cx + wide <= pitch && cy + tall <= rows) {
                    auto pc = std::make_shared<Pic>();
                    pc->w = wide;
                    pc->h = tall;
                    pc->pitch = wide;
                    pc->full = full;
                    pc->y.resize((size_t)wide * tall);
                    pc->c.resize((size_t)wide * tall / 2);
                    for (int y = 0; y < tall; y++) memcpy(&pc->y[(size_t)y * wide], q + (size_t)(y + cy) * pitch + cx, wide);
                    const BYTE *cb = q + (size_t)pitch * rows;
                    for (int y = 0; y < tall / 2; y++) memcpy(&pc->c[(size_t)y * wide], cb + (size_t)(y + cy / 2) * pitch + cx, wide);
                    out(pc);
                }
                b->Unlock();
            }
            b->Release();
        }
        if (o.pSample) o.pSample->Release();
    }
}
