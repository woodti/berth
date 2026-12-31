#!/bin/bash
# 构建 dist/Berth.app（Apple Silicon, macOS 26+）
# 签名：自动检测 Developer ID Application 证书，没有则降级为 ad-hoc（-）。
# 可选环境变量：
#   VERSION=0.1.0
#   FEED_URL=https://woodui.com/berth/appcast.xml
#   UPDATE_PUBLIC_KEY=<ed25519 pubkey>   (默认读取 Resources/update-public-key.txt)
#   NOTARY_PROFILE=<profile>             (设置后会提交 App 公证并 staple)
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
VERSION="${VERSION:-0.1.0}"
DIST="$PWD/dist"
APP="$DIST/Berth.app"

if [[ ! -f Resources/AppIcon.icns && -f scripts/make-icon.swift ]]; then
    swift scripts/make-icon.swift
fi

swift build -c "$CONFIG" --arch arm64 --product Berth
swift build -c "$CONFIG" --arch arm64 --product berth-cli
BIN_DIR="$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp "$BIN_DIR/Berth" "$APP/Contents/MacOS/Berth"
if [[ -f "$BIN_DIR/berth-cli" ]]; then
    cp "$BIN_DIR/berth-cli" "$APP/Contents/Helpers/berth"
    chmod +x "$APP/Contents/Helpers/berth"
fi

if [[ "$CONFIG" == "release" ]]; then
    strip -x "$APP/Contents/MacOS/Berth"
    [[ -f "$APP/Contents/Helpers/berth" ]] && strip -x "$APP/Contents/Helpers/berth"
fi

cp -R Resources/zh-Hans.lproj Resources/en.lproj "$APP/Contents/Resources/"
if [[ -f Resources/AppIcon.icns ]]; then
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

# 自动更新用的 Sparkle：非沙盒应用移除 XPCServices，只留 arm64 与支持语言
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
ditto "$BIN_DIR/Sparkle.framework" "$SPARKLE"
rm -rf "$SPARKLE"/{Headers,PrivateHeaders,Modules,XPCServices} \
    "$SPARKLE"/Versions/B/{Headers,PrivateHeaders,Modules,XPCServices}
find "$SPARKLE" -name '*.lproj' \
    ! -name 'Base.lproj' \
    ! -name 'en.lproj' \
    ! -name 'zh_CN.lproj' \
    -prune -exec rm -rf {} +
for f in Sparkle Autoupdate Updater.app/Contents/MacOS/Updater; do
    if lipo -archs "$SPARKLE/Versions/B/$f" | grep -q x86_64; then
        lipo "$SPARKLE/Versions/B/$f" -thin arm64 -output "$SPARKLE/Versions/B/$f"
    fi
done

FEED_URL="${FEED_URL:-https://dl.woodui.com/berth/appcast.xml}"
if [[ -z "${UPDATE_PUBLIC_KEY:-}" && -f Resources/update-public-key.txt ]]; then
    UPDATE_PUBLIC_KEY="$(tr -d '[:space:]' < Resources/update-public-key.txt)"
fi
UPDATE_PUBLIC_KEY="${UPDATE_PUBLIC_KEY:-}"
if [[ -z "$UPDATE_PUBLIC_KEY" && -n "${NOTARY_PROFILE:-}" ]]; then
    echo "缺少 Resources/update-public-key.txt，发布出去的应用将无法校验更新" >&2
    exit 1
fi

sed -e "s/__VERSION__/$VERSION/g" \
    -e "s|__FEED_URL__|$FEED_URL|g" \
    -e "s|__UPDATE_PUBLIC_KEY__|$UPDATE_PUBLIC_KEY|g" \
    Resources/Info.plist > "$APP/Contents/Info.plist"

if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 'Developer ID Application:' | sed -E 's/.*"([^"]+)".*/\1/' || true)"
fi

if [[ -n "$SIGN_IDENTITY" && "$SIGN_IDENTITY" != "-" ]]; then
    SIGN_ARGS=(--force --options runtime --sign "$SIGN_IDENTITY")
    [[ "$CONFIG" == "release" ]] && SIGN_ARGS+=(--timestamp)
    codesign "${SIGN_ARGS[@]}" "$SPARKLE/Versions/B/Autoupdate"
    codesign "${SIGN_ARGS[@]}" "$SPARKLE/Versions/B/Updater.app"
    codesign "${SIGN_ARGS[@]}" "$SPARKLE"
    [[ -f "$APP/Contents/Helpers/berth" ]] && codesign "${SIGN_ARGS[@]}" "$APP/Contents/Helpers/berth"
    codesign "${SIGN_ARGS[@]}" "$APP"
    echo "签名：$SIGN_IDENTITY (Hardened Runtime)"
else
    codesign --force --sign - "$SPARKLE/Versions/B/Autoupdate"
    codesign --force --sign - "$SPARKLE/Versions/B/Updater.app"
    codesign --force --sign - "$SPARKLE"
    [[ -f "$APP/Contents/Helpers/berth" ]] && codesign --force --sign - "$APP/Contents/Helpers/berth"
    codesign --force --sign - "$APP"
    echo "签名：ad-hoc (-)"
fi
codesign --verify --deep --strict "$APP"

echo "产物：$APP"
du -sh "$APP"
