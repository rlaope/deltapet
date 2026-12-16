#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
[[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] || {
    echo 'Build this archive on x86-64 Linux.' >&2; exit 1
}
cmake -S Linux -B build/linux -DCMAKE_BUILD_TYPE=Release
cmake --build build/linux -j2

tmp=$(mktemp -d "$root/build/linux-package.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
app="$tmp/DeltaPet"

# Use the HFS+ release as a pinned source of assets, never execute anything from it.
url=https://github.com/rlaope/deltapet/releases/download/v1.3.1/DeltaPet-Intel-Mac.dmg
sha=34e324e123f9101518609c1808a5f705673091bb4898a767120a16ec0c56ce18
curl -fsSL --retry 3 "$url" -o "$tmp/source.dmg"
printf '%s  %s\n' "$sha" "$tmp/source.dmg" | sha256sum -c -
7z x -y "-o$tmp/mac" "$tmp/source.dmg" '-xr!Applications' >/dev/null
resources=$(find "$tmp/mac" -type d -path '*/DeltaPet.app/Contents/Resources' -print -quit)
if [[ -z $resources ]]; then
    # Some p7zip versions only unpack the partition on the first pass.
    volume=$(find "$tmp/mac" -type f -iname '*.hfs' -print -quit)
    if [[ -n $volume ]]; then
        7z x -y "-o$tmp/volume" "$volume" '-xr!Applications' >/dev/null
        resources=$(find "$tmp/volume" -type d -path '*/DeltaPet.app/Contents/Resources' -print -quit)
    fi
fi
[[ -n $resources ]] || { echo 'Missing DeltaPet resources in disk image.' >&2; exit 1; }
(cd "$resources/.." && python3 "$root/packaging/resources.py" "$app/Resources")
install -m644 packaging/Tray.png "$app/Resources/"
install -m644 docs/icon.png packaging/linux/README.txt "$app/"
install -m755 build/linux/deltapet packaging/linux/install.sh "$app/"

archive=DeltaPet-Linux-x86_64.tar.gz
cd build
tar --sort=name --owner=0 --group=0 --numeric-owner -czf "$archive" -C "$tmp" DeltaPet
sha256sum "$archive" > "$archive.sha256"
