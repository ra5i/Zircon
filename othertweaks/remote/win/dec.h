#pragma once
#include "core.h"
#include <mfapi.h>
#include <mftransform.h>

struct Pic {
    int w = 0, h = 0, pitch = 0;
    bool full = true;
    Buf y, c;
};

class Dec {
public:
    ~Dec() { shut(); }
    bool open(const zr::Fmt_ &f);
    void shut();
    bool feed(const uint8_t *p, size_t n, bool key, const std::function<void(std::shared_ptr<Pic>)> &out);

private:
    bool pick();
    IMFTransform *mft = nullptr;
    Buf head, nal;
    long long t = 0;
    int w = 0, h = 0, pitch = 0, rows = 0, cx = 0, cy = 0;
    bool full = true, ready = false;
};
