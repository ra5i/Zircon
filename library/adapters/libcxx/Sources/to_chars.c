// std::to_chars(char*, char*, double, chars_format, int precision) — the precision
// overload of floating-point to_chars, exported by libc++ from iOS 16.3 onward.
// Formatting goes through snprintf in the "C" locale's format: the results match
// libc++ for scientific, fixed, hex and general with an explicit precision.
#include <errno.h>
#include <stdio.h>
#include <string.h>

typedef struct { char *ptr; int ec; } zr_to_chars_result;   // std::to_chars_result
enum { ZR_SCIENTIFIC = 1, ZR_FIXED = 2, ZR_HEX = 4, ZR_GENERAL = 3 };  // std::chars_format

__attribute__((visibility("default")))
zr_to_chars_result zircon_to_chars_double_prec(char *first, char *last, double value, int fmt, int precision)
    __asm__("__ZNSt3__18to_charsEPcS0_dNS_12chars_formatEi");

zr_to_chars_result zircon_to_chars_double_prec(char *first, char *last, double value, int fmt, int precision) {
    const char *f = fmt == ZR_SCIENTIFIC ? "%.*e" : fmt == ZR_FIXED ? "%.*f" : fmt == ZR_HEX ? "%.*a" : "%.*g";
    if (precision < 0) precision = 6;
    size_t room = (size_t)(last - first);
    char small[512];
    int n = snprintf(small, sizeof small, f, precision, value);
    zr_to_chars_result r = {last, EOVERFLOW};
    if (n < 0) return r;
    if ((size_t)n < sizeof small) {
        if ((size_t)n > room) return r;
        memcpy(first, small, (size_t)n);
    } else {
        // Very long fixed output (large magnitude with high precision): format in place.
        if ((size_t)n >= room) {
            if ((size_t)n > room) return r;
        }
        char tmp[(size_t)n + 1];
        snprintf(tmp, (size_t)n + 1, f, precision, value);
        memcpy(first, tmp, (size_t)n);
    }
    // libc++ writes hex without the "0x" prefix.
    if (fmt == ZR_HEX) {
        char *p = first; if (*p == '-') p++;
        if (p[0] == '0' && (p[1] == 'x' || p[1] == 'X')) { memmove(p, p + 2, (size_t)(first + n - (p + 2))); n -= 2; }
    }
    r.ptr = first + n; r.ec = 0;
    return r;
}
