#!/bin/zsh
# Host test: a client calls the exported symbol; expect the formatted message on stderr and SIGABRT.
set -uo pipefail
cd "${0:A:h}/.."
zsh build.sh host >/dev/null
T=build/hosttest; mkdir -p $T
cat > $T/c.c <<'C'
void f(const char*, ...) __asm__("__ZNSt3__122__libcpp_verbose_abortEPKcz") __attribute__((noreturn));
int main(void){ f("zircon test %d %s", 42, "ok"); }
C
xcrun clang -target arm64-apple-macos13 -o $T/c $T/c.c build/host/ZirconLibcxxCompat.framework/ZirconLibcxxCompat -Wl,-rpath,@executable_path/../host
mkdir -p build/host && ( cd $T && ./c 2> err.txt ); rc=$?
msg=$(cat $T/err.txt)
echo "exit=$rc stderr=[$msg]"
[[ $rc -eq 134 && $msg == "zircon test 42 ok" ]] && echo PASS || { echo FAIL; exit 1; }
