#!/usr/bin/env bash
# XOrigImage 本地一键构建（macOS + Xcode 16+）
#
#   ./scripts/build.sh             iOS Simulator 免签名构建（默认，最快验证能否编译）
#   ./scripts/build.sh --device   真机构建（需先在 Xcode 里改 Bundle ID 并选择 Team）
#   ./scripts/build.sh --open     直接用 Xcode 打开工程
#
# 与 .github/workflows/ios-build.yml 使用同一条 xcodebuild 命令。
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "❌ 需要 macOS + Xcode；当前系统是 $(uname -s)。"
  echo "   仅验证工程结构可执行：python3 scripts/validate_project.py"
  exit 1
fi

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "❌ 未找到 xcodebuild。请安装 Xcode 后执行："
  echo "   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
  exit 1
fi

MODE="simulator"
case "${1:-}" in
  "")          ;;
  --device)    MODE="device" ;;
  --open)      open XOrigImage.xcodeproj; exit 0 ;;
  *) echo "未知参数：$1"; echo "用法：$0 [--device|--open]"; exit 2 ;;
esac

echo "=== Xcode 工具链 ==="
xcodebuild -version
xcrun --show-sdk-version --sdk iphonesimulator

echo
echo "=== 工程结构预检 ==="
python3 scripts/validate_project.py

mkdir -p build
set -o pipefail

if [ "$MODE" = "simulator" ]; then
  echo
  echo "=== 构建：iOS Simulator（免签名） ==="
  xcodebuild \
    -project XOrigImage.xcodeproj \
    -scheme XOrigImage \
    -configuration Debug \
    -sdk iphonesimulator \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath build \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    clean build 2>&1 | tee build/build.log
else
  echo
  echo "=== 构建：iOS 真机（需要签名配置） ==="
  xcodebuild \
    -project XOrigImage.xcodeproj \
    -scheme XOrigImage \
    -configuration Debug \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath build \
    -allowProvisioningUpdates \
    clean build 2>&1 | tee build/build.log
fi

APP=$(find build -path '*/Debug-*' -name 'XOrigImage.app' -type d 2>/dev/null | head -1 || true)
echo
echo "✅ 构建成功"
[ -n "$APP" ] && echo "   产物：$ROOT/$APP"
echo "   日志：$ROOT/build/build.log"
echo
echo "提示：模拟器免签名构建不需要改 Bundle ID；真机运行请先在 Xcode 中把"
echo "      com.example.XOrigImage 与 com.example.XOrigImage.ShareExtension 改成自己的 ID。"
