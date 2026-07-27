#!/usr/bin/env bash
# 从 project.yml 生成 Xcode 工程（SPM 源码复用，Xcode 用于 Archive / 发布）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "需要 XcodeGen：brew install xcodegen" >&2
  exit 1
fi

echo "→ Generating SwiftFan.xcodeproj from project.yml..."
xcodegen generate --spec project.yml
echo "✓ Open with: open SwiftFan.xcodeproj"
echo "  Debug:    Scheme SwiftFan → Run"
echo "  Release:  Product → Archive"
