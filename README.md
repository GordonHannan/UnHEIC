# HEIC → JPEG / PNG right-click converter (macOS and Windows)

> **On Windows?** Jump to [Windows](#windows). The rest of this section is for macOS.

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

---

# Windows

Adds **Convert to ▸ JPEG / PNG** to the File Explorer right-click menu. It only appears
when the selection is images (HEIC, HEIF, AVIF, JPEG, PNG, WebP, BMP, TIFF, GIF).

Same behaviour as the Mac version: the new file goes in the **same folder, same name,
new extension**, the original is untouched, and nothing is overwritten (`(1)`, `(2)`, …).

HEIC decoding is bundled, so you do **not** need Microsoft's HEIF / HEVC Store extensions.

## Install

1. Double-click **`windows\Install.cmd`**.
2. Approve the one Windows permission (UAC) prompt.

The first run downloads the image decoder (Magick.NET, ~25 MB) and builds the app with
the C# compiler that is already part of Windows. Files go to `%LOCALAPPDATA%\UnHEIC`.

### Why the permission prompt?

Windows 11 only lets *signed packages* add entries to the main right-click menu. The
installer signs a tiny package with a throwaway certificate, asks to trust that
certificate for app packages on this PC, then deletes the certificate's private key so
it can never sign anything else. This step also needs the Windows SDK (`makeappx`,
`signtool`).

If you decline the prompt or don't have the SDK, UnHEIC still works: the entries are
under **Show more options** (Shift+F10) as **Convert to JPEG** / **Convert to PNG**.

Windows doesn't let apps add buttons to the icon row at the very top of the menu
(Cut / Copy / Rename / Share / Delete), or choose where in the menu their entry sits.

## Uninstall

Double-click **`windows\Uninstall.cmd`**.

## Command line

```
%LOCALAPPDATA%\UnHEIC\UnHEIC.exe --jpeg photo1.heic photo2.heic
%LOCALAPPDATA%\UnHEIC\UnHEIC.exe --png  photo1.heic
```
