#!/bin/zsh
# Build ZirconiOS164Compat.framework.  Usage: zsh build.sh [device|simulator]
set -euo pipefail
cd "${0:A:h}"
V=${1:-device}
case $V in
  device)    SN=iphoneos;        T=arm64-apple-ios16.1 ;;
  simulator) SN=iphonesimulator; T=arm64-apple-ios16.1-simulator ;;
esac
S=$(xcrun --sdk $SN --show-sdk-path)
O=build/$V/ZirconiOS164Compat.framework; rm -rf build/$V; mkdir -p $O build/$V/obj
P='$s18ZirconiOS164Compat'; V7='$s7SwiftUI4ViewP18ZirconiOS164CompatE'
ALIASES=(
  '_$s7SwiftUI17ButtonBorderShapeV18ZirconiOS164CompatE14_zircon_circleACvgZ'                            '_$s7SwiftUI17ButtonBorderShapeV6circleACvgZ'
  '_$s7SwiftUI19UIHostingControllerC18ZirconiOS164CompatE23_zircon_safeAreaRegionsAA04SafejK0Vvs'          '_$s7SwiftUI19UIHostingControllerC15safeAreaRegionsAA04SafefG0Vvs'
  "_${P}20ScrollBounceBehaviorV11basedOnSizeACvgZ"                                                         '_$s7SwiftUI20ScrollBounceBehaviorV11basedOnSizeACvgZ'
  "_${P}20ScrollBounceBehaviorVMa"                                                                         '_$s7SwiftUI20ScrollBounceBehaviorVMa'
  "_${P}33PresentationBackgroundInteractionV7enabledACvgZ"                                                 '_$s7SwiftUI33PresentationBackgroundInteractionV7enabledACvgZ'
  "_${P}33PresentationBackgroundInteractionVMa"                                                            '_$s7SwiftUI33PresentationBackgroundInteractionVMa'
  "_${V7}28_zircon_scrollBounceBehavior_4axesQrAD06ScrolliJ0V_AA4AxisO3SetVtF"                            '_$s7SwiftUI4ViewPAAE20scrollBounceBehavior_4axesQrAA06ScrolleF0V_AA4AxisO3SetVtF'
  "_${V7}28_zircon_scrollBounceBehavior_4axesQrAD06ScrolliJ0V_AA4AxisO3SetVtFQOMQ"                        '_$s7SwiftUI4ViewPAAE20scrollBounceBehavior_4axesQrAA06ScrolleF0V_AA4AxisO3SetVtFQOMQ'
  "_${V7}30_zircon_presentationBackgroundyQrqd__AA10ShapeStyleRd__lF"                                      '_$s7SwiftUI4ViewPAAE22presentationBackgroundyQrqd__AA10ShapeStyleRd__lF'
  "_${V7}30_zircon_presentationBackgroundyQrqd__AA10ShapeStyleRd__lFQOMQ"                                  '_$s7SwiftUI4ViewPAAE22presentationBackgroundyQrqd__AA10ShapeStyleRd__lFQOMQ'
  "_${V7}41_zircon_presentationBackgroundInteractionyQrAD012PresentationiJ0VF"                             '_$s7SwiftUI4ViewPAAE33presentationBackgroundInteractionyQrAA012PresentationeF0VF'
  "_${V7}41_zircon_presentationBackgroundInteractionyQrAD012PresentationiJ0VFQOMQ"                         '_$s7SwiftUI4ViewPAAE33presentationBackgroundInteractionyQrAA012PresentationeF0VFQOMQ'
  '_zircon_MADimFlashingLightsEnabled'                                                                     '_MADimFlashingLightsEnabled'
)
LINK=(); for ((i=1; i<=${#ALIASES[@]}; i+=2)); do LINK+=(-Xlinker -alias -Xlinker "${ALIASES[i]}" -Xlinker "${ALIASES[i+1]}"); done
xcrun clang -target $T -isysroot $S -O2 -fobjc-arc -fvisibility=hidden -c Sources/objc_additions.m -o build/$V/obj/objc_additions.o
xcrun swiftc -target $T -sdk $S -module-name ZirconiOS164Compat -parse-as-library -enable-library-evolution -O \
  -emit-library -o $O/ZirconiOS164Compat \
  -Xlinker -install_name -Xlinker @rpath/ZirconiOS164Compat.framework/ZirconiOS164Compat \
  -Xlinker -weak_framework -Xlinker WebKit -Xlinker -weak_framework -Xlinker Metal -Xlinker -weak_framework -Xlinker MetricKit \
  -framework MediaAccessibility "${LINK[@]}" Sources/SwiftUI164.swift build/$V/obj/objc_additions.o
cat > $O/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.zircon.ZirconiOS164Compat</string>
<key>CFBundleExecutable</key><string>ZirconiOS164Compat</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>16.1</string>
</dict></plist>
PL
codesign -f -s - $O/ZirconiOS164Compat
echo "built $O"
