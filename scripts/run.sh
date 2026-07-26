#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "→ Building SwiftFan (release)..."
swift build -c release

BIN="$ROOT/.build/release/SwiftFan"
if [[ ! -x "$BIN" ]]; then
  echo "Build failed: binary not found at $BIN" >&2
  exit 1
fi

# 部分机器写入 SMC 需要 root；默认普通权限运行（可读温度，写风扇可能失败）
if [[ "${1:-}" == "--sudo" ]]; then
  echo "→ Running with sudo (fan write may work on Intel)..."
  exec sudo "$BIN"
else
  echo "→ Running $BIN"
  echo "  Tip: ./scripts/run.sh --sudo  # if fan write is denied"
  exec "$BIN"
fi
