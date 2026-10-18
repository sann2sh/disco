#!/usr/bin/env bash
# install.sh – Install disco as a systemd user service.
#
# Curl one-liner (after pushing to GitHub):
#   curl -fsSL https://raw.githubusercontent.com/sann2sh/disco/main/install.sh | bash
#
# Or from a local clone:
#   ./install.sh
#
# Optional: pass custom disco args
#   DISCO_ARGS="--beat --sensitivity 1.2" bash install.sh

set -euo pipefail

# ── Config ────────────────────────────────────────────────────────────────────
GITHUB_USER="sann2sh"     # ← change to your GitHub username before pushing
GITHUB_REPO="disco"
GITHUB_BRANCH="main"
BASE_URL="https://raw.githubusercontent.com/$GITHUB_USER/$GITHUB_REPO/$GITHUB_BRANCH"

DISCO_ARGS="${DISCO_ARGS:---beat}"   # override with env var if needed
DISCO_SHORTCUT="${DISCO_SHORTCUT:-<Control><Alt>d}"  # keyboard shortcut to toggle on/off
INSTALL_DIR="$HOME/.local/lib/disco"
BIN_DIR="$HOME/.local/bin"
SERVICE_DIR="$HOME/.config/systemd/user"

# Source files to fetch
FILES=(disco.py audio.py processor.py keyboard.py config.py
       config.example.json 99-asus-kbd-brightness.rules disco.service)

# ── Colour output ─────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BOLD='\033[1m'; NC='\033[0m'
info()    { echo -e "${GREEN}[✓]${NC} $*"; }
warn()    { echo -e "${YELLOW}[!]${NC} $*"; }
error()   { echo -e "${RED}[✗]${NC} $*"; exit 1; }
section() { echo -e "\n${BOLD}── $* ──────────────────────────────────────────${NC}"; }

echo -e "${BOLD}"
echo "   ██████╗ ██╗███████╗ ██████╗ ██████╗ "
echo "   ██╔══██╗██║██╔════╝██╔════╝██╔═══██╗"
echo "   ██║  ██║██║███████╗██║     ██║   ██║"
echo "   ██║  ██║██║╚════██║██║     ██║   ██║"
echo "   ██████╔╝██║███████║╚██████╗╚██████╔╝"
echo "   ╚═════╝ ╚═╝╚══════╝ ╚═════╝ ╚═════╝ "
echo -e "${NC}   audio-reactive ASUS TUF keyboard backlight\n"

# ── Locate Python & Setup Virtual Environment ────────────────────────────────
section "Setting up Python virtual environment"
SYS_PYTHON=$(command -v python3 2>/dev/null || command -v python 2>/dev/null) \
    || error "Python not found. Install python3 and try again."
PYTHON_VER=$("$SYS_PYTHON" -c "import sys; print('.'.join(map(str,sys.version_info[:2])))")
info "Python $PYTHON_VER at $SYS_PYTHON"
[[ "$PYTHON_VER" < "3.10" ]] && error "Python 3.10+ required (got $PYTHON_VER)"

VENV_DIR="$INSTALL_DIR/venv"
mkdir -p "$INSTALL_DIR"
if [[ ! -d "$VENV_DIR" ]]; then
    "$SYS_PYTHON" -m venv "$VENV_DIR" || error "Failed to create virtual environment. Ensure python3-venv is installed."
    info "Created virtual environment at $VENV_DIR"
fi
VENV_PYTHON="$VENV_DIR/bin/python"

# ── Install Python deps ───────────────────────────────────────────────────────
section "Installing Python dependencies"
"$VENV_PYTHON" -m pip install --quiet --upgrade soundcard numpy \
    || error "pip install failed inside virtual environment."
info "soundcard + numpy ready in venv"

# ── Get disco source files ────────────────────────────────────────────────────
section "Downloading disco"

# If we're running from a local clone that has the files, use them directly.
# Otherwise (curl | bash), download everything from GitHub.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-install.sh}")" 2>/dev/null && pwd || echo "")"

if [[ -f "$SCRIPT_DIR/disco.py" ]]; then
    info "Local source detected – using $SCRIPT_DIR"
    SRC="$SCRIPT_DIR"
else
    info "Downloading from github.com/$GITHUB_USER/$GITHUB_REPO"
    SRC=$(mktemp -d)
    trap 'rm -rf "$SRC"' EXIT
    for f in "${FILES[@]}"; do
        curl -fsSL "$BASE_URL/$f" -o "$SRC/$f" \
            || error "Failed to download $f from $BASE_URL"
    done
    info "Downloaded to $SRC"
fi

# ── Install files ─────────────────────────────────────────────────────────────
section "Installing to $INSTALL_DIR"
mkdir -p "$INSTALL_DIR" "$BIN_DIR"
for f in "${FILES[@]}"; do
    [[ -f "$SRC/$f" ]] && cp "$SRC/$f" "$INSTALL_DIR/"
done
info "Files copied"

# Launcher wrapper in ~/.local/bin
cat > "$BIN_DIR/disco" << WRAPPER
#!/bin/bash
VENV_PYTHON="$VENV_PYTHON"
INSTALL_DIR="$INSTALL_DIR"

ACTION="\${1:-}"
if [[ "\$(basename "\$0")" == "disco-toggle" ]]; then
    ACTION="toggle"
fi

case "\$ACTION" in
    toggle)
        if systemctl --user is-active --quiet disco.service; then
            systemctl --user stop disco.service
            command -v notify-send >/dev/null 2>&1 && notify-send -a "disco" -i "input-keyboard" "disco" "Keyboard reactive lighting: OFF"
            echo "disco service stopped (disabled)."
        else
            systemctl --user start disco.service
            command -v notify-send >/dev/null 2>&1 && notify-send -a "disco" -i "input-keyboard" "disco" "Keyboard reactive lighting: ON"
            echo "disco service started (enabled)."
        fi
        ;;
    start|stop|restart|status)
        systemctl --user "\$1" disco.service
        ;;
    enable)
        systemctl --user enable --now disco.service
        ;;
    disable)
        systemctl --user disable --now disco.service
        ;;
    *)
        exec "\$VENV_PYTHON" "\$INSTALL_DIR/disco.py" "\$@"
        ;;
esac
WRAPPER
chmod +x "$BIN_DIR/disco"
ln -sf "$BIN_DIR/disco" "$BIN_DIR/disco-toggle"
info "Launcher: ~/.local/bin/disco and ~/.local/bin/disco-toggle"

# ── udev rule ─────────────────────────────────────────────────────────────────
section "Installing udev rule (requires sudo)"
sudo cp "$INSTALL_DIR/99-asus-kbd-brightness.rules" /etc/udev/rules.d/
sudo udevadm control --reload-rules
sudo udevadm trigger
info "Non-root sysfs access enabled"

# ── Systemd user service ──────────────────────────────────────────────────────
section "Setting up systemd service"
mkdir -p "$SERVICE_DIR"
sed \
    -e "s|PYTHON_BIN|$VENV_PYTHON|g" \
    -e "s|DISCO_SCRIPT|$INSTALL_DIR/disco.py|g" \
    -e "s|--beat|$DISCO_ARGS|g" \
    "$INSTALL_DIR/disco.service" > "$SERVICE_DIR/disco.service"

systemctl --user daemon-reload
systemctl --user enable disco.service
systemctl --user restart disco.service
info "Service enabled and started"

# ── Keyboard shortcut (GNOME) ────────────────────────────────────────────────
if command -v gsettings >/dev/null 2>&1 && [[ -n "${XDG_CURRENT_DESKTOP:-}" ]] && [[ "$XDG_CURRENT_DESKTOP" =~ GNOME ]]; then
    section "Configuring keyboard shortcut"
    "$VENV_PYTHON" - << SHORTCUT_SETUP || true
import subprocess, ast

def setup_shortcut(name, cmd, binding):
    try:
        raw = subprocess.check_output(['gsettings', 'get', 'org.gnome.settings-daemon.plugins.media-keys', 'custom-keybindings']).decode().strip()
    except Exception:
        return

    bindings = ast.literal_eval(raw) if raw != '@as []' else []
    target_path = None
    for path in bindings:
        schema = f'org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:{path}'
        try:
            curr_name = subprocess.check_output(['gsettings', 'get', schema, 'name']).decode().strip().strip("'")
            curr_cmd = subprocess.check_output(['gsettings', 'get', schema, 'command']).decode().strip().strip("'")
            if curr_name == name or 'disco toggle' in curr_cmd:
                target_path = path
                break
        except Exception:
            continue

    if not target_path:
        i = 0
        while True:
            candidate = f'/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom{i}/'
            if candidate not in bindings:
                target_path = candidate
                break
            i += 1
        bindings.append(target_path)
        subprocess.run(['gsettings', 'set', 'org.gnome.settings-daemon.plugins.media-keys', 'custom-keybindings', str(bindings)], check=True)

    schema = f'org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:{target_path}'
    subprocess.run(['gsettings', 'set', schema, 'name', name], check=True)
    subprocess.run(['gsettings', 'set', schema, 'command', cmd], check=True)
    subprocess.run(['gsettings', 'set', schema, 'binding', binding], check=True)

setup_shortcut('Toggle disco', '$BIN_DIR/disco toggle', '$DISCO_SHORTCUT')
SHORTCUT_SETUP
    info "Shortcut configured: Ctrl + Alt + D ($DISCO_SHORTCUT)"
fi

# ── Done ──────────────────────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}${GREEN}✓ disco is installed and running!${NC}"
echo ""
echo "  Shortcut: Ctrl + Alt + D (toggle on/off)"
echo "  Toggle:   disco toggle"
echo "  Status:   disco status (or systemctl --user status disco)"
echo "  Logs:     journalctl --user -u disco -f"
echo "  Stop:     disco stop"
echo "  Start:    disco start"
echo "  Config:   $INSTALL_DIR/config.example.json"
echo "  Remove:   curl -fsSL $BASE_URL/uninstall.sh | bash"
echo ""
