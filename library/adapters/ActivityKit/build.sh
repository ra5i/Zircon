#!/bin/zsh
# Build ZirconActivityKitCompat.framework (arm64).
# Usage: zsh build.sh [device|simulator]   (default: device)
set -euo pipefail
cd "${0:A:h}"
VARIANT=${1:-device}
case $VARIANT in
  device)    SDKNAME=iphoneos;        TARGET=arm64-apple-ios16.1 ;;
  simulator) SDKNAME=iphonesimulator; TARGET=arm64-apple-ios16.1-simulator ;;
  *) echo "usage: build.sh [device|simulator]"; exit 2 ;;
esac
SDK=$(xcrun --sdk $SDKNAME --show-sdk-path)
OUT=build/$VARIANT/ZirconActivityKitCompat.framework
rm -rf build/$VARIANT && mkdir -p $OUT build/$VARIANT/obj

M='$s11ActivityKit0A0C06ZirconaB6CompatE'   # (extension in ZirconActivityKitCompat):ActivityKit.Activity
C='$s23ZirconActivityKitCompat0B7ContentV'  # ZirconActivityKitCompat.ActivityContent
# ours -> exported ActivityKit name (ZIR-LDR-0001, the 9 missing strong symbols)
ALIASES=(
  "_${M}15_zircon_request10attributes7content8pushTypeACyxGx_AD0A7ContentVy0K5StateQzGAA04PushJ0VSgtKFZ"  '_$s11ActivityKit0A0C7request10attributes7content8pushTypeACyxGx_AA0A7ContentVy0H5StateQzGAA04PushG0VSgtKFZ'
  "_${M}14_zircon_updateyyAD0A7ContentVy0G5StateQzGYaFTu"                                                '_$s11ActivityKit0A0C6updateyyAA0A7ContentVy0D5StateQzGYaFTjTu'
  "_${M}14_zircon_update_18alertConfigurationyAD0A7ContentVy0I5StateQzG_AA05AlertH0VSgtYaFTu"           '_$s11ActivityKit0A0C6update_18alertConfigurationyAA0A7ContentVy0F5StateQzG_AA05AlertE0VSgtYaFTjTu'
  "_${M}11_zircon_end_15dismissalPolicyyAD0A7ContentVy0I5StateQzGSg_AA0a11UIDismissalH0VtYaFTu"         '_$s11ActivityKit0A0C3end_15dismissalPolicyyAA0A7ContentVy0F5StateQzGSg_AA0a11UIDismissalE0VtYaFTjTu'
  "_${M}15_zircon_contentAD0A7ContentVy0G5StateQzGvg"                                                    '_$s11ActivityKit0A0C7contentAA0A7ContentVy0D5StateQzGvgTj'
  "_zircon_activitystate_stale_case"                                                                     '_$s11ActivityKit0A5StateO5staleyA2CmFWC'
  "_${C}5state9staleDate14relevanceScoreACyxGx_10Foundation0H0VSgSdtcfC"                                 '_$s11ActivityKit0A7ContentV5state9staleDate14relevanceScoreACyxGx_10Foundation0F0VSgSdtcfC'
  "_${C}5statexvg"                                                                                       '_$s11ActivityKit0A7ContentV5statexvg'
  "_${C}Mn"                                                                                              '_$s11ActivityKit0A7ContentVMn'
  "_${C}Ma"                                                                                              '_$s11ActivityKit0A7ContentVMa'
  # Activity.contentUpdates / ContentUpdates (iOS 16.2), used by Gemini
  '_$s11ActivityKit0A0C06ZirconaB6CompatE01_C14ContentUpdatesV17makeAsyncIteratorAF0I0Vyx__GyF'  '_$s11ActivityKit0A0C14ContentUpdatesV17makeAsyncIteratorAE0G0Vyx__GyF'
  '_$s11ActivityKit0A0C06ZirconaB6CompatE01_C14ContentUpdatesV8IteratorVMn'                      '_$s11ActivityKit0A0C14ContentUpdatesV8IteratorVMn'
  '_$s11ActivityKit0A0C06ZirconaB6CompatE01_C14ContentUpdatesV8IteratorVyx__GScIADMc'            '_$s11ActivityKit0A0C14ContentUpdatesV8IteratorVyx__GScIAAMc'
  '_$s11ActivityKit0A0C06ZirconaB6CompatE01_C14ContentUpdatesVMn'                                '_$s11ActivityKit0A0C14ContentUpdatesVMn'
  "_${M}22_zircon_contentUpdatesAcDE01_c7ContentG0Vyx_Gvg"  '_$s11ActivityKit0A0C14contentUpdatesAC07ContentD0Vyx_GvgTj'
  # Activity.pushToStartToken / pushToStartTokenUpdates (iOS 17.2), used by Gemini
  "_${M}24_zircon_pushToStartToken10Foundation4DataVSgvgZ"  '_$s11ActivityKit0A0C16pushToStartToken10Foundation4DataVSgvgZ'
  "_${M}31_zircon_pushToStartTokenUpdatesAC04PushiJ0Vyx_GvgZ"  '_$s11ActivityKit0A0C23pushToStartTokenUpdatesAC04PushfG0Vyx_GvgZ'
)
LINK=()
for ((i=1; i<=${#ALIASES[@]}; i+=2)); do LINK+=(-Xlinker -alias -Xlinker "${ALIASES[i]}" -Xlinker "${ALIASES[i+1]}"); done

xcrun clang -target $TARGET -isysroot $SDK -O2 -fvisibility=hidden -c Sources/state_case.c -o build/$VARIANT/obj/state_case.o
xcrun swiftc -target $TARGET -sdk $SDK -module-name ZirconActivityKitCompat -parse-as-library -O \
  -emit-library -o $OUT/ZirconActivityKitCompat \
  -Xlinker -install_name -Xlinker @rpath/ZirconActivityKitCompat.framework/ZirconActivityKitCompat \
  -Xlinker -weak_framework -Xlinker ActivityKit \
  "${LINK[@]}" Sources/ZirconActivityKitCompat.swift build/$VARIANT/obj/state_case.o

cat > $OUT/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.zircon.ZirconActivityKitCompat</string>
<key>CFBundleExecutable</key><string>ZirconActivityKitCompat</string>
<key>CFBundleName</key><string>ZirconActivityKitCompat</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>16.1</string>
</dict></plist>
PL
codesign -f -s - $OUT/ZirconActivityKitCompat
echo "built $OUT"
