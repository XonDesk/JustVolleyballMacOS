# just volleyball for Mac

An unofficial script that runs **just volleyball** (Steam) on Apple Silicon Macs. It uses Wine, open-source software that runs Windows programs, to run the Windows version of the game. You need to own the game on Steam.

## How to play

1. Download this folder: green **Code** button → **Download ZIP**, then double-click the zip to unpack it.
2. Double-click **Play Just Volleyball.command**.
   - The first time, macOS may say it "cannot be opened" or "cannot verify the developer". Click **Done** (or **OK**), then open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to "Play Just Volleyball.command". Confirm with your password.
3. A Terminal window opens and sets everything up. The first time this takes about 10 minutes:
   - It may ask for your Mac password to install Rosetta 2. Nothing appears while you type; that's normal.
   - A Steam window opens. Sign in with your Steam account and click **Install** for just volleyball.
   - The game starts by itself once it has downloaded.
4. Next time, double-click **Play Just Volleyball.command** on your Desktop (the script puts a shortcut there) or in this folder. The game starts in under a minute.

Keep the Terminal window open while you play. When you quit the game, Steam closes too.

**Can't get step 2 to work?** Open Terminal (press ⌘-Space, type Terminal and press Return), type `bash ` with a space after it, drag **Play Just Volleyball.command** into the Terminal window, and press Return.

## Requirements

- A Mac with Apple Silicon (M1 or newer)
- macOS 14 Sonoma or newer
- About 5 GB of free space on the Mac's built-in drive (the script checks this before doing anything else, and never installs to an external drive)
- just volleyball in your Steam library

## Problems

| Problem | Fix |
|---|---|
| Steam window is black or sign-in fails | In Terminal, run the script with `--reset-steam` (`bash`, a space, drag the file in, then type ` --reset-steam`) |
| Want Steam without starting the game | Run the script with `--steam` |
| Game or Steam got stuck | Run it with `--stop`, then double-click it again |
| Notification: "App Update Required … Wine Staging … will not open in macOS 28" | Safe to ignore on macOS 27 and earlier. Apple is phasing out Rosetta, which Wine needs, in macOS 28. Whether the game still runs there depends on Wine or Apple changes before then |
| Lost or old save | Your save syncs through Steam Cloud. The script also keeps the last 10 copies (before and after each session) in `~/Library/Application Support/JustVolleyball/save-backups`. If Steam says it couldn't sync, choose **Retry**, not **Play Anyway** |
| Anything else | Send the folder `~/Library/Application Support/JustVolleyball/logs` to whoever gave you this |

To uninstall, run it with `--uninstall`, or delete `~/Library/Application Support/JustVolleyball`.

## How it works

- Downloads Gcenx's Wine Staging 11.21 build for macOS and checks its SHA-256.
- Creates a Windows environment in `~/Library/Application Support/JustVolleyball/prefix` and installs Windows Steam into it. Windows programs only see `C:` (inside that folder): Wine's `Z:` drive for the whole Mac and any external-disk drives are removed, so Steam can't install anywhere else, and Desktop/Documents are separate from your Mac's, so Steam's shortcuts stay inside.
- Replaces Steam's `steamwebhelper.exe` with a small wrapper (`support/`). The wrapper restarts the real helper with `--disable-gpu --single-process`, which fixes Steam's black window and failed sign-in under Wine. Every launch re-checks the wrapper, because Steam updates replace it.
- Turns off Direct3D 12 for `volleyball.exe` in Wine's settings. Wine's Direct3D 12 can't build the game's graphics pipelines and crashes, so Godot falls back to Vulkan, which MoltenVK (bundled with Wine) translates to Metal.

To rebuild the wrapper: `brew install mingw-w64 && make -C support`.

## Licences

The script and wrapper are MIT. Wine is LGPL-2.1-or-later and is downloaded, not included. just volleyball and Steam belong to their owners; this repo contains no game files.
