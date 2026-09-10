# Sony Headphones for Omarchy

Bar widget and control panel for Sony headphones that speak the Sony | Sound
Connect protocol (MDR v2): WH-1000XM5, WH-1000XM6, WF-1000XM4/XM5, LinkBuds,
ULT WEAR and friends. Everything runs from the plugin folder: a small Python
backend talks to the headphones over BlueZ, the panel is native Omarchy QML.

**No daemon to install, nothing to compile, no AUR package.**

```sh
omarchy plugin add https://github.com/agusmoura/omarchy-sony-headphones.git --enable
```

## What you get

Four tabs, all driven by what the headphones report they support:

- **Sound** — now playing (title, artist) with play/pause and track skip, headphone volume, Noise cancelling / Ambient / Off with ambient level and focus on voice, Speak-to-Chat with sensitivity and auto-resume timeout
- **Equalizer** — every preset the headphones offer, a live response curve, Clear Bass and the five bands of the custom presets, DSEE
- **Devices** — sound quality vs. stable connection, "connect to two devices", pairing mode, the paired device list with connect / disconnect / forget
- **Settings** — automatic power off, pause when taken off, touch sensor panel, voice guidance, NC/AMB button cycle, voice assistant, power off (with a confirmation step)

The header shows battery (colour-coded, charging state), codec, noise mode and
multipoint status at a glance. Sliders never react to the mouse wheel, so
scrolling the panel cannot change a setting by accident.

Right-click the bar icon to cycle Noise cancelling → Ambient → Off. Inside the
panel: `1`–`4` switch tabs, arrows or `hjkl` move, Enter / Space activate,
`x` forgets the selected paired device, `n` / `a` / `o` switch noise mode,
`p` toggles playback, `r` refreshes, Esc closes.

## Requirements

Omarchy 4.x (Quickshell shell), BlueZ, and the Python 3 modules `dbus` and
`gi` — both ship with a stock Omarchy install. Pair and connect the headphones
with the Bluetooth widget as usual; the control channel opens by itself.

Sony's phone app holds the control channel exclusively. If the panel says the
headphones are connected but never reach "Connected", close Sound Connect on
the phone (or disconnect the phone) and the plugin takes over automatically.

## Command line and keybindings

The same script the widget uses works from a terminal:

```sh
~/.config/omarchy/plugins/io.github.agusmoura.sony-headphones/sony-headphonesctl status
~/.config/omarchy/plugins/io.github.agusmoura.sony-headphones/sony-headphonesctl noise anc
~/.config/omarchy/plugins/io.github.agusmoura.sony-headphones/sony-headphonesctl --help
```

Hyprland keybindings can go through the shell IPC instead:

```lua
o.bind("SUPER SHIFT", "N", "omarchy-shell io.github.agusmoura.sony-headphones cycleNoise")
o.bind("SUPER SHIFT", "H", "omarchy-shell io.github.agusmoura.sony-headphones toggle")
```

Live state is published as JSON at
`~/.local/state/sony-headphones/status.json` for Waybar, scripts and the like.

## Settings

Open the widget settings from the bar (or edit `shell.json`):

| Key | Default | Meaning |
|---|---|---|
| `hideWhenDisconnected` | `false` | Remove the icon while no Sony headphones are connected |
| `deviceAddress` | `""` | Pin one Bluetooth address instead of the first Sony device found |
| `manageDaemon` | `true` | Let the widget start the control service. Turn off if you run `sony-headphonesctl daemon` yourself |

## How it works

`backend/transport.py` registers a BlueZ `Profile1` client for the Sony
service UUID and speaks the MDR frame protocol (framing, escaping, checksums,
ACK/sequence discipline). `backend/features.py` decodes state and builds
commands; `backend/daemon.py` keeps the connection open while the headphones
are connected, writes the state file atomically and takes commands over a
private Unix socket. The QML side only watches the file and runs the CLI.

Everything is unprivileged: private state directory (0700), socket 0600, no
network access, no telemetry.

## Development

```sh
python3 -m unittest discover -s tests   # backend, with real WH-1000XM5 captures
node tests/model.test.js                # QML-side model
omarchy plugin validate .
```

After editing `Panel.qml`, run `omarchy restart shell`; the bar widget hot
reloads but the loaded panel component does not.

## Credits

The panel layout, `Model.js` and the `status.json` schema started from
[sony-headphones-linux](https://github.com/VyomJain6904/sony-headphones-linux)
by Vyom Jain (MIT). Protocol details were verified against
[Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge) and
[mos9527/SonyHeadphonesClient](https://github.com/mos9527/SonyHeadphonesClient).
Not affiliated with Sony.
