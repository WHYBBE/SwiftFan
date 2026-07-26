#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "→ Building SwiftFan + Helper (release)..."
swift build -c release --product SwiftFan
swift build -c release --product SwiftFanHelper

BIN="$ROOT/.build/release/SwiftFan"
if [[ ! -x "$BIN" ]]; then
  echo "Build failed: binary not found at $BIN" >&2
  exit 1
fi

if [[ -S /var/run/swiftfan.sock ]]; then
  echo "→ Helper socket OK (/var/run/swiftfan.sock)"
else
  echo "→ Helper 未运行：写风扇需先 ./scripts/install-helper.sh"
fi

echo "→ Running $BIN"
exec "$BIN"
