#!/bin/zsh
set -e
cd ${0:A:h}
O=${1:-../../build/win}; mkdir -p $O
for P in x86_64-w64-mingw32 i686-w64-mingw32; do
  D=$O/${P%%-*}; mkdir -p $D
  $P-windres app.rc -O coff -o $D/app.o
  $P-g++ -std=c++17 -O2 -Wall -municode -mwindows -static -DUNICODE -D_UNICODE -D_WIN32_WINNT=0x0A00 -DNOMINMAX \
    core.cpp dec.cpp snd.cpp gfx.cpp app.cpp $D/app.o -o "$D/Zircon RC.exe" \
    -ld3d11 -ldxgi -ld2d1 -ldwrite -ld3dcompiler_47 -lmfplat -lmfuuid -lole32 -lavrt -lws2_32 -liphlpapi -lbcrypt -lcrypt32 -lcomctl32 -ldwmapi -lshell32 -luuid -lwinmm
done
cp "$O/x86_64/Zircon RC.exe" "$O/Zircon RC.exe"
