#!/bin/bash
# Stops claude-borders and removes the binary and LaunchAgent. Config files are kept.
LABEL="io.github.berengerelagrange.claude-borders"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist" "$HOME/.local/bin/claude-borders"
echo "claude-borders removed. Config kept in ~/.config/borders/ (delete claude-colors.conf and claude-status.conf if you want)."
echo "You can also remove its entry from System Settings > Privacy & Security > Accessibility."
