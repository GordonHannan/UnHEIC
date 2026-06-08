# HEIC → JPEG / PNG right-click converter (macOS)

Adds two options to the Finder right-click menu for HEIC photos:

- **Convert to JPEG**
- **Convert to PNG**

Each one writes the new file into the **same folder, same name, new extension**
(e.g. `IMG_8435.HEIC` → `IMG_8435.jpg`). The original HEIC is left untouched.
If a file with that name already exists, it adds `(1)`, `(2)`, … so nothing is overwritten.

It uses `sips`, the image tool built into macOS — **no apps to install, nothing to download**.

## Install (one step)

1. Double-click **`Install.command`**.
2. If macOS warns it's from an unidentified developer: right-click it → **Open** → **Open**
   (or allow it in System Settings → Privacy & Security).
3. A Terminal window prints "Done." — close it.

That copies the two Quick Actions into `~/Library/Services` and refreshes Finder.

## Use it

Right-click any `.HEIC` file in Finder → **Quick Actions** (or the **Services** submenu)
→ **Convert to JPEG** or **Convert to PNG**. You can select several HEIC files at once.

## Uninstall

Double-click **`Uninstall.command`**.

## If the menu items don't show up

- Open **System Settings → Keyboard → Keyboard Shortcuts → Services**, scroll to the
  bottom (Files & Folders), and make sure **Convert to JPEG** / **Convert to PNG** are checked.
- Log out and back in (refreshes the Services cache).

## Manual setup (fallback, if the installer won't run)

You can recreate either action by hand:

1. Open **Automator** → **New** → **Quick Action**.
2. Set *"Workflow receives current"* to **image files** in **Finder**.
3. Add the **Run Shell Script** action; set *Shell* to `/bin/zsh` and *Pass input* to **as arguments**.
4. Paste this (use `jpeg`/`jpg` for JPEG, or `png`/`png` for PNG):

   ```bash
   for f in "$@"; do
     [ -f "$f" ] || continue
     dir=$(dirname "$f"); base=$(basename "$f"); name="${base%.*}"
     out="$dir/$name.jpg"; n=1
     while [ -e "$out" ]; do out="$dir/$name ($n).jpg"; n=$((n+1)); done
     /usr/bin/sips -s format jpeg -s formatOptions best "$f" --out "$out"
   done
   ```

5. Save as **Convert to JPEG** (or **Convert to PNG**).
