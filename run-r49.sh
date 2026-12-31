#!/usr/bin/env bash
set -euo pipefail

rom_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
emulator="${X16_EMULATOR:-$HOME/x16-dev/emulator/x16emu}"
rom="${OBSIDIAN_ROM:-}"
if [[ -z "$rom" ]]; then
    rom="$rom_dir/boot-with-tools.bin"
    [[ -f "$rom" ]] || rom="$rom_dir/ROM.BIN"
fi
if ! command -v -- "$emulator" >/dev/null; then
    echo "Set X16_EMULATOR to the path of x16emu. Missing $emulator" >&2
    exit 1
fi
if [[ ! -f "$rom" || ! -r "$rom" ]]; then
    echo "Set OBSIDIAN_ROM to a readable ROM file. Missing $rom" >&2
    exit 1
fi
if (( $# )) && [[ "$1" != -* ]]; then
    image="$1"
    shift
else
    image="$rom_dir/sd-work.img"
    if [[ ! -e "$image" ]]; then
        demo="${OBSIDIAN_SD_TEMPLATE:-$rom_dir/sd-card-min.img}"
        if [[ ! -f "$demo" || ! -r "$demo" ]]; then
            echo "Supply a writable SD image first, set OBSIDIAN_SD_TEMPLATE or place sd-card-min.img beside the launcher." >&2
            exit 1
        fi
        temporary="$(mktemp -- "$rom_dir/.sd-work.XXXXXX")"
        trap 'rm -f -- "$temporary"' EXIT
        cp -- "$demo" "$temporary"
        ln -- "$temporary" "$image" || [[ -f "$image" ]]
        rm -f -- "$temporary"
        trap - EXIT
    fi
fi
if [[ ! -f "$image" || ! -r "$image" || ! -w "$image" ]]; then
    printf 'SD image unavailable or read-only: %s\nUsage: bash %s /path/to/card.img\n' "$image" "$0" >&2
    exit 1
fi
# Prefer the local Wayland compositor over Xwayland's GLX path.
# An explicit SDL_VIDEODRIVER remains authoritative.
if [[ -z "${SDL_VIDEODRIVER:-}" && "${XDG_SESSION_TYPE:-}" == wayland &&
      -n "${XDG_RUNTIME_DIR:-}" && -n "${WAYLAND_DISPLAY:-}" ]]; then
    wayland_socket="$WAYLAND_DISPLAY"
    [[ "$wayland_socket" == /* ]] || wayland_socket="$XDG_RUNTIME_DIR/$wayland_socket"
    if [[ -S "$wayland_socket" ]]; then
        export SDL_VIDEODRIVER=wayland
        export SDL_RENDER_DRIVER="${SDL_RENDER_DRIVER:-software}"
    fi
fi
echo "ROM: $rom"
exec "$emulator" -rtc -joy1 -joy2 -nvram "$rom_dir/NVRAM.BIN" -ram 2048 -rom "$rom" -c02 -sdcard "$image" -nohostfs -noemucmdkeys "$@"
