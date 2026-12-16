# DeltaPet for Linux

Download [DeltaPet for Linux x86-64](https://github.com/rlaope/deltapet/releases/download/v1.3.2/DeltaPet-Linux-x86_64.tar.gz). Extract the whole archive. In the extracted DeltaPet folder, run:

```sh
./deltapet
```

To add a shortcut to your applications menu, run `./install.sh` in the same folder. It installs into your user account without sudo. The archive includes the sprites and sounds. Keep the Resources folder beside the executable.

## Desktop requirements

The binary targets x86-64 Linux with glibc 2.35 or newer, GTK 3, JSON-GLib and the PulseAudio client library. PipeWire with PulseAudio compatibility works as an audio server. For example, on Ubuntu 22.04:

```sh
sudo apt install libgtk-3-0 libjson-glib-1.0-0 libpulse0 libgtk-layer-shell0 curl
```

- On X11, DeltaPet uses a transparent window on the primary display.
- On Wayland, install gtk-layer-shell for compositors with the layer-shell protocol, such as Sway and Hyprland. The party uses one monitor. Susie aims at the last pointer position delivered to the app on native Wayland.
- On GNOME, use XWayland. To select it explicitly, run `GDK_BACKEND=x11 ./deltapet`. Window stacking depends on your compositor.

## Controls

Right-click a companion for the picker. Click a portrait for a solo companion, or use the checkboxes for a group. Click the flame to toggle camp, and the speaker to toggle campfire audio. Right-click again to dismiss the picker. Click the red heart or launch the app again to show a hidden party.

The circular arrow checks for updates only when clicked. It uses `curl` to fetch the latest version number. If a newer version exists, click **Update available. Open site** to visit the download page. The **×** button quits DeltaPet.

With a session bus, run the executable again with `--toggle`, `--gather`, `--all`, `--pause`, `--campfire`, `--layer` or `--quit` to control it. To start on login, add the installed DeltaPet launcher to your desktop's startup applications. Preferences are stored under `$XDG_CONFIG_HOME/deltapet/party.ini` (normally `~/.config/deltapet/party.ini`).

## Build

From the repository root on x86-64 Linux, install the build dependencies listed in [the Linux workflow](../.github/workflows/linux.yml) and run `./packaging/linux.sh`. The script builds the C++17 app and extracts the authorized resources from a pinned release after checking its SHA-256. It verifies individual files and camp frames before producing the archive and checksum under `build/`.
