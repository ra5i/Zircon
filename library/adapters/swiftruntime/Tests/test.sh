#!/bin/zsh
# Differential test of ZirconSwiftRuntimeCompat against the native macOS Swift
# runtime (which exports both the iOS 18 names and the older ones).
set -euo pipefail
HERE=${0:A:h}; MOD=${HERE:h}
zsh $MOD/build.sh host >/dev/null
T=$MOD/build/host/test; mkdir -p $T
S=$(xcrun --sdk macosx --show-sdk-path)
xcrun swiftc -target arm64-apple-macos14 -sdk $S -parse-as-library -module-name ztest \
  -emit-library $HERE/ztest.swift -o $T/libztest.dylib
xcrun clang -target arm64-apple-macos14 -isysroot $S -O0 $HERE/test.c \
  -L$T -lztest -L/usr/lib/swift -lswiftCore -Wl,-rpath,/usr/lib/swift -o $T/test
DYLD_LIBRARY_PATH=$T $T/test $MOD/build/host/ZirconSwiftRuntimeCompat.framework/ZirconSwiftRuntimeCompat $T/libztest.dylib
