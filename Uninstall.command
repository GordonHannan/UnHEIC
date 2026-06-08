#!/bin/bash
DEST="$HOME/Library/Services"
rm -rf "$DEST/Convert to JPEG.workflow" "$DEST/Convert to PNG.workflow"
/System/Library/CoreServices/pbs -flush  >/dev/null 2>&1 || true
echo "Removed the Convert to JPEG/PNG Quick Actions. You can close this window."
