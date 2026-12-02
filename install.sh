#!/bin/bash
# Builds claude-borders and installs it as a LaunchAgent (starts at login).
set -euo pipefail

LABEL="io.github.berengerelagrange.claude-borders"
BIN="$HOME/.local/bin/claude-borders"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/claude-borders.log"
HERE="$(cd "$(dirname "$0")" && pwd)"

command -v swiftc >/dev/null || { echo "swiftc not found: run 'xcode-select --install' first."; exit 1; }
command -v borders >/dev/null || [ -x /opt/homebrew/bin/borders ] || [ -x /usr/local/bin/borders ] || {
  echo "JankyBorders not found: brew tap FelixKratz/formulae && brew install borders"; exit 1; }

mkdir -p "$HOME/.local/bin" "$HOME/.config/borders" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
echo "Building..."
swiftc -O "$HERE/claude-borders.swift" -o "$BIN"

cat > "$PLIST" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$BIN</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardErrorPath</key><string>$LOG</string>
  <key>StandardOutPath</key><string>$LOG</string>
</dict></plist>
P

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

echo
echo "Installed: $BIN"
echo "Now allow it in System Settings > Privacy & Security > Accessibility"
echo "(called 'Device Control and Data Access' on recent macOS versions): click +, press Cmd+Shift+G,"
echo "paste $BIN and enable the switch. If an older claude-borders entry is listed, remove it first."
echo "Logs: $LOG"
