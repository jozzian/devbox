#!/usr/bin/env bash
# devbox installer.
#
#   curl -fsSL https://raw.githubusercontent.com/jozzian/devbox/main/install.sh | bash
#
# Clones devbox into ~/.local/share/devbox, links the `devbox` executable
# into ~/.local/bin, and gets both on PATH. Safe to re-run.
set -euo pipefail

REPO_URL="https://github.com/jozzian/devbox.git"
DEVBOX_HOME="${DEVBOX_HOME:-$HOME/.local/share/devbox}"
BIN_DIR="$HOME/.local/bin"

echo "devbox: installing into $DEVBOX_HOME"

if [[ -d "$DEVBOX_HOME/.git" ]]; then
  echo "devbox: $DEVBOX_HOME already exists -- leaving it as is. Run 'devbox update --self' to update it."
elif [[ -e "$DEVBOX_HOME" ]]; then
  echo "devbox: $DEVBOX_HOME exists and isn't a git checkout -- move it aside first." >&2
  exit 1
else
  mkdir -p "$(dirname "$DEVBOX_HOME")"
  git clone --quiet "$REPO_URL" "$DEVBOX_HOME"
  echo "devbox: cloned $REPO_URL -> $DEVBOX_HOME"
fi

mkdir -p "$BIN_DIR"
ln -sf "$DEVBOX_HOME/bin/devbox" "$BIN_DIR/devbox"
chmod +x "$DEVBOX_HOME/bin/devbox"
echo "devbox: linked $BIN_DIR/devbox -> $DEVBOX_HOME/bin/devbox"

# Get ~/.local/bin on PATH for the next shell, in whichever rc files
# exist. Idempotent: skips a file that already has the line.
# $HOME is meant literally here -- it's written into the owner's rc file.
# shellcheck disable=SC2016
_devbox_path_line='export PATH="$HOME/.local/bin:$PATH"'
_devbox_added_path=0
for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
  [[ -f "$rc" ]] || continue
  grep -qF "$_devbox_path_line" "$rc" 2>/dev/null && continue
  printf '\n# added by devbox install.sh\n%s\n' "$_devbox_path_line" >> "$rc"
  echo "devbox: added ~/.local/bin to PATH in $rc"
  _devbox_added_path=1
done

# Pre-phase-2 installs added a `source ~/.devbox-template/devbox.sh` line
# instead. It's harmless to leave (worst case it defines an unused shell
# function) but it does shadow this new executable if sourced after
# ~/.local/bin is added to PATH, so flag it rather than silently rewrite
# someone's rc file for them.
_devbox_old_source_pattern='source.*\.devbox-template/devbox\.sh'
for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
  [[ -f "$rc" ]] || continue
  if grep -qE "$_devbox_old_source_pattern" "$rc" 2>/dev/null; then
    echo "devbox: $rc still sources the old ~/.devbox-template/devbox.sh -- remove that line, it's superseded by this install"
  fi
done

if [[ "$_devbox_added_path" == "1" ]]; then
  echo "devbox: restart your shell (or: export PATH=\"\$HOME/.local/bin:\$PATH\") for 'devbox' to be on PATH"
fi

export PATH="$BIN_DIR:$PATH"
"$DEVBOX_HOME/bin/devbox" doctor || true
