#pragma once
#include <winsock2.h>
#include "dec.h"
#include <windows.h>
#include <d2d1_1.h>
#include <d3d11.h>
#include <dwrite.h>
#include <dxgi1_3.h>

enum Face { Head, Body, Small, Icon, Big, Tiny };

class Gfx {
public:
    ~Gfx() { drop(); }
    bool up(HWND w);
    void drop();
    void size(int w, int h, float dpi);
    void pic(const Pic &p);
    void wipe() { tw = 0; }
    bool begin(uint32_t bg);
    void video(const RECT &r);
    void open();
    bool end();
    float text(const std::wstring &s, Face f, float x, float y, float w, uint32_t c, int al = 0, bool dry = false, float a = 1);
    float wide(const std::wstring &s, Face f);
    void mid(const std::wstring &s, Face f, D2D1_RECT_F r, uint32_t c, float a = 1);
    void box(D2D1_RECT_F r, float rad, uint32_t c, float a = 1);
    void edge(D2D1_RECT_F r, float rad, uint32_t c, float a = 1);
    void spin(float x, float y, float rad, float ang, uint32_t c);
    void pushfx(float a, float s, float cx, float cy);
    void popfx();
    bool fluent = false;

private:
    bool back();
    IDWriteTextLayout *lay(const std::wstring &s, Face f, float w, int al);
    ID3D11Device *dev = nullptr;
    ID3D11DeviceContext *ctx = nullptr;
    IDXGISwapChain1 *sw = nullptr;
    ID3D11RenderTargetView *rtv = nullptr;
    ID3D11VertexShader *vs = nullptr;
    ID3D11PixelShader *ps = nullptr;
    ID3D11SamplerState *smp = nullptr;
    ID3D11Buffer *cbuf = nullptr;
    ID3D11RasterizerState *ras = nullptr;
    ID3D11Texture2D *ty = nullptr, *tc = nullptr;
    ID3D11ShaderResourceView *vy = nullptr, *vc = nullptr;
    ID2D1Factory1 *fac = nullptr;
    ID2D1Device *d2 = nullptr;
    ID2D1DeviceContext *dc = nullptr;
    ID2D1Bitmap1 *bmp = nullptr;
    ID2D1SolidColorBrush *br = nullptr;
    IDWriteFactory *dw = nullptr;
    IDWriteTextFormat *fmt[6] = {};
    int tw = 0, th = 0, pw = 0, ph = 0;
    float dpi = 96;
    bool full = true, hw = true;
};
