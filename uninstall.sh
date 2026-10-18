#!/usr/bin/env bash
# uninstall.sh – Remove disco completely.
#
# curl -fsSL https://raw.githubusercontent.com/sann2sh/disco/main/uninstall.sh | bash

set -euo pipefail

GREEN='\033[0;32m'; BOLD='\033[1m'; NC='\033[0m'
info() { echo -e "${GREEN}[✓]${NC} $*"; }

echo -e "${BOLD}Uninstalling disco…${NC}"

systemctl --user stop    disco.service 2>/dev/null && info "Service stopped"   || true
systemctl --user disable disco.service 2>/dev/null && info "Service disabled"  || true
systemctl --user daemon-reload

loginctl disable-linger "$USER" 2>/dev/null || true
info "Linger disabled"


rm -f  "$HOME/.config/systemd/user/disco.service" && info "Service file removed"
rm -rf "$HOME/.local/lib/disco"                   && info "Library removed"
rm -f  "$HOME/.local/bin/disco"                   && info "Launcher removed"
rm -f  "$HOME/.local/bin/disco-toggle"            && info "Toggle launcher removed"

# Remove GNOME keyboard shortcut if present
if command -v gsettings >/dev/null 2>&1; then
    python3 - << 'REMOVE_SHORTCUT' 2>/dev/null || true
import subprocess, ast

try:
    raw = subprocess.check_output(['gsettings', 'get', 'org.gnome.settings-daemon.plugins.media-keys', 'custom-keybindings']).decode().strip()
    bindings = ast.literal_eval(raw) if raw != '@as []' else []
    remaining = []
    for path in bindings:
        schema = f'org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:{path}'
        try:
            curr_name = subprocess.check_output(['gsettings', 'get', schema, 'name']).decode().strip().strip("'")
            curr_cmd = subprocess.check_output(['gsettings', 'get', schema, 'command']).decode().strip().strip("'")
            if curr_name == 'Toggle disco' or 'disco toggle' in curr_cmd:
                subprocess.run(['gsettings', 'reset-recursively', schema], check=False)
                continue
        except Exception:
            pass
        remaining.append(path)

    if len(remaining) != len(bindings):
        subprocess.run(['gsettings', 'set', 'org.gnome.settings-daemon.plugins.media-keys', 'custom-keybindings', str(remaining)], check=True)
except Exception:
    pass
REMOVE_SHORTCUT
    info "Keyboard shortcut removed"
fi

sudo rm -f /etc/udev/rules.d/99-asus-kbd-brightness.rules
sudo udevadm control --reload-rules && sudo udevadm trigger
info "udev rule removed"

echo -e "\n${GREEN}✓ disco uninstalled.${NC}"
