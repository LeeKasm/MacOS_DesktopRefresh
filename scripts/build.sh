#!/bin/bash
set -Eeuo pipefail
trap 'echo "::error::第 $LINENO 行执行失败: $BASH_COMMAND"' ERR
cd "$(dirname "$0")/.."
mkdir -p build dist
xcodebuild -version
sw_vers
export HOMEBREW_NO_AUTO_UPDATE=1
command -v xcodegen || brew install xcodegen
xcodegen --version
plutil -lint App/*.plist Extension/*.plist App/*.entitlements Extension/*.entitlements
xcodegen generate
xcodebuild -project DesktopRefresh.xcodeproj -scheme DesktopRefresh \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$PWD/build/Derived" ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO build
app=build/Derived/Build/Products/Release/DesktopRefresh.app
ext="$app/Contents/PlugIns/RefreshFinder.appex"
for exe in "$ext/Contents/MacOS/RefreshFinder" "$app/Contents/MacOS/DesktopRefresh"; do
  lipo -info "$exe"
  lipo "$exe" -verify_arch arm64 x86_64
done
plutil -p "$ext/Contents/Info.plist"
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  codesign --force --sign - --entitlements Extension/Extension.entitlements "$ext"
  codesign --force --sign - --entitlements App/App.entitlements "$app"
else
  bash scripts/sign-local.sh "$app"
fi
for bundle in "$ext" "$app"; do
  codesign -dv --verbose=4 "$bundle"
  codesign --verify --all-architectures --strict --verbose=4 "$bundle"
done
codesign --verify --deep --strict --verbose=4 "$app"
# 运行实际签名后的程序，测试失败时不生成安装包。
"$app/Contents/MacOS/DesktopRefresh" --test
ditto -c -k --keepParent "$app" dist/DesktopRefresh.zip
unzip -tq dist/DesktopRefresh.zip
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
ditto "$app" "$stage/DesktopRefresh.app"
ln -s /Applications "$stage/Applications"
hdiutil create -ov -volname DesktopRefresh -srcfolder "$stage" -fs HFS+ -format UDZO dist/DesktopRefresh.dmg
hdiutil verify dist/DesktopRefresh.dmg
(cd dist && shasum -a 256 DesktopRefresh.{zip,dmg} > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
