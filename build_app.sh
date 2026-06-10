#!/bin/bash
# 构建 V2Do.app：swift build → 组装 bundle → ad-hoc 签名
# 产物：dist/V2Do.app
set -euo pipefail
cd "$(dirname "$0")"

echo "==> swift build -c release"
swift build -c release

APP=dist/V2Do.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp .build/release/V2Do "$APP/Contents/MacOS/V2Do"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/icon.icns "$APP/Contents/Resources/icon.icns"
cp Resources/menubar-idle.png Resources/menubar-recording.png "$APP/Contents/Resources/"

# 优先用固定自签证书（签名身份稳定，重新打包不会丢「辅助功能」授权）；
# 证书不存在时回退 ad-hoc（每次签名都变，授权会失效）
if security find-identity -p codesigning -v | grep -q "V2Do Dev"; then
    codesign --force --sign "V2Do Dev" "$APP"
    echo "==> 已用固定证书 V2Do Dev 签名"
else
    codesign --force --sign - "$APP"
    echo "==> 警告：未找到 V2Do Dev 证书，已回退 ad-hoc 签名（辅助功能授权会失效）"
fi

echo "==> 完成：$APP"
echo "    首次运行请依次授权：麦克风 / 提醒事项 / 辅助功能"
echo "    open $APP"
