#include <initguid.h>
#include "gfx.h"
#include <d2d1_1helper.h>
#include <cmath>
#include <cstring>
#include <d3dcompiler.h>

template <class T> static void off(T *&p)
{
    if (p) p->Release();
    p = nullptr;
}

static const char *src =
    "struct V { float4 p : SV_Position; float2 t : TEXCOORD; };"
    "V vs(uint i : SV_VertexID) { V o; o.t = float2((i << 1) & 2, i & 2); o.p = float4(o.t * float2(2, -2) + float2(-1, 1), 0, 1); return o; }"
    "Texture2D y : register(t0); Texture2D c : register(t1); SamplerState s : register(s0); cbuffer k : register(b0) { float4 q; };"
    "float4 ps(V v) : SV_Target { float l = (y.SampleBias(s, v.t, -0.4).r - q.x) * q.y; float2 u = (c.SampleBias(s, v.t, -0.4).rg - q.w) * q.z;"
    "return float4(saturate(float3(l + 1.5748 * u.y, l - 0.1873 * u.x - 0.4681 * u.y, l + 1.8556 * u.x)), 1); }";

bool Gfx::up(HWND w)
{
    drop();
    UINT fl = D3D11_CREATE_DEVICE_BGRA_SUPPORT;
    D3D_FEATURE_LEVEL lv[] = {D3D_FEATURE_LEVEL_11_0, D3D_FEATURE_LEVEL_10_1, D3D_FEATURE_LEVEL_10_0};
    if (FAILED(D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, fl, lv, 3, D3D11_SDK_VERSION, &dev, nullptr, &ctx)) &&
        FAILED(D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, fl, lv, 3, D3D11_SDK_VERSION, &dev, nullptr, &ctx))) return false;
    IDXGIDevice1 *xd = nullptr;
    IDXGIAdapter *ad = nullptr;
    IDXGIFactory2 *xf = nullptr;
    dev->QueryInterface(IID_PPV_ARGS(&xd));
    xd->SetMaximumFrameLatency(1);
    xd->GetAdapter(&ad);
    ad->GetParent(IID_PPV_ARGS(&xf));
    DXGI_SWAP_CHAIN_DESC1 sd = {};
    sd.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    sd.SampleDesc.Count = 1;
    sd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    sd.BufferCount = 2;
    sd.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
    sd.Scaling = DXGI_SCALING_NONE;
    HRESULT r = xf->CreateSwapChainForHwnd(dev, w, &sd, nullptr, nullptr, &sw);
    if (FAILED(r)) {
        sd.SwapEffect = DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL;
        r = xf->CreateSwapChainForHwnd(dev, w, &sd, nullptr, nullptr, &sw);
    }
    if (SUCCEEDED(r)) xf->MakeWindowAssociation(w, DXGI_MWA_NO_ALT_ENTER);
    off(xf);
    off(ad);
    if (SUCCEEDED(r)) r = D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, &fac);
    if (SUCCEEDED(r)) r = fac->CreateDevice(xd, &d2);
    off(xd);
    if (SUCCEEDED(r)) r = d2->CreateDeviceContext(D2D1_DEVICE_CONTEXT_OPTIONS_NONE, &dc);
    if (SUCCEEDED(r)) r = dc->CreateSolidColorBrush(D2D1::ColorF(0xFFFFFF), &br);
    if (SUCCEEDED(r)) r = DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory), (IUnknown **)&dw);
    if (FAILED(r)) return false;
    dc->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
    IDWriteFontCollection *fc = nullptr;
    BOOL has = FALSE;
    UINT32 ix = 0;
    if (SUCCEEDED(dw->GetSystemFontCollection(&fc))) fc->FindFamilyName(L"Segoe Fluent Icons", &ix, &has);
    off(fc);
    fluent = has;
    const wchar_t *ic = has ? L"Segoe Fluent Icons" : L"Segoe MDL2 Assets", *ui = L"Segoe UI";
    struct { const wchar_t *n; DWRITE_FONT_WEIGHT w; float z; } fs[6] = {{ui, DWRITE_FONT_WEIGHT_SEMI_BOLD, 14}, {ui, DWRITE_FONT_WEIGHT_NORMAL, 13},
        {ui, DWRITE_FONT_WEIGHT_NORMAL, 12}, {ic, DWRITE_FONT_WEIGHT_NORMAL, 16}, {ic, DWRITE_FONT_WEIGHT_NORMAL, 28}, {ic, DWRITE_FONT_WEIGHT_BOLD, 8}};
    for (int i = 0; i < 6; i++)
        if (FAILED(dw->CreateTextFormat(fs[i].n, nullptr, fs[i].w, DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_STRETCH_NORMAL, fs[i].z, L"", &fmt[i]))) return false;
    ID3DBlob *a = nullptr, *b = nullptr;
    size_t sl = strlen(src);
    if (FAILED(D3DCompile(src, sl, nullptr, nullptr, nullptr, "vs", "vs_4_0", 0, 0, &a, nullptr)) ||
        FAILED(D3DCompile(src, sl, nullptr, nullptr, nullptr, "ps", "ps_4_0", 0, 0, &b, nullptr))) return false;
    dev->CreateVertexShader(a->GetBufferPointer(), a->GetBufferSize(), nullptr, &vs);
    dev->CreatePixelShader(b->GetBufferPointer(), b->GetBufferSize(), nullptr, &ps);
    off(a);
    off(b);
    D3D11_SAMPLER_DESC md = {};
    md.Filter = D3D11_FILTER_MIN_MAG_MIP_LINEAR;
    md.AddressU = md.AddressV = md.AddressW = D3D11_TEXTURE_ADDRESS_CLAMP;
    md.MaxLOD = D3D11_FLOAT32_MAX;
    dev->CreateSamplerState(&md, &smp);
    D3D11_BUFFER_DESC bd = {16, D3D11_USAGE_DEFAULT, D3D11_BIND_CONSTANT_BUFFER, 0, 0, 0};
    dev->CreateBuffer(&bd, nullptr, &cbuf);
    D3D11_RASTERIZER_DESC rd = {};
    rd.FillMode = D3D11_FILL_SOLID;
    rd.CullMode = D3D11_CULL_NONE;
    rd.DepthClipEnable = TRUE;
    dev->CreateRasterizerState(&rd, &ras);
    return vs && ps && smp && cbuf && back();
}

void Gfx::drop()
{
    if (dc) dc->SetTarget(nullptr);
    if (ctx) ctx->ClearState();
    for (auto &f : fmt) off(f);
    off(dw);
    off(br);
    off(bmp);
    off(dc);
    off(d2);
    off(fac);
    off(vy);
    off(vc);
    off(ty);
    off(tc);
    off(ras);
    off(cbuf);
    off(smp);
    off(ps);
    off(vs);
    off(rtv);
    off(sw);
    if (ctx) ctx->Flush();
    off(ctx);
    off(dev);
    tw = th = 0;
}

bool Gfx::back()
{
    ID3D11Texture2D *t = nullptr;
    IDXGISurface *s = nullptr;
    HRESULT r = sw->GetBuffer(0, IID_PPV_ARGS(&t));
    if (SUCCEEDED(r)) r = dev->CreateRenderTargetView(t, nullptr, &rtv);
    off(t);
    if (SUCCEEDED(r)) r = sw->GetBuffer(0, IID_PPV_ARGS(&s));
    D2D1_BITMAP_PROPERTIES1 p = {};
    p.pixelFormat = {DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_IGNORE};
    p.dpiX = p.dpiY = dpi;
    p.bitmapOptions = D2D1_BITMAP_OPTIONS_TARGET | D2D1_BITMAP_OPTIONS_CANNOT_DRAW;
    if (SUCCEEDED(r)) r = dc->CreateBitmapFromDxgiSurface(s, &p, &bmp);
    off(s);
    if (FAILED(r)) return false;
    dc->SetTarget(bmp);
    dc->SetDpi(dpi, dpi);
    DXGI_SWAP_CHAIN_DESC1 d;
    sw->GetDesc1(&d);
    pw = (int)d.Width;
    ph = (int)d.Height;
    return true;
}

void Gfx::size(int w, int h, float d)
{
    if (!sw || w < 1 || h < 1 || (w == pw && h == ph && d == dpi && rtv)) return;
    dpi = d;
    dc->SetTarget(nullptr);
    off(bmp);
    off(rtv);
    ctx->ClearState();
    ctx->Flush();
    if (SUCCEEDED(sw->ResizeBuffers(0, w, h, DXGI_FORMAT_UNKNOWN, 0))) back();
}

void Gfx::pic(const Pic &p)
{
    if (!dev) return;
    if (p.w != tw || p.h != th) {
        off(vy);
        off(vc);
        off(ty);
        off(tc);
        tw = th = 0;
        D3D11_TEXTURE2D_DESC d = {};
        d.Width = p.w;
        d.Height = p.h;
        d.MipLevels = 0;
        d.ArraySize = 1;
        d.Format = DXGI_FORMAT_R8_UNORM;
        d.SampleDesc.Count = 1;
        d.BindFlags = D3D11_BIND_SHADER_RESOURCE | D3D11_BIND_RENDER_TARGET;
        d.MiscFlags = D3D11_RESOURCE_MISC_GENERATE_MIPS;
        if (FAILED(dev->CreateTexture2D(&d, nullptr, &ty))) return;
        d.Width /= 2;
        d.Height /= 2;
        d.Format = DXGI_FORMAT_R8G8_UNORM;
        if (FAILED(dev->CreateTexture2D(&d, nullptr, &tc)) || FAILED(dev->CreateShaderResourceView(ty, nullptr, &vy)) ||
            FAILED(dev->CreateShaderResourceView(tc, nullptr, &vc))) return;
        tw = p.w;
        th = p.h;
    }
    full = p.full;
    ctx->UpdateSubresource(ty, 0, nullptr, p.y.data(), p.pitch, 0);
    ctx->UpdateSubresource(tc, 0, nullptr, p.c.data(), p.pitch, 0);
    ctx->GenerateMips(vy);
    ctx->GenerateMips(vc);
}

bool Gfx::begin(uint32_t bg)
{
    if (!rtv) return false;
    float c[4] = {(bg >> 16 & 255) / 255.f, (bg >> 8 & 255) / 255.f, (bg & 255) / 255.f, 1};
    ctx->ClearRenderTargetView(rtv, c);
    return true;
}

void Gfx::video(const RECT &r)
{
    if (!tw || !vy || !vc) return;
    float k[4] = {full ? 0 : 16 / 255.f, full ? 1 : 255 / 219.f, full ? 1 : 255 / 224.f, 128 / 255.f};
    ctx->UpdateSubresource(cbuf, 0, nullptr, k, 0, 0);
    D3D11_VIEWPORT v = {(float)r.left, (float)r.top, (float)(r.right - r.left), (float)(r.bottom - r.top), 0, 1};
    ctx->RSSetViewports(1, &v);
    ctx->RSSetState(ras);
    ctx->OMSetRenderTargets(1, &rtv, nullptr);
    ctx->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
    ctx->IASetInputLayout(nullptr);
    ctx->VSSetShader(vs, nullptr, 0);
    ctx->PSSetShader(ps, nullptr, 0);
    ID3D11ShaderResourceView *s[2] = {vy, vc};
    ctx->PSSetShaderResources(0, 2, s);
    ctx->PSSetSamplers(0, 1, &smp);
    ctx->PSSetConstantBuffers(0, 1, &cbuf);
    ctx->Draw(3, 0);
    ID3D11ShaderResourceView *z[2] = {};
    ctx->PSSetShaderResources(0, 2, z);
}

void Gfx::open() { dc->BeginDraw(); }

bool Gfx::end()
{
    HRESULT r = dc->EndDraw();
    HRESULT q = sw->Present(1, 0);
    return SUCCEEDED(r) && q != DXGI_ERROR_DEVICE_REMOVED && q != DXGI_ERROR_DEVICE_RESET;
}

IDWriteTextLayout *Gfx::lay(const std::wstring &s, Face f, float w, int al)
{
    IDWriteTextLayout *l = nullptr;
    if (FAILED(dw->CreateTextLayout(s.c_str(), (UINT32)s.size(), fmt[f], w, 2000, &l))) return nullptr;
    l->SetTextAlignment(al == 1 ? DWRITE_TEXT_ALIGNMENT_CENTER : DWRITE_TEXT_ALIGNMENT_LEADING);
    return l;
}

float Gfx::text(const std::wstring &s, Face f, float x, float y, float w, uint32_t c, int al, bool dry, float a)
{
    auto *l = lay(s, f, w, al);
    if (!l) return 0;
    if (al == 2) l->SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
    DWRITE_TEXT_METRICS m;
    l->GetMetrics(&m);
    if (!dry) {
        br->SetColor(D2D1::ColorF(c, a));
        dc->DrawTextLayout({x, y}, l, br, al == 2 ? D2D1_DRAW_TEXT_OPTIONS_CLIP : D2D1_DRAW_TEXT_OPTIONS_NONE);
    }
    l->Release();
    return m.height;
}

float Gfx::wide(const std::wstring &s, Face f)
{
    auto *l = lay(s, f, 2000, 0);
    if (!l) return 0;
    DWRITE_TEXT_METRICS m;
    l->GetMetrics(&m);
    l->Release();
    return m.widthIncludingTrailingWhitespace;
}

void Gfx::mid(const std::wstring &s, Face f, D2D1_RECT_F r, uint32_t c, float a)
{
    float h = text(s, f, r.left, 0, r.right - r.left, c, 1, true);
    text(s, f, r.left, r.top + (r.bottom - r.top - h) / 2, r.right - r.left, c, 1, false, a);
}

void Gfx::box(D2D1_RECT_F r, float rad, uint32_t c, float a)
{
    br->SetColor(D2D1::ColorF(c, a));
    dc->FillRoundedRectangle({r, rad, rad}, br);
}

void Gfx::edge(D2D1_RECT_F r, float rad, uint32_t c, float a)
{
    br->SetColor(D2D1::ColorF(c, a));
    r = {r.left + .5f, r.top + .5f, r.right - .5f, r.bottom - .5f};
    dc->DrawRoundedRectangle({r, rad, rad}, br, 1);
}

void Gfx::spin(float x, float y, float rad, float ang, uint32_t c)
{
    for (int i = 0; i < 8; i++) {
        float t = ang + i * 0.7854f;
        br->SetColor(D2D1::ColorF(c, 0.1f + 0.09f * i));
        dc->FillEllipse({{x + rad * cosf(t), y + rad * sinf(t)}, 1.7f, 1.7f}, br);
    }
}

void Gfx::pushfx(float a, float s, float cx, float cy)
{
    dc->SetTransform(D2D1::Matrix3x2F::Scale(s, s, {cx, cy}));
    dc->PushLayer(D2D1::LayerParameters1(D2D1::InfiniteRect(), nullptr, D2D1_ANTIALIAS_MODE_PER_PRIMITIVE, D2D1::IdentityMatrix(), a, nullptr, D2D1_LAYER_OPTIONS1_NONE), nullptr);
}

void Gfx::popfx()
{
    dc->PopLayer();
    dc->SetTransform(D2D1::Matrix3x2F::Identity());
}
