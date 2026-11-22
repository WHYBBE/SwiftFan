#!/usr/bin/env bash
# 安装 root 风扇写入 Helper（需输入管理员密码）
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

LABEL="me.whynbnb.SwiftFan.helper"
INSTALL="/Library/PrivilegedHelperTools/me.whynbnb.SwiftFan.helper"
PLIST="/Library/LaunchDaemons/me.whynbnb.SwiftFan.helper.plist"
SOCK="/var/run/swiftfan.sock"

echo "→ Building release binaries..."
swift build -c release --product SwiftFanHelper || { echo "build failed" >&2; exit 1; }
swift build -c release --product SwiftFan || { echo "build failed" >&2; exit 1; }

HELPER="$ROOT/.build/release/SwiftFanHelper"
if [[ ! -x "$HELPER" ]]; then
  echo "Helper binary not found: $HELPER" >&2
  exit 1
fi

TMP_PLIST="$(mktemp)"
cat > "$TMP_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>${LABEL}</string>
	<key>ProgramArguments</key>
	<array>
		<string>${INSTALL}</string>
		<string>daemon</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<true/>
	<key>StandardErrorPath</key>
	<string>/var/log/me.whynbnb.SwiftFan.helper.err.log</string>
	<key>StandardOutPath</key>
	<string>/var/log/me.whynbnb.SwiftFan.helper.out.log</string>
</dict>
</plist>
EOF

# 一次性认证，避免每条 sudo 各自等待
echo "→ 需要管理员权限，请输入密码（只需一次）..."
if ! sudo -v; then
  echo "授权失败或被取消" >&2
  rm -f "$TMP_PLIST"
  exit 1
fi
( while true; do sudo -n true 2>/dev/null; sleep 50; kill -0 "$$" 2>/dev/null || exit; done ) &
SUDO_KEEPER=$!
trap 'kill $SUDO_KEEPER 2>/dev/null || true' EXIT

echo "→ Installing ${LABEL} ..."
sudo mkdir -p /Library/PrivilegedHelperTools
sudo cp "$HELPER" "$INSTALL"
sudo chmod 755 "$INSTALL"
sudo chown root:wheel "$INSTALL"
sudo cp "$TMP_PLIST" "$PLIST"
sudo chmod 644 "$PLIST"
sudo chown root:wheel "$PLIST"

sudo launchctl bootout "system/${LABEL}" 2>/dev/null || true
sudo rm -f "$SOCK" 2>/dev/null || true
sudo launchctl bootstrap system "$PLIST"
sudo launchctl enable "system/${LABEL}"
sudo launchctl kickstart -k "system/${LABEL}"

rm -f "$TMP_PLIST"

echo "→ Waiting for socket..."
for _ in $(seq 1 40); do
  if [[ -S "$SOCK" ]]; then
    echo "✓ Helper running at $SOCK"
    "$INSTALL" PING 2>/dev/null | head -1 || true
    exit 0
  fi
  sleep 0.15
done

echo "已安装但 socket 未就绪，查看日志：" >&2
echo "  sudo tail -f /var/log/me.whynbnb.SwiftFan.helper.err.log" >&2
exit 1
