#!/bin/bash
set -euo pipefail
app=${1:?Missing app path}
root="$(cd "$(dirname "$0")/.." && pwd)"
id=$(security find-identity -p codesigning | awk -F '"' '$2=="AttachedRefresh Local Development" {print $1}' | awk '{print $2}' | sort -u)
if ! [[ "$id" =~ ^[0-9A-Fa-f]{40}$ ]]; then
    echo "请在登录钥匙串中配置唯一的 AttachedRefresh Local Development 签名身份。" >&2
    exit 1
fi
ext="$app/Contents/PlugIns/RefreshFinder.appex"
codesign --force --timestamp=none --sign "$id" --entitlements "$root/Extension/Extension.entitlements" "$ext"
codesign --force --timestamp=none --sign "$id" --entitlements "$root/App/App.entitlements" "$app"
codesign --verify --deep --strict --all-architectures "$app"
codesign --verify -R="identifier \"io.github.leekasm.AttachedRefresh\" and certificate leaf = H\"$id\"" "$app"
