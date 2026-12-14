#!/bin/bash
# Builds Anchor.app (menu-bar app + privileged helper) with the Command Line Tools.
#
# The helper is FROZEN: Full Disk Access binds to the cdhash of the installed
# /Library/PrivilegedHelperTools/anchord, so recompiling or re-signing it on every
# UI build would void the grant. Resources/anchord.granted is the byte-exact
# authorized binary; ship it verbatim. Delete it (or change helper sources and
# remove build/helper.stamp) only when the helper itself must change.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Anchor"
DIST="dist"
BUILD="build"
APP="$DIST/$APP_NAME.app"
TARGET="arm64-apple-macosx14.0"
SWIFTC="$(xcrun --find swiftc)"
SDK="$(xcrun --show-sdk-path)"

mkdir -p "$BUILD" "$APP/Contents/MacOS" "$APP/Contents/Resources"

HELPER_HASH="$(cat Sources/Helper/main.swift Sources/Shared/Protocol.swift | shasum -a 256 | cut -d' ' -f1)"
STAMP="$BUILD/helper.stamp"
GRANTED="Resources/anchord.granted"

if [ -f "$GRANTED" ]; then
    if [ -f "$STAMP" ] && [ "$(cat "$STAMP")" = "granted $HELPER_HASH" ] \
       && [ -f "$BUILD/anchord" ] && cmp -s "$GRANTED" "$BUILD/anchord"; then
        echo "▸ helper 冻结且未变化：跳过编译、签名与拷贝"
    else
        cp "$GRANTED" "$BUILD/anchord"
        echo "granted $HELPER_HASH" > "$STAMP"
        echo "▸ helper 冻结：原样使用已授权二进制（cdhash 不变）"
    fi
elif [ -f "$STAMP" ] && [ "$(cat "$STAMP")" = "built $HELPER_HASH" ] && [ -f "$BUILD/anchord" ]; then
    echo "▸ helper 源码未变化：跳过编译与签名"
else
    echo "▸ 编译后台服务 anchord（源码已变化，FDA 需重新授权）"
    "$SWIFTC" -swift-version 5 -O -target "$TARGET" -sdk "$SDK" \
        Sources/Shared/Protocol.swift Sources/Helper/main.swift \
        -o "$BUILD/anchord"
    codesign --force --sign - --identifier com.anchor.helper "$BUILD/anchord" >/dev/null 2>&1
    echo "built $HELPER_HASH" > "$STAMP"
fi

echo "▸ 编译主程序 Anchor"
"$SWIFTC" -swift-version 5 -O -target "$TARGET" -sdk "$SDK" \
    -framework AppKit -framework SwiftUI -framework DiskArbitration \
    -framework ServiceManagement -framework Combine \
    Sources/Shared/Protocol.swift Sources/Anchor/*.swift \
    -o "$APP/Contents/MacOS/$APP_NAME"

cp "$BUILD/anchord" "$APP/Contents/MacOS/anchord"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -f Resources/AppIcon.icns ]; then
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

echo "▸ 签名（仅 app 外壳；helper 签名保持原样）"
codesign --force --sign - --identifier com.anchor.app "$APP" >/dev/null 2>&1

echo "✓ 完成：$APP"

INSTALL_APP=0
INSTALL_HELPER=0
for arg in "$@"; do
    case "$arg" in
        --install) INSTALL_APP=1 ;;
        --install-helper) INSTALL_HELPER=1 ;;
    esac
done

if [ "$INSTALL_APP" = 1 ]; then
    # A running instance would keep the old binary and fight the new one over
    # the mount; quit it first, then relaunch.
    pkill -f "/Applications/$APP_NAME.app/Contents/MacOS/$APP_NAME" 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        pgrep -f "/Applications/$APP_NAME.app/Contents/MacOS/$APP_NAME" >/dev/null || break
        sleep 0.3
    done
    rm -rf "/Applications/$APP_NAME.app"
    cp -R "$APP" "/Applications/$APP_NAME.app"
    codesign --force --sign - --identifier com.anchor.app "/Applications/$APP_NAME.app" >/dev/null 2>&1
    open "/Applications/$APP_NAME.app"
    echo "✓ 已安装到 /Applications/$APP_NAME.app（未触碰已安装的 helper）"
fi

if [ "$INSTALL_HELPER" = 1 ]; then
    cat > "$BUILD/install-helper.sh" <<SCRIPT
set -e
mkdir -p /Library/PrivilegedHelperTools
mkdir -p '/Library/Application Support/Anchor'
cp '/Applications/Anchor.app/Contents/MacOS/anchord' /Library/PrivilegedHelperTools/anchord
chown root:wheel /Library/PrivilegedHelperTools/anchord
chmod 755 /Library/PrivilegedHelperTools/anchord
cat > /Library/LaunchDaemons/com.anchor.helper.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>Label</key><string>com.anchor.helper</string>
    <key>ProgramArguments</key><array><string>/Library/PrivilegedHelperTools/anchord</string></array>
    <key>MachServices</key><dict><key>com.anchor.helper</key><true/></dict>
    <key>RunAtLoad</key><false/>
    <key>ProcessType</key><string>Adaptive</string>
    <key>StandardOutPath</key><string>/Library/Application Support/Anchor/helper.out</string>
    <key>StandardErrorPath</key><string>/Library/Application Support/Anchor/helper.err</string>
</dict></plist>
PLIST
chown root:wheel /Library/LaunchDaemons/com.anchor.helper.plist
chmod 644 /Library/LaunchDaemons/com.anchor.helper.plist
echo $(id -u) > '/Library/Application Support/Anchor/owner.uid'
launchctl bootout system/com.anchor.helper 2>/dev/null || true
launchctl bootstrap system /Library/LaunchDaemons/com.anchor.helper.plist
launchctl enable system/com.anchor.helper
echo INSTALL_OK
SCRIPT
    osascript -e "do shell script \"/bin/sh '$PWD/$BUILD/install-helper.sh'\" with administrator privileges"
    echo "✓ helper 已显式重装（同一 cdhash，FDA 记录应继续命中）"
fi