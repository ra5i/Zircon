#pragma once
#include "core.h"

struct Out { std::wstring id, name; };

class Audio {
public:
    ~Audio() { stop(); }
    void play(const std::wstring &id, bool wifi);
    void stop();
    void feed(const uint8_t *p, size_t n);
    void look(int &ms, double &loud, int &cuts, bool &good);
    static std::vector<Out> all();

private:
    void run();
    bool turn();
    void take(int32_t *o, size_t n);
    static const size_t SZ = 1 << 16;
    std::vector<int32_t> ring = std::vector<int32_t>(SZ);
    size_t rd = 0, wr = 0, lead = 2000;
    bool on = false;
    int peak = 0, cut = 0;
    std::mutex lk;
    std::thread th;
    std::atomic<bool> end{false}, ok{false};
    std::wstring want;
};
