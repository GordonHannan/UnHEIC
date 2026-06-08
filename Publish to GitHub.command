#!/bin/bash
# Publishes this folder to a new GitHub repo named "UnHEIC".
# Safe to re-run: it re-initializes git cleanly each time.
set -e
cd "$(dirname "$0")"

REPO="UnHEIC"

echo "Preparing a clean git repo in: $(pwd)"
rm -rf .git
git init -q
git add -A
git commit -qm "Initial commit: HEIC to JPEG/PNG Finder Quick Actions"
git branch -M main

if command -v gh >/dev/null 2>&1; then
  echo "GitHub CLI found — creating repo '$REPO' and pushing..."
  gh repo create "$REPO" --public --source=. --remote=origin --push
  echo ""
  echo "Done! Your repo is live. Opening it..."
  gh repo view --web || true
else
  echo ""
  echo "GitHub CLI ('gh') isn't installed, so finish these 2 steps manually:"
  echo ""
  echo "  1) Create an EMPTY repo named '$REPO' at: https://github.com/new"
  echo "     (no README, license, or .gitignore — leave it blank)"
  echo ""
  echo "  2) Then run this (replace YOUR-USERNAME):"
  echo ""
  echo "       cd \"$(pwd)\""
  echo "       git remote add origin https://github.com/YOUR-USERNAME/$REPO.git"
  echo "       git push -u origin main"
  echo ""
  echo "  Tip: to skip step 2 next time, install GitHub CLI:  brew install gh && gh auth login"
fi
echo ""
echo "You can close this window."
