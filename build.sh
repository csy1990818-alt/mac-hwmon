#!/bin/bash
# 一键构建「硬件监控.app」
set -e
cd "$(dirname "$0")"

APP="硬件监控.app"
BIN="hwmon-mac"

echo "[1/4] 编译传感器层"
clang -O2 -c sensors.c -o sensors.o

echo "[2/4] 编译界面"
swiftc -O main.swift sensors.o -o "$BIN" \
    -framework Cocoa -framework IOKit -framework CoreFoundation

echo "[3/4] 生成图标"
if [ ! -f AppIcon.icns ] || [ icongen.swift -nt AppIcon.icns ]; then
    swiftc -O icongen.swift -o icongen -framework Cocoa
    rm -rf AppIcon.iconset && mkdir -p AppIcon.iconset
    ./icongen 16   AppIcon.iconset/icon_16x16.png
    ./icongen 32   AppIcon.iconset/icon_16x16@2x.png
    ./icongen 32   AppIcon.iconset/icon_32x32.png
    ./icongen 64   AppIcon.iconset/icon_32x32@2x.png
    ./icongen 128  AppIcon.iconset/icon_128x128.png
    ./icongen 256  AppIcon.iconset/icon_128x128@2x.png
    ./icongen 256  AppIcon.iconset/icon_256x256.png
    ./icongen 512  AppIcon.iconset/icon_256x256@2x.png
    ./icongen 512  AppIcon.iconset/icon_512x512.png
    ./icongen 1024 AppIcon.iconset/icon_512x512@2x.png
    iconutil -c icns AppIcon.iconset -o AppIcon.icns
fi

echo "[4/4] 打包 .app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$BIN"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>硬件监控</string>
    <key>CFBundleDisplayName</key><string>硬件监控</string>
    <key>CFBundleIdentifier</key><string>local.hwmon.mac</string>
    <key>CFBundleVersion</key><string>1.3</string>
    <key>CFBundleShortVersionString</key><string>1.3</string>
    <key>CFBundleExecutable</key><string>hwmon-mac</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
</dict>
</plist>
PLIST

echo "完成: $(pwd)/$APP"

# ./build.sh install  —— 同时装到「应用程序」
if [ "$1" = "install" ]; then
    echo "[安装] 复制到 /Applications"
    pkill -x hwmon-mac 2>/dev/null || true
    sleep 1
    rm -rf "/Applications/$APP"
    cp -R "$APP" /Applications/
    echo "已安装，可从「应用程序」或聚焦搜索启动"
fi
