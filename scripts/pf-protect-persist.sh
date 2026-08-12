#!/usr/bin/env bash
# One-time (sudo) install of a LaunchDaemon that re-applies pf-protect.sh's
# anchor on every boot. pf rules already survive sleep/wake on their own —
# the only gap is a full reboot, which resets pf to macOS's default ruleset
# and drops our custom anchor. This closes that gap so the lab's exposure
# backstop never needs a manual `make pf-protect` (and its interactive
# sudo/admin-on-demand step) again after this one install.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LABEL="com.groundzero.pf-protect"
PLIST="/Library/LaunchDaemons/${LABEL}.plist"

if [ "${1:-}" = "--remove" ]; then
  sudo launchctl bootout system "$PLIST" 2>/dev/null || true
  sudo rm -f "$PLIST"
  echo "removed the persistent pf-protect LaunchDaemon."
  echo "(rules currently loaded are untouched — run 'make pf-unprotect' to drop those too)"
  exit 0
fi

sudo tee "$PLIST" >/dev/null <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>${LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${HERE}/pf-protect.sh</string>
  </array>
  <key>RunAtLoad</key><true/>
</dict>
</plist>
EOF

sudo launchctl bootstrap system "$PLIST"
echo "installed — pf-protect now re-applies itself on every boot."
echo "verify any time: sudo pfctl -a floci.groundzero -s rules"
echo "to undo: make pf-protect-persist ARGS=--remove"
