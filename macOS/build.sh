#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
OUT="$PWD/build"
mkdir -p "$OUT"
STAGE=$(mktemp -d "$OUT/.cpurez.XXXXXXXX")
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/CPU-reZ.app"
RES="$APP/Contents/Resources"
MAC="$APP/Contents/MacOS"
mkdir -p "$MAC" "$RES/Source/macOS/Resources"
SIGN_IDENTITY=${CODESIGN_IDENTITY:-}
if [ -z "$SIGN_IDENTITY" ]; then
    SIGN_IDENTITY=$(security find-identity -v -p codesigning | awk -F '"' '/^[[:space:]]*[0-9]+\)/ { print $2; exit }')
fi
SIGN_IDENTITY=${SIGN_IDENTITY:--}

# The universal app deliberately does not require SME or the build host's ISA.
for ARCH in arm64 x86_64; do
    xcrun swiftc -O -swift-version 5 -target "$ARCH-apple-macos14.0" \
        -import-objc-header macOS/Sources/References.h -I CPU-reZ \
        -framework AppKit -framework UniformTypeIdentifiers -framework ServiceManagement \
        macOS/Sources/*.swift -o "$STAGE/app-$ARCH"
done
xcrun lipo -create "$STAGE/app-arm64" "$STAGE/app-x86_64" -output "$MAC/CPU-reZ"
xcrun clang -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -O3 -ffp-contract=off \
    -Wall -Wextra -ICPU-reZ macOS/Sources/BenchDriver.c legacy-v1/cpuz_bench_neon.c \
    -o "$RES/rez_bench"
for BINARY in "$MAC/CPU-reZ" "$RES/rez_bench"; do
    ARCHES=$(xcrun lipo -archs "$BINARY")
    for ARCH in arm64 x86_64; do
        case " $ARCHES " in
            *" $ARCH "*) ;;
            *) printf 'Missing %s: %s\n' "$ARCH" "$BINARY" >&2; exit 1 ;;
        esac
    done
done
codesign --force --sign "$SIGN_IDENTITY" "$RES/rez_bench"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>CPU-reZ</string>
<key>CFBundleDisplayName</key><string>CPU-reZ</string>
<key>CFBundleIdentifier</key><string>local.cpu-rez.mac</string>
<key>CFBundleExecutable</key><string>CPU-reZ</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1.0</string>
<key>CFBundleVersion</key><string>5</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHumanReadableCopyright</key><string>CPU-reZ contributors. AGPL-3.0. Community macOS interface.</string>
</dict></plist>
PLIST

xcrun swiftc macOS/Resources/Icon.swift -o "$STAGE/make-icon"
"$STAGE/make-icon" "$STAGE/icon.png"
mkdir -p "$STAGE/AppIcon.iconset"
for SIZE in 16 32 128 256 512; do
    sips -z "$SIZE" "$SIZE" "$STAGE/icon.png" --out "$STAGE/AppIcon.iconset/icon_${SIZE}x${SIZE}.png" >/dev/null
done
# Explicit filenames avoid shell ambiguity around the @2x suffix.
for PAIR in '16 32' '32 64' '128 256' '256 512' '512 1024'; do
    set -- $PAIR
    sips -z "$2" "$2" "$STAGE/icon.png" --out "$STAGE/AppIcon.iconset/icon_${1}x${1}@2x.png" >/dev/null
done
iconutil -c icns "$STAGE/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"


if [ "$SIGN_IDENTITY" != "-" ]; then
    mkdir -p "$APP/Contents/Library/LaunchDaemons"
    xcrun clang -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -O2 -Wall -Wextra \
        macOS/Sources/PowerMetricsHelper.c -o "$MAC/CPU-reZAdmin"
    cp macOS/Resources/local.cpu-rez.mac.admin.plist "$APP/Contents/Library/LaunchDaemons/"
    codesign --force --sign "$SIGN_IDENTITY" --identifier local.cpu-rez.mac.admin "$MAC/CPU-reZAdmin"
    plutil -insert CPUReZFrequencyHelper -bool true "$APP/Contents/Info.plist"
else
    printf '%s\n' 'Ad-hoc build: privileged frequency sampling disabled.'
fi

# Only include the sources needed for this target. Never copy previous builds.
cp LICENSE README.md "$RES/Source/"
mkdir -p "$RES/Source/CPU-reZ" "$RES/Source/legacy-v1"
cp CPU-reZ/cpuz_bench_ref.h CPU-reZ/cpuz_bench_neon.h "$RES/Source/CPU-reZ/"
cp legacy-v1/cpuz_bench_neon.c legacy-v1/cpuz_bench_neon.h "$RES/Source/legacy-v1/"
cp -R macOS/Sources macOS/Tests "$RES/Source/macOS/"
cp macOS/Resources/*.swift macOS/Resources/*.plist "$RES/Source/macOS/Resources/"
cp macOS/*.sh macOS/*.md "$RES/Source/macOS/"
codesign --force --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
if [ -e "$OUT/CPU-reZ.app" ]; then
    mv "$OUT/CPU-reZ.app" "$STAGE/previous.app"
fi
if ! mv "$APP" "$OUT/CPU-reZ.app"; then
    if [ -d "$STAGE/previous.app" ]; then mv "$STAGE/previous.app" "$OUT/CPU-reZ.app"; fi
    exit 1
fi
printf 'Built: %s\n' "$OUT/CPU-reZ.app"
