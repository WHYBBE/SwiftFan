#!/usr/bin/env bash
# 安装 root 风扇写入 Helper（需输入管理员密码）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "→ Building release binaries..."
swift build -c release --product SwiftFanHelper
swift build -c release --product SwiftFan

HELPER="$ROOT/.build/release/SwiftFanHelper"
LABEL="me.whynbnb.SwiftFan.helper"
INSTALL="/Library/PrivilegedHelperTools/me.whynbnb.SwiftFan.helper"
PLIST="/Library/LaunchDaemons/me.whynbnb.SwiftFan.helper.plist"
SOCK="/var/run/swiftfan.sock"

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

echo "→ Installing with sudo..."
sudo mkdir -p /Library/PrivilegedHelperTools
sudo cp "$HELPER" "$INSTALL"
sudo chmod 755 "$INSTALL"
sudo chown root:wheel "$INSTALL"
sudo cp "$TMP_PLIST" "$PLIST"
sudo chmod 644 "$PLIST"
sudo chown root:wheel "$PLIST"
sudo launchctl bootout "system/${LABEL}" 2>/dev/null || true
sudo launchctl bootstrap system "$PLIST"
sudo launchctl enable "system/${LABEL}"
sudo launchctl kickstart -k "system/${LABEL}"
rm -f "$TMP_PLIST"

echo "→ Waiting for socket..."
for i in $(seq 1 20); do
  if [[ -S "$SOCK" ]]; then
    echo "✓ Helper running at $SOCK"
    echo "  Test: echo PING | nc -U $SOCK"
    # quick test via helper CLI if possible
    if "$INSTALL" PING 2>/dev/null | head -1; then
      true
    fi
    exit 0
  fi
  sleep 0.15
done

echo "Installed but socket not ready. Check: sudo tail -f /var/log/me.whynbnb.SwiftFan.helper.err.log" >&2
exit 1
