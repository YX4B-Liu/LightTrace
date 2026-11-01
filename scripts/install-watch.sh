#!/bin/bash
#
# 构建并安装「光迹」手表 App 到已配对的 Apple Watch。
#
# 用法：
#   ./scripts/install-watch.sh                # 自动找第一台 Apple Watch
#   ./scripts/install-watch.sh <device-id>    # 指定 devicectl 设备 ID
#
# 前提（缺一不可）：
#   1. 手表已与 iPhone 配对，且 iPhone 就在附近；
#   2. 手表已开启「开发者模式」并已解锁（设置 → 隐私与安全性 → 开发者模式）；
#   3. 手表放在充电器上，靠近这台 Mac；
#   4. Personal Team 签名有效期只有 7 天，过期需要重跑。
#
set -euo pipefail
cd "$(dirname "$0")/.."

DEV_ID="${1:-}"
if [ -z "$DEV_ID" ]; then
  DEV_ID=$(xcrun devicectl list devices 2>/dev/null \
    | grep -i 'watch' \
    | grep -oE '[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}' \
    | head -1)
fi

if [ -z "$DEV_ID" ]; then
  echo "✗ 没找到已配对的 Apple Watch。请在 Xcode → Window → Devices and Simulators 里确认。"
  exit 1
fi

echo "→ 目标手表：$DEV_ID"

echo "→ 检查设备准备状态…"
if ! xcrun devicectl device info details --device "$DEV_ID" 2>/dev/null | grep -q "ddiServicesAvailable: true"; then
  echo "⚠︎ 开发者镜像还没挂上（ddiServicesAvailable = false）。"
  echo "  请：解锁手表 → 放充电器 → 靠近 Mac → iPhone 解锁，然后重新运行本脚本。"
fi

echo "→ 构建 watchOS 真机版本…"
xcodebuild -project LightTrace.xcodeproj \
  -scheme "LightTrace Watch" \
  -destination 'generic/platform=watchOS' \
  -derivedDataPath build/watch-install \
  build | tail -3

APP="build/watch-install/Build/Products/Debug-watchos/LightTrace Watch.app"
if [ ! -d "$APP" ]; then
  echo "✗ 没找到构建产物：$APP"
  exit 1
fi

echo "→ 安装到手表…"
xcrun devicectl device install app --device "$DEV_ID" "$APP"
echo "✓ 完成。手表主屏上应出现「光迹」。"
