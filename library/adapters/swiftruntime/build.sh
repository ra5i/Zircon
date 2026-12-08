#!/bin/zsh
# Build ZirconSwiftRuntimeCompat.framework.  Usage: zsh build.sh [device|simulator|host]
set -euo pipefail
cd "${0:A:h}"
V=${1:-device}
case $V in
  device)    T=arm64-apple-ios16.1;           S=$(xcrun --sdk iphoneos --show-sdk-path) ;;
  simulator) T=arm64-apple-ios16.1-simulator; S=$(xcrun --sdk iphonesimulator --show-sdk-path) ;;
  host)      T=arm64-apple-macos13;           S=$(xcrun --sdk macosx --show-sdk-path) ;;
  *) echo "usage: build.sh device|simulator|host" >&2; exit 2 ;;
esac
# Generic originals the iOS 16 libswiftCore exports but current SDK stubs omit:
# bound by flat lookup at load time.
PSU=('_$sSa034_makeUniqueAndReserveCapacityIfNotB0yyF' '_$sSa37_appendElementAssumeUniqueAndCapacity_03newB0ySi_xntF' '_$ss12_ArrayBufferV13_copyContents12initializings16IndexingIteratorVyAByxGG_SitSryxG_tF' '_$ss12_ArrayBufferV19_getElementSlowPathyyXlSiF' '_$ss15ContiguousArrayV034_makeUniqueAndReserveCapacityIfNotD0yyF' '_$ss15ContiguousArrayV15reserveCapacityyySiF' '_$ss15ContiguousArrayV36_reserveCapacityAssumingUniqueBuffer8oldCountySi_tF' '_$ss15ContiguousArrayV37_appendElementAssumeUniqueAndCapacity_03newD0ySi_xntF')
O=build/$V/ZirconSwiftRuntimeCompat.framework; rm -rf build/$V; mkdir -p $O build/$V/obj
# ours -> exported Swift runtime name
ALIASES=(
  _zircon_conformsToProtocol2                             _swift_conformsToProtocol2
  _zircon_getOpaqueTypeMetadata2                          _swift_getOpaqueTypeMetadata2
  _zircon_getOpaqueTypeConformance2                       _swift_getOpaqueTypeConformance2
  _zircon_getTypeByMangledNameInContext2                  _swift_getTypeByMangledNameInContext2
  _zircon_getTypeByMangledNameInContextInMetadataState2   _swift_getTypeByMangledNameInContextInMetadataState2
  _zircon_retain_x8                                       _swift_retain_x8
  _zircon_release_x8                                      _swift_release_x8
  _zircon_willThrowTypedImpl                              _swift_willThrowTypedImpl
  _zircon_coroFrameAlloc                                  _swift_coroFrameAlloc
  _zircon_getExtendedFunctionTypeMetadata                 _swift_getExtendedFunctionTypeMetadata
  _zircon_getAssociatedTypeWitness                        _swift_getAssociatedTypeWitness
  _zircon_getAssociatedConformanceWitness                 _swift_getAssociatedConformanceWitness
  _zircon_retain_x1                                      _swift_retain_x1
  _zircon_retain_x2                                      _swift_retain_x2
  _zircon_retain_x3                                      _swift_retain_x3
  _zircon_retain_x4                                      _swift_retain_x4
  _zircon_retain_x5                                      _swift_retain_x5
  _zircon_retain_x6                                      _swift_retain_x6
  _zircon_retain_x7                                      _swift_retain_x7
  _zircon_retain_x9                                      _swift_retain_x9
  _zircon_retain_x10                                     _swift_retain_x10
  _zircon_retain_x11                                     _swift_retain_x11
  _zircon_retain_x12                                     _swift_retain_x12
  _zircon_retain_x13                                     _swift_retain_x13
  _zircon_retain_x14                                     _swift_retain_x14
  _zircon_retain_x15                                     _swift_retain_x15
  _zircon_retain_x19                                     _swift_retain_x19
  _zircon_retain_x20                                     _swift_retain_x20
  _zircon_retain_x21                                     _swift_retain_x21
  _zircon_retain_x22                                     _swift_retain_x22
  _zircon_retain_x23                                     _swift_retain_x23
  _zircon_retain_x24                                     _swift_retain_x24
  _zircon_retain_x25                                     _swift_retain_x25
  _zircon_retain_x26                                     _swift_retain_x26
  _zircon_retain_x27                                     _swift_retain_x27
  _zircon_retain_x28                                     _swift_retain_x28
  _zircon_release_x1                                      _swift_release_x1
  _zircon_release_x2                                      _swift_release_x2
  _zircon_release_x3                                      _swift_release_x3
  _zircon_release_x4                                      _swift_release_x4
  _zircon_release_x5                                      _swift_release_x5
  _zircon_release_x6                                      _swift_release_x6
  _zircon_release_x7                                      _swift_release_x7
  _zircon_release_x9                                      _swift_release_x9
  _zircon_release_x10                                     _swift_release_x10
  _zircon_release_x11                                     _swift_release_x11
  _zircon_release_x12                                     _swift_release_x12
  _zircon_release_x13                                     _swift_release_x13
  _zircon_release_x14                                     _swift_release_x14
  _zircon_release_x15                                     _swift_release_x15
  _zircon_release_x19                                     _swift_release_x19
  _zircon_release_x20                                     _swift_release_x20
  _zircon_release_x21                                     _swift_release_x21
  _zircon_release_x22                                     _swift_release_x22
  _zircon_release_x23                                     _swift_release_x23
  _zircon_release_x24                                     _swift_release_x24
  _zircon_release_x25                                     _swift_release_x25
  _zircon_release_x26                                     _swift_release_x26
  _zircon_release_x27                                     _swift_release_x27
  _zircon_release_x28                                     _swift_release_x28
  _zircon_ps_0                                             '_$sSa034_makeUniqueAndReserveCapacityIfNotB0yyFyXl_Ts5'
  _zircon_ps_1                                             '_$sSa37_appendElementAssumeUniqueAndCapacity_03newB0ySi_xntFyXl_Ts5'
  _zircon_ps_2                                             '_$ss12_ArrayBufferV13_copyContents12initializings16IndexingIteratorVyAByxGG_SitSryxG_tFyXl_Ts5'
  _zircon_ps_3                                             '_$ss12_ArrayBufferV19_getElementSlowPathyyXlSiFyXl_Ts5'
  _zircon_ps_4                                             '_$ss15ContiguousArrayV034_makeUniqueAndReserveCapacityIfNotD0yyFyXl_Ts5'
  _zircon_ps_5                                             '_$ss15ContiguousArrayV15reserveCapacityyySiFyXl_Ts5'
  _zircon_ps_6                                             '_$ss15ContiguousArrayV36_reserveCapacityAssumingUniqueBuffer8oldCountySi_tFyXl_Ts5'
  _zircon_ps_7                                             '_$ss15ContiguousArrayV37_appendElementAssumeUniqueAndCapacity_03newD0ySi_xntFyXl_Ts5'
)
LINK=(); for x in $PSU; do LINK+=(-Wl,-U,$x); done; for ((i=1; i<=${#ALIASES[@]}; i+=2)); do LINK+=(-Wl,-alias,${ALIASES[i]},${ALIASES[i+1]}); done
xcrun clang -target $T -isysroot $S -c Sources/trampolines.s -o build/$V/obj/trampolines.o
xcrun clang -target $T -isysroot $S -c Sources/prespecializations.s -o build/$V/obj/prespecializations.o
if [[ $V == host ]]; then
  # host-only placeholders (tests only) for generic originals this Mac's runtime
  # no longer exports; the thunks for those are not exercised on the host.
  printf '#include <dlfcn.h>\n#include <stdio.h>\nint main(int c,char**v){void*h=dlopen("/usr/lib/swift/libswiftCore.dylib",1);for(int i=1;i<c;i++)if(!dlsym(h,v[i]+1))puts(v[i]);}\n' > build/$V/obj/has.c
  xcrun clang build/$V/obj/has.c -o build/$V/obj/has
  { echo '.text'; echo '.p2align 2'; for x in ${(f)"$(build/$V/obj/has $PSU)"}; do echo ".globl $x"; echo ".weak_definition $x"; echo "$x: brk #1"; done; } > build/$V/obj/hostonly.s
  xcrun clang -target $T -isysroot $S -c build/$V/obj/hostonly.s -o build/$V/obj/hostonly.o
fi
xcrun clang -target $T -isysroot $S -O2 -fvisibility=hidden -c Sources/will_throw.c -o build/$V/obj/will_throw.o
xcrun clang -target $T -isysroot $S -O2 -fvisibility=hidden -c Sources/function_metadata.c -o build/$V/obj/function_metadata.o
xcrun clang -target $T -isysroot $S -O2 -fvisibility=hidden -c Sources/coro_alloc.c -o build/$V/obj/coro_alloc.o
xcrun clang -target $T -isysroot $S -O2 -fvisibility=hidden -Wall -Werror -c Sources/assoc_failure.c -o build/$V/obj/assoc_failure.o
xcrun clang -target $T -isysroot $S -dynamiclib \
  -install_name @rpath/ZirconSwiftRuntimeCompat.framework/ZirconSwiftRuntimeCompat \
  -L$S/usr/lib/swift -lswiftCore "${LINK[@]}" \
  -o $O/ZirconSwiftRuntimeCompat build/$V/obj/trampolines.o build/$V/obj/will_throw.o build/$V/obj/function_metadata.o build/$V/obj/coro_alloc.o build/$V/obj/assoc_failure.o build/$V/obj/prespecializations.o $([[ $V == host ]] && echo build/$V/obj/hostonly.o)
cat > $O/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.zircon.ZirconSwiftRuntimeCompat</string>
<key>CFBundleExecutable</key><string>ZirconSwiftRuntimeCompat</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>16.1</string>
</dict></plist>
PL
codesign -f -s - $O/ZirconSwiftRuntimeCompat
echo "built $O"
