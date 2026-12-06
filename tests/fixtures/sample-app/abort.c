// Sample 1.2 imports std::__libcpp_verbose_abort from libc++, which iOS 16.1 lacks,
// so Zircon patches it without a profile.
extern void _ZNSt3__122__libcpp_verbose_abortEPKcz(const char *, ...);
int main(int argc, char **argv) {
    if (argc > 5) _ZNSt3__122__libcpp_verbose_abortEPKcz("%s", argv[0]);
    return 0;
}
