# Changelog

Each `## <version>` section becomes the notes of the GitHub release for tag `v<version>`.

## 1.0
First release: a KDE Plasma 6 system tray widget that controls a Xiaomi Mi / Yeelight Wi-Fi bulb on your home network, with no other app running.

- On / off switch (middle-click the tray icon to toggle), brightness, white temperature and color sliders, custom color
- Presets: save the current light, click to apply, right-click to delete
- Sunset: a slow fade to a warm, dim light by an End time, now or every evening, optionally turning off at the end
- Setup inside the popup: Mi account QR login (no password typed in) or IP + token by hand
- Finds the bulb again when your router gives it a new IP
- Light: nothing runs in the background; each action is a short Python helper run

Needs Plasma 6 and `python3` with `cryptography` (and `requests` for the QR login).

Install:

    kpackagetool6 -t Plasma/Applet -i mibulb-plasmoid.plasmoid

then add **Mi Bulb** in Configure System Tray → Entries.
