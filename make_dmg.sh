#!/bin/bash
# 打包 DMG：先跑 build_app.sh 产出 dist/V2Do.app，再装进拖拽安装式 DMG
# 产物：dist/V2Do-<版本号>.dmg
set -euo pipefail
cd "$(dirname "$0")"

./build_app.sh

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" dist/V2Do.app/Contents/Info.plist)
DMG="dist/V2Do-${VERSION}.dmg"
STAGING=$(mktemp -d)

# 布局：app + 指向 /Applications 的替身（经典拖拽安装）
cp -R dist/V2Do.app "$STAGING/V2Do.app"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG"
hdiutil create -volname "V2Do" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGING"

echo "==> 完成：$DMG（$(du -h "$DMG" | cut -f1)）"