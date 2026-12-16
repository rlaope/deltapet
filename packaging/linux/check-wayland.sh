#!/usr/bin/env bash
set -euo pipefail
app=$1/deltapet
out="$PWD/build/checks/wayland"
mkdir -p "$out"
runtime=$(mktemp -d)
cleanup() {
    if [[ -n ${pid:-} ]]; then kill "$pid" 2>/dev/null || true; fi
    if [[ -n ${wm:-} ]]; then kill "$wm" 2>/dev/null || true; fi
    rm -rf "$runtime"
}
trap cleanup EXIT

# Use a private socket, profile and display. Never fall back to an X11 window.
unset DISPLAY WAYLAND_DISPLAY SWAYSOCK
export XDG_RUNTIME_DIR=$runtime XDG_CONFIG_HOME=$runtime/config
export XDG_CURRENT_DESKTOP=sway XDG_SESSION_TYPE=wayland GDK_BACKEND=wayland
export WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1
printf 'xwayland disable\noutput * mode 1280x720\n' > "$runtime/config.sway"
sway -c "$runtime/config.sway" > "$out/sway.log" 2>&1 &
wm=$!
for _ in {1..100}; do
    if ! kill -0 "$wm"; then cat "$out/sway.log"; exit 1; fi
    for socket in "$runtime"/wayland-*; do
        if [[ -S $socket ]]; then export WAYLAND_DISPLAY=${socket##*/}; break 2; fi
    done
    sleep .1
done
: "${WAYLAND_DISPLAY:?Sway did not start}"
grim "$out/empty.png"
WAYLAND_DEBUG=1 "$app" --pause > "$out/protocol.log" 2>&1 &
pid=$!
for _ in {1..100}; do
    if ! kill -0 "$pid"; then tail -80 "$out/protocol.log"; exit 1; fi
    if grep -q 'zwlr_layer_shell_v1.*get_layer_surface' "$out/protocol.log"; then break; fi
    sleep .1
done
grep 'zwlr_layer_shell_v1.*get_layer_surface' "$out/protocol.log"
sleep .6
grim "$out/party.png"
timeout 10 "$app" --campfire
sleep .6
grim "$out/camp.png"
timeout 10 "$app" --quit
timeout 10 tail --pid="$pid" -f /dev/null
wait "$pid"
pid=
/usr/bin/python3 - "$out" <<'PY'
from pathlib import Path
from PIL import Image, ImageChops
import sys
out = Path(sys.argv[1])
empty, party, camp = [Image.open(out / f"{name}.png").convert("RGB")
                      for name in ("empty", "party", "camp")]
for image in (party, camp):
    mask = ImageChops.difference(empty, image).convert("L")
    changed = image.width * image.height - mask.histogram()[0]
    if not 500 < changed < image.width * image.height // 2:
        raise SystemExit(f"Unexpected overlay area: {changed} pixels")
flame = (255, 254, 209)
x, y = camp.width // 2 - 90, camp.height - 60
area = (x - 20, y - 45, x + 20, y + 5)
if list(camp.crop(area).getdata()).count(flame) < 10 or flame in party.crop(area).getdata():
    raise SystemExit("Campfire did not appear after --campfire")
print("PASS native Wayland layer surface, visible party, campfire and quit")
PY
