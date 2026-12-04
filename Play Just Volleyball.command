#!/bin/bash
# Play just volleyball on a Mac.
#
# Double-click this file. The first time, it sets everything up (about
# 10 minutes plus the game download). After that it just starts the game.
#
# Everything it installs lives in:
#   ~/Library/Application Support/JustVolleyball
# Delete that folder to uninstall.
#
# Options (for troubleshooting, run from Terminal):
#   --reset-steam   reinstall the Steam fix, then play
#   --steam         set up if needed and open Steam, without starting the game
#   --stop          close the game and Steam
#   --uninstall     delete everything this script installed
set -u

APPID=5037200
WINE_URL="https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.21/wine-staging-11.21-macos-x64.tar.xz"
WINE_SHA256="d7bcd5abf4df27aae397a7898aef074fea4a2e0b51e0a55aa9659517bbf9d452"
STEAM_URL="https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe"

HERE=$(cd "$(dirname "$0")" && pwd)
DATA=${JV_HOME:-"$HOME/Library/Application Support/JustVolleyball"}
RUNTIME="$DATA/runtime"
WINE_ROOT="$RUNTIME/Wine Staging.app/Contents/Resources/wine"
WINE="$WINE_ROOT/bin/wine"
WINESERVER="$WINE_ROOT/bin/wineserver"
LOGS="$DATA/logs"
LOG="$LOGS/setup.log"

export WINEPREFIX="$DATA/prefix"
export WINEDEBUG=-all MVK_CONFIG_LOG_LEVEL=0 WINEMSYNC=0 WINEESYNC=0
export WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" # no Mono/Gecko prompts, no Wine shortcuts

STEAM_DIR="$WINEPREFIX/drive_c/Program Files (x86)/Steam"
MANIFEST="$STEAM_DIR/steamapps/appmanifest_$APPID.acf"
STEAM_FLAGS=(-noverifyfiles -norepairfiles -nobootstrapupdate)

# ---------- output helpers ----------
bold=$(printf '\033[1m'); green=$(printf '\033[32m'); red=$(printf '\033[31m'); off=$(printf '\033[0m')
step() { printf '\n%s==> %s%s\n' "$bold" "$*" "$off"; echo "== $*" >> "$LOG"; }
say()  { printf '    %s\n' "$*"; }
fail() {
    printf '\n%sSomething went wrong:%s %s\n' "$red" "$off" "$*"
    printf 'A log is in: %s\n' "$LOGS"
    printf 'Send that folder to whoever gave you this script.\n\n'
    read -r -p "Press Return to close." _ || true
    exit 1
}
wine_run() { "$WINE" "$@" >> "$LOG" 2>&1; }
stop_all() { [ -x "$WINESERVER" ] && "$WINESERVER" -k >/dev/null 2>&1; true; }

# ---------- setup steps ----------
preflight() {
    [ "$(uname -s)" = Darwin ] || fail "This only works on a Mac."

    # Everything goes in your home folder on the Mac's built-in drive, never
    # an external disk. Check that and the free space before anything else.
    mkdir -p "$DATA"
    dev=$(df "$DATA" | awk 'NR==2 {print $1}')
    if diskutil info "$dev" 2>/dev/null | grep -q 'Device Location: *External'; then
        fail "Your home folder is on an external drive ($dev). This script installs only to the Mac's built-in drive."
    fi
    if game_installed; then need_gb=1; else need_gb=5; fi   # Wine + Steam + game is about 4.5 GB
    free_gb=$(( $(df -k "$DATA" | awk 'NR==2 {print $4}') / 1024 / 1024 ))
    if [ "$free_gb" -lt $need_gb ]; then
        fail "Not enough free space on your Mac's built-in drive: you need about $need_gb GB and have $free_gb GB. Free some space (Apple menu > System Settings > General > Storage) and try again."
    fi

    [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ] || fail "This needs an Apple Silicon Mac (M1 or newer)."
    major=$(sw_vers -productVersion | cut -d. -f1)
    [ "$major" -ge 14 ] || fail "This needs macOS 14 (Sonoma) or newer. Update macOS in System Settings first."

    if ! arch -x86_64 /usr/bin/true 2>/dev/null; then
        step "Installing Rosetta 2 (Apple's translator for Intel apps)"
        say "Your Mac will ask for your login password. Nothing shows while you type; that's normal."
        sudo /usr/sbin/softwareupdate --install-rosetta --agree-to-license >> "$LOG" 2>&1 \
            || fail "Couldn't install Rosetta 2."
    fi
}

install_wine() {
    [ -x "$WINE" ] && return
    step "Downloading Wine (lets Windows games run on a Mac, about 230 MB)"
    mkdir -p "$DATA/cache"
    tarball="$DATA/cache/wine.tar.xz"
    if [ -f "${JV_WINE_TARBALL:-}" ]; then
        cp "$JV_WINE_TARBALL" "$tarball"
    else
        curl -fL --progress-bar -o "$tarball" "$WINE_URL" || fail "Download failed. Check your internet connection and try again."
    fi
    got=$(shasum -a 256 "$tarball" | cut -d' ' -f1)
    [ "$got" = "$WINE_SHA256" ] || { rm -f "$tarball"; fail "The Wine download was damaged. Try again."; }
    say "Unpacking..."
    rm -rf "$RUNTIME.tmp" && mkdir -p "$RUNTIME.tmp"
    tar -xJf "$tarball" -C "$RUNTIME.tmp" || fail "Couldn't unpack Wine."
    xattr -dr com.apple.quarantine "$RUNTIME.tmp" 2>/dev/null
    mv "$RUNTIME.tmp" "$RUNTIME" && rm -f "$tarball"
}

rosetta_note() {
    say "If macOS shows \"App Update Required ... Wine Staging ... will not open in macOS 28\","
    say "you can ignore it: the game works on this version of macOS. (Apple is phasing out"
    say "Rosetta, which Wine uses, in macOS 28.)"
}

make_prefix() {
    [ -f "$WINEPREFIX/system.reg" ] && return
    step "Creating the Windows environment"
    rosetta_note
    wine_run wineboot -i || fail "Wine couldn't start."
    "$WINESERVER" -w
}

install_steam() {
    [ -f "$STEAM_DIR/steam.exe" ] && return
    step "Installing Steam for Windows (the game needs it to run)"
    curl -fsSL -o "$DATA/cache/SteamSetup.exe" "$STEAM_URL" || fail "Couldn't download Steam."
    wine_run "$DATA/cache/SteamSetup.exe" /S
    "$WINESERVER" -w
    [ -f "$STEAM_DIR/steam.exe" ] || fail "Steam didn't install."
}

helper_ok() {
    # True when every Steam web helper is our small wrapper (under 500 KB).
    found=0
    for f in "$STEAM_DIR/bin/cef/"cef.win*/steamwebhelper.exe; do
        [ -f "$f" ] || continue
        found=1
        [ "$(stat -f %z "$f")" -lt 500000 ] || return 1
    done
    [ $found = 1 ]
}

fix_steam_window() {
    # Steam's window is black and sign-in fails under Wine unless its web
    # helper runs in single-process mode. Swap in a small wrapper that adds
    # those flags. Steam can undo this when it updates, so check every launch.
    for d in "$STEAM_DIR/bin/cef/"cef.win*; do
        f="$d/steamwebhelper.exe"
        [ -f "$f" ] || continue
        if [ "${1:-}" = force ] || [ "$(stat -f %z "$f")" -gt 500000 ]; then
            [ "$(stat -f %z "$f")" -gt 500000 ] && mv -f "$f" "$d/steamwebhelper_real.exe"
            cp "$HERE/support/steamwebhelper.exe" "$f"
            echo "installed wrapper in $d" >> "$LOG"
        fi
    done
}

first_steam_update() {
    helper_ok && return
    [ -n "$(ls -d "$STEAM_DIR/bin/cef/"cef.win* 2>/dev/null)" ] && { fix_steam_window; return; }
    step "Letting Steam update itself (a few minutes)"
    say "A Steam window may appear and stay black. Ignore it; this script closes it."
    "$WINE" "$STEAM_DIR/steam.exe" >> "$LOGS/steam-update.log" 2>&1 &
    # The web helper appears once Steam has finished updating.
    for _ in $(seq 1 600); do
        [ -n "$(ls "$STEAM_DIR/bin/cef/"cef.win*/steamwebhelper.exe 2>/dev/null)" ] && break
        sleep 1
    done
    [ -n "$(ls "$STEAM_DIR/bin/cef/"cef.win*/steamwebhelper.exe 2>/dev/null)" ] || { stop_all; fail "Steam didn't finish updating within 10 minutes."; }
    sleep 20   # let it finish writing files
    stop_all; sleep 2
    fix_steam_window
    helper_ok || fail "Couldn't apply the Steam window fix."
}

game_installed() {
    [ -f "$MANIFEST" ] || return 1
    flags=$(awk -F'"' '/"StateFlags"/ {print $4}' "$MANIFEST")
    [ -n "$flags" ] && [ $(( flags & 4 )) -ne 0 ]
}

game_running() { pgrep -U "$(id -u)" -f 'volleyball\.exe' >/dev/null 2>&1; }

isolate_prefix() {
    # Windows programs see only C: (inside the setup folder). Wine normally
    # adds Z: for the whole Mac, plus letters for external disks, and Steam
    # would offer those as install locations.
    for d in "$WINEPREFIX/dosdevices/"*; do
        case $(basename "$d") in c:) ;; *) rm -f "$d" ;; esac
    done
    # Wine links Desktop, Documents etc. to your Mac folders, so Steam's
    # game shortcut landed on the Mac desktop (and opened Mac Steam). Give
    # Windows its own folders instead.
    for d in "$WINEPREFIX/drive_c/users/$USER/"{Desktop,Documents,Downloads,Music,Pictures,Videos}; do
        [ -L "$d" ] && rm -f "$d" && mkdir -p "$d"
    done
    # Remove a Steam shortcut that already reached the Mac desktop...
    for f in "$HOME/Desktop/"*.url; do
        [ -f "$f" ] && grep -q "rungameid/$APPID" "$f" && rm -f "$f"
    done
    # ...and put a shortcut to this script there instead. Running the script
    # from a new place updates it.
    link="$HOME/Desktop/Play Just Volleyball.command"
    if [ "$HERE" != "$HOME/Desktop" ] && { [ -L "$link" ] || [ ! -e "$link" ]; }; then
        ln -sfn "$HERE/Play Just Volleyball.command" "$link"
    fi
}

configure_game() {
    # Wine offers Direct3D 12 (via vkd3d), which Godot picks by default but
    # which can't build the game's pipelines here: it fails and then crashes.
    # Turn D3D12 off for volleyball.exe only, so Godot falls back to Vulkan
    # (MoltenVK -> Metal). Steam doesn't pass extra launch arguments through,
    # so --rendering-driver can't do this.
    grep -q 'AppDefaults\\\\volleyball.exe\\\\DllOverrides' "$WINEPREFIX/user.reg" 2>/dev/null && return
    key='HKCU\Software\Wine\AppDefaults\volleyball.exe\DllOverrides'
    wine_run reg add "$key" /v d3d12 /d "" /f
    wine_run reg add "$key" /v d3d12core /d "" /f
    "$WINESERVER" -w
}

CONN_LOG="$STEAM_DIR/logs/connection_log.txt"
SAVE_DIR="$WINEPREFIX/drive_c/users/$USER/AppData/Roaming/Godot/app_userdata/volleyball"

start_steam() {
    # Remember how much of Steam's connection log already exists, so we only
    # count sign-ins from this session.
    CONN_OFFSET=$(stat -f %z "$CONN_LOG" 2>/dev/null || echo 0)
    "$WINE" "$STEAM_DIR/steam.exe" "${STEAM_FLAGS[@]}" >> "$LOGS/steam.log" 2>&1 &
}

steam_signed_in() {
    [ -f "$CONN_LOG" ] &&
        tail -c +$((CONN_OFFSET + 1)) "$CONN_LOG" | grep -q 'Logged On.*processing complete'
}

wait_for_sign_in() {
    steam_signed_in && return
    say "Waiting for Steam to sign in..."
    until steam_signed_in; do sleep 2; done
    sleep 10   # let Steam finish loading your library and cloud state
}

wait_for_cloud_idle() {
    # After an install (and at sign-in) Steam downloads cloud saves in the
    # background. A launch sent mid-download fails with "sync failed", so wait
    # until Steam's cloud log has been quiet for 10 seconds (at most 2 minutes).
    cloud_log="$STEAM_DIR/logs/cloud_log.txt"
    for _ in $(seq 1 60); do
        [ -f "$cloud_log" ] || return 0
        [ $(( $(date +%s) - $(stat -f %m "$cloud_log") )) -ge 10 ] && return 0
        sleep 2
    done
}

backup_saves() {
    # A copy of the save folder before and after every session, newest 10 kept.
    [ -d "$SAVE_DIR" ] || return 0
    dest="$DATA/save-backups/$(date +%Y-%m-%d_%H%M%S)-$1"
    mkdir -p "$dest" && cp -Rp "$SAVE_DIR/" "$dest/" 2>> "$LOG"
    ls -1d "$DATA/save-backups/"*/ 2>/dev/null | sort | sed -e :a -e '$d;N;2,10ba' -e 'P;D' |
        while read -r old; do rm -rf "$old"; done
}

install_game() {
    game_installed && return
    step "Sign in to Steam and install just volleyball"
    say "1. Sign in to Steam in the window that opens (only needed once)."
    say "2. When it asks, click Install."
    say "The game starts on its own when the download finishes. Keep this window open."

    # Steam ignores an install request that arrives before sign-in, so wait
    # for it, then ask (up to 3 times, in case the window was missed) until
    # the download starts.
    wait_for_sign_in
    asked=0 next=0
    until game_installed; do
        if [ ! -f "$MANIFEST" ] && [ $asked -lt 3 ] && [ "$(date +%s)" -ge $next ]; then
            "$WINE" "$STEAM_DIR/steam.exe" "steam://install/$APPID" >> "$LOGS/steam.log" 2>&1 &
            asked=$((asked + 1)) next=$(( $(date +%s) + 90 ))
            [ $asked = 3 ] && say "No install window? In Steam, open Library, click just volleyball, then Install."
        fi
        sleep 5
    done
    say "${green}Installed.${off}"
}

play() {
    step "Starting just volleyball"
    [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 27 ] && rosetta_note
    # Launch only once Steam is online, so it can sync your cloud saves down
    # before the game starts (Steam does the sync itself as part of -applaunch).
    wait_for_sign_in
    say "Waiting for Steam to finish syncing your cloud saves..."
    wait_for_cloud_idle
    backup_saves before
    say "Steam syncs your cloud saves, then starts the game."
    say "If Steam says it couldn't sync, choose Retry, not Play Anyway, so an old save can't replace a newer one."
    "$WINE" "$STEAM_DIR/steam.exe" "${STEAM_FLAGS[@]}" -applaunch $APPID >> "$LOGS/steam.log" 2>&1 &

    for _ in $(seq 1 180); do game_running && break; sleep 1; done
    if ! game_running; then
        say "The game hasn't started yet. If Steam is showing an update or a message, deal with it there;"
        say "otherwise press Play in Steam. This window closes Steam when you quit the game."
        until game_running; do sleep 3; done
    fi
    say "${green}Have fun!${off} You can minimise this window, but don't close it."
    while game_running; do sleep 3; done
    say "Game closed. Letting Steam upload your save, then shutting it down..."
    sleep 20   # Steam uploads cloud saves right after the game exits
    backup_saves after
    stop_all
}

# ---------- main ----------
mkdir -p "$LOGS"
: > "$LOG"
case "${1:-}" in
    --stop) stop_all; echo "Stopped."; exit 0 ;;
    --uninstall)
        read -r -p "Delete $DATA (Steam, the game and its saves)? Type yes: " a
        [ "$a" = yes ] && { stop_all; rm -rf "$DATA"; echo "Removed."; }
        exit 0 ;;
    --reset-steam) RESET=1 ;;
    --steam) RESET=0 STEAM_ONLY=1 ;;
    "") RESET=0 ;;
    *) echo "Unknown option: $1"; exit 2 ;;
esac

printf '%sjust volleyball for Mac%s\n' "$bold" "$off"
preflight
install_wine
make_prefix
install_steam
stop_all
first_steam_update
if [ $RESET = 1 ]; then fix_steam_window force; else fix_steam_window; fi
isolate_prefix
configure_game
start_steam
if [ "${STEAM_ONLY:-0}" = 1 ]; then
    say "${green}Steam is open.${off} Close it from its menu (Steam > Exit) when you're done."
    exit 0
fi
install_game
play
exit 0
