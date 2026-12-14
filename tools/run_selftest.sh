#!/usr/bin/env bash
# 本机自检（Linux 或 macOS 都能跑）：
#   1. 校验 pbxproj 引用完整、文件齐全、构建阶段覆盖全部源文件
#   2. 用 Swift 工具链把非 UI 层编译并跑解码/格式化/错误文案测试
#
# 不替代 Xcode 构建（SwiftUI 层需要 Apple SDK），但能在没有 Xcode 的机器上
# 抓出绝大多数语法与类型错误。
set -euo pipefail

cd "$(dirname "$0")/.."

SWIFTC="${SWIFTC:-swiftc}"
if ! command -v "$SWIFTC" >/dev/null 2>&1; then
  echo "找不到 swiftc。装一个 Swift 工具链，或用 SWIFTC=/path/to/swiftc 指定。"
  exit 1
fi

echo "== 1. 工程结构校验 =="
python3 tools/validate_project.py

echo
echo "== 2. 语法解析 =="
fail=0
while IFS= read -r f; do
  if ! "$SWIFTC" -parse "$f"; then
    echo "  ✗ $f"
    fail=1
  fi
done < <(find Monitor -name '*.swift' | sort)
if [ "$fail" -ne 0 ]; then
  echo "语法解析失败"
  exit 1
fi
echo "  ✓ 全部 .swift 解析通过"

echo
echo "== 3. 解码与纯函数测试 =="
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cp tools/DecodeSelfTest.swift "$TMP/main.swift"
"$SWIFTC" -swift-version 5 \
  Monitor/Models/Models.swift \
  Monitor/Networking/APIClient.swift \
  Monitor/Support/Formatters.swift \
  "$TMP/main.swift" \
  -o "$TMP/selftest"

echo
echo "== 4. 真实后端联调（可选）=="
BASE="${MONITOR_BASE:-http://127.0.0.1:8420}"
TOKENS="${MONITOR_TOKENS:-$HOME/server-monitor/tokens.json}"
if [ -f "$TOKENS" ] && curl -sf -o /dev/null --max-time 3 "$BASE/api/v1/health"; then
  mkdir -p "$TMP/live"
  cp tools/LiveClientTest.swift "$TMP/live/main.swift"
  "$SWIFTC" -swift-version 5 \
    Monitor/Models/Models.swift \
    Monitor/Networking/APIClient.swift \
    Monitor/Support/Formatters.swift \
    "$TMP/live/main.swift" \
    -o "$TMP/livebin"
  "$TMP/livebin" "$BASE" "$TOKENS"
else
  echo "  跳过：后端不可达（$BASE）或读不到 $TOKENS"
fi
"$TMP/selftest"

echo
echo "== 4. 真实后端联调（可选）=="
BASE="${MONITOR_BASE:-http://127.0.0.1:8420}"
TOKENS="${MONITOR_TOKENS:-$HOME/server-monitor/tokens.json}"
if [ -f "$TOKENS" ] && curl -sf -o /dev/null --max-time 3 "$BASE/api/v1/health"; then
  mkdir -p "$TMP/live"
  cp tools/LiveClientTest.swift "$TMP/live/main.swift"
  "$SWIFTC" -swift-version 5 \
    Monitor/Models/Models.swift \
    Monitor/Networking/APIClient.swift \
    Monitor/Support/Formatters.swift \
    "$TMP/live/main.swift" \
    -o "$TMP/livebin"
  "$TMP/livebin" "$BASE" "$TOKENS"
else
  echo "  跳过：后端不可达（$BASE）或读不到 $TOKENS"
fi
