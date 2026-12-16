#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
data=${XDG_DATA_HOME:-$HOME/.local/share}
app=$data/deltapet
launcher=$HOME/.local/bin/deltapet
[[ $data == /* && $HOME == /* && $HOME != *$'\n'* && $HOME != *$'\r'* ]] || {
    echo 'Absolute HOME and XDG_DATA_HOME paths are required.' >&2; exit 1
}
if [[ -e $launcher && ! -L $launcher ]]; then
    echo "Move the existing $launcher aside before installing." >&2
    exit 1
fi
mkdir -p "$app" "$HOME/.local/bin" "$data/applications" "$data/icons/hicolor/128x128/apps"
install -m755 deltapet "$app/"
install -m644 icon.png README.txt "$app/"
cp -R Resources "$app/"
ln -sfn "$app/deltapet" "$launcher"
install -m644 icon.png "$data/icons/hicolor/128x128/apps/deltapet.png"
# The desktop entry parser unescapes backslashes before it parses quoted Exec arguments.
escaped=$(printf '%s' "$launcher" | sed 's/["`$\\]/\\&/g; s/\\/\\\\/g; s/%/%%/g')
cat > "$data/applications/deltapet.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=DeltaPet
Comment=DELTARUNE desktop companions
Exec="$escaped"
Icon=deltapet
Terminal=false
Categories=Game;
EOF
echo "Installed. Open DeltaPet from your applications menu or run $launcher."
