#!/bin/bash
# Installs the "Convert to JPEG" and "Convert to PNG" right-click Quick Actions.
set -e
DIR="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/Library/Services"
mkdir -p "$DEST"
for wf in "Convert to JPEG.workflow" "Convert to PNG.workflow"; do
  if [ -d "$DIR/$wf" ]; then
    rm -rf "$DEST/$wf"
    cp -R "$DIR/$wf" "$DEST/$wf"
    echo "Installed: $wf"
  else
    echo "WARNING: $wf not found next to this installer." >&2
  fi
done
# Refresh the Services / Quick Actions cache so Finder shows them right away
/System/Library/CoreServices/pbs -flush  >/dev/null 2>&1 || true
/System/Library/CoreServices/pbs -update >/dev/null 2>&1 || true
echo ""
echo "Done. Right-click any .HEIC file in Finder -> Quick Actions"
echo "(or the Services submenu) -> 'Convert to JPEG' / 'Convert to PNG'."
echo "If they don't appear, log out and back in, or check"
echo "System Settings -> Keyboard -> Keyboard Shortcuts -> Services."
echo ""
echo "You can close this window."
