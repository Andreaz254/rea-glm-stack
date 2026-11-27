#!/usr/bin/env bash
# Removes the rotator, venv, keys and launcher. Leaves apt packages alone.
set -uo pipefail
SUDO=""; [ "$(id -u)" -ne 0 ] && SUDO="sudo"
STACK_DIR="${REA_STACK_DIR:-$HOME/.config/rea-glm-stack}"
rea-stack stop 2>/dev/null || true
rm -rf "$STACK_DIR"
$SUDO rm -f /usr/local/bin/rea-stack /usr/local/bin/frida /usr/local/bin/frida-ps /usr/local/bin/frida-trace /usr/local/bin/objection
read -rp "Also npm-uninstall opencode-ai and rea-agents? [y/N] " a
[ "${a:-n}" = y ] && $SUDO npm uninstall -g opencode-ai rea-agents
echo "Done. ~/.config/opencode/opencode.json was left in place (backups: opencode.json.bak.*)."
