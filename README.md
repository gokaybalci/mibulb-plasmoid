# Mi Bulb widget

A KDE Plasma 6 widget for Xiaomi Mi / Yeelight Wi-Fi bulbs (made for the Mi Smart LED Bulb Essential). It sits in the system tray and opens a popup in the style of Plasma's own Brightness & Color. It controls the bulb on your home network by itself, with no app running.

- On / off switch; middle-click the tray icon to switch the bulb on or off
- Brightness, white temperature and color sliders, plus **Custom…** color
- Presets: click to apply, right-click to delete, **Save current…** to add one
- Sunset: **Fade now** starts or stops a slow fade to a warm, dim light by the End time; **Dim every evening** starts it at Start each day. The bulb runs the fade itself
- **Configure…**: find the bulb with a Mi account QR code (no password typed in), or enter its IP and token; sunset times and end light
- Finds the bulb again when your router gives it a new IP

Light on the system: nothing runs in the background. Each action starts a small Python helper (`package/contents/code/bulb.py`) that talks to the bulb and exits in about a tenth of a second. The widget reads the bulb every 10 s while the popup is open and once a minute otherwise, for the icon.

Settings, the bulb's IP and token, and presets live in `~/.config/mibulb-plasmoid.json`, readable only by your user.

## Requirements

Plasma 6, `python3` with `cryptography`, and `requests` for the QR login only. Most distros ship these; on Fedora: `sudo dnf install python3-cryptography python3-requests`.

## Install

Download `mibulb-plasmoid.plasmoid` from the [latest release](../../releases/latest), then:

    kpackagetool6 -t Plasma/Applet -i mibulb-plasmoid.plasmoid

(or right-click the desktop → **Enter Edit Mode** → **Add Widgets…** → **Get New** → **Install Widget From Local File…**). From a clone of this repo, use `package` instead of the file name.

Then right-click the system tray's arrow → **Configure System Tray…** → **Entries**, and set **Mi Bulb** to *Always shown*. It can also go on a panel or the desktop like any widget. To update, run the same command with `-u` instead of `-i`:

    kpackagetool6 -t Plasma/Applet -u mibulb-plasmoid.plasmoid

then log out and back in (or `systemctl --user restart plasma-plasmashell`) so Plasma loads the new version.

## Tests

    python3 -m unittest

## Releasing

Releases are built by GitHub Actions ([release.yml](.github/workflows/release.yml)):

1. Set `Version` in [package/metadata.json](package/metadata.json), e.g. `"1.1"`.
2. Add a `## 1.1` section at the top of [CHANGELOG.md](CHANGELOG.md); it becomes the release notes.
3. Commit, then tag and push:

       git tag v1.1
       git push origin main v1.1

The workflow checks that the tag matches the version and has changelog notes, runs the tests, builds `mibulb-plasmoid.plasmoid` (`./build.sh`) and publishes the release with it attached.

## Credits and license

[0BSD](LICENSE). Exception: `package/contents/code/miqr.py` (Mi account QR login, ported from [Xiaomi-cloud-tokens-extractor](https://github.com/PiotrMachowski/Xiaomi-cloud-tokens-extractor) by Piotr Machowski) stays under the MIT License, notice kept in the file.
