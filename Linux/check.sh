#!/usr/bin/env bash
set -euo pipefail
app="$1/deltapet"
out="$PWD/build/checks/x11"
mkdir -p "$out"
XDG_CONFIG_HOME=$(mktemp -d "$out/profile.XXXXXXXX")
export XDG_CONFIG_HOME GDK_BACKEND=x11
openbox >"$out/openbox.log" 2>&1 &
wm=$!
xcompmgr -n >"$out/compositor.log" 2>&1 &
compositor=$!
trap 'kill "$wm" "$compositor" "${pid:-}" 2>/dev/null || true' EXIT
sleep .5
read -r w h < <(xdotool getdisplaygeometry)
x=$((w/2-90))
y=$((h-80))
capture() { import -window root "$out/$1.png"; }
capture empty
"$app" --pause > "$out/app.log" 2>&1 &
pid=$!
timeout 15 xdotool search --sync --onlyvisible --name '^DeltaPet$'
sleep .5
capture party
xdotool mousemove "$x" "$((y-24))" click 3
sleep .2
capture chooser
xdotool mousemove "$((x+135))" "$((y-63))" click 1
sleep .3
capture camp
timeout 5 "$app" --campfire
sleep .2
xdotool mousemove "$((x+90))" "$((y-20))" click 1 mousemove "$((x+420))" "$((y-330))"
sleep .3
capture charge
sleep 2.4
xdotool mousemove "$x" "$((y-25))" mousedown 1 sleep .1 mousemove 280 315 sleep .2 mouseup 1
sleep .3
capture dragged
timeout 5 "$app" --toggle
sleep .2
capture hidden
timeout 5 "$app" --quit
timeout 10 tail --pid="$pid" -f /dev/null
wait "$pid"
pid=
cat "$out/app.log"
cat "$XDG_CONFIG_HOME/deltapet/party.ini"
/usr/bin/python3 - "$out" "$XDG_CONFIG_HOME" <<'PY'
from pathlib import Path
from PIL import Image, ImageChops
from configparser import ConfigParser
import sys
root = Path(sys.argv[1])
def image(name):
    return Image.open(root / f"{name}.png").convert("RGB")
def changed(a, b):
    mask = ImageChops.difference(image(a),image(b)).convert('L')
    return mask.width * mask.height - mask.histogram()[0]
assert 1200 < changed("party", "empty") < 35000
assert changed("chooser","party") > 3000
assert (255,254,209) in image("camp").getdata()
assert changed("charge","party") > 250
assert 100 < changed("hidden","empty") < 1800
cfg=ConfigParser()
cfg.read(Path(sys.argv[2])/"deltapet/party.ini")
assert cfg.getboolean("party","paused")
assert (cfg.getint("kris","x"),cfg.getint("kris","y")) == (280,340)
print("PASS X11 overlay, right-click, campfire, Susie, drag, hide and quit")
PY
