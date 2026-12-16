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
# Exercise the actual curl failure path without reaching the network.
https_proxy=http://127.0.0.1:1 no_proxy='' NO_PROXY='' "$app" --pause > "$out/app.log" 2>&1 &
pid=$!
timeout 15 xdotool search --sync --onlyvisible --name '^DeltaPet$'
sleep .5
capture party
xdotool mousemove "$x" "$((y-24))" click 3
sleep .2
capture chooser
xdotool mousemove "$((x+301))" "$((y-63))" click 1
sleep .3
capture updates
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
# Reveal the party, then quit from the picker on the dragged Kris.
timeout 5 "$app" --show
sleep .2
xdotool mousemove 280 315 click 3
sleep .2
xdotool mousemove 617 277
sleep .15
capture quit
xdotool click 1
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
checker = image("updates")
x, y = checker.width // 2 - 30, checker.height - 282
footer = (x+4, y+164, x+296, y+198)
assert ImageChops.difference(checker, image("chooser")).crop(footer).getbbox()
assert (255,255,0) in checker.crop((x+232,y+130,x+250,y+149)).getdata()
assert (255,83,83) in image("quit").crop((609,268,626,286)).getdata()
assert (255,254,209) in image("camp").getdata()
assert changed("charge","party") > 250
assert 100 < changed("hidden","empty") < 1800
cfg=ConfigParser()
cfg.read(Path(sys.argv[2])/"deltapet/party.ini")
assert cfg.getboolean("party","paused")
assert (cfg.getint("kris","x"),cfg.getint("kris","y")) == (280,340)
print("PASS X11 overlay, right-click, campfire, Susie, drag, hide, manual update check and quit via X")
PY
