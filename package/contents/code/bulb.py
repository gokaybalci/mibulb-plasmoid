"""The widget's link to the bulb: one short run per action, then exit, so nothing stays in memory.

Usage: bulb.py <command> [arg]. Prints the bulb's state (or {"error": ...}) as one JSON object.
Shares ~/.config/mibulb.json with the Mi Bulb app (same bulb, presets and sunset settings).
miio_lite.py and miqr.py are copies of the app's files.
"""
import colorsys
import datetime as dt
import json
import os
import re
import socket
import sys
import time
from pathlib import Path

from miio_lite import HELLO, Device, parse_header

CONFIG = Path.home() / ".config" / "mibulb.json"
RUNTIME = Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp"))
QR_FILE, FOUND_FILE = RUNTIME / "mibulb-qr.png", RUNTIME / "mibulb-found.json"
DEFAULTS = {"ip": "", "token": "", "presets": [], "sunset_daily": False, "sunset_start": "18:00", "sunset_end": "21:00",
            "sunset_bright": 1, "sunset_ct": 1700, "sunset_off": False}
# Rough colour of white light per kelvin, only for drawing (same stops as the app).
CT_STOPS = [(1700, (255, 138, 42)), (4000, (255, 241, 220)), (6500, (188, 212, 255))]
PROPS = ["power", "bright", "ct", "rgb", "color_mode", "hue", "sat", "flowing"]


def load_config():
    return {**DEFAULTS, **(json.loads(CONFIG.read_text()) if CONFIG.exists() else {})}


def save_config(cfg):
    # Re-read first: the app may have saved since we loaded; only our keys change.
    disk = json.loads(CONFIG.read_text()) if CONFIG.exists() else {}
    disk.update({k: cfg[k] for k in DEFAULTS})
    CONFIG.parent.mkdir(parents=True, exist_ok=True)
    tmp = CONFIG.with_suffix(".widget.tmp")
    # Private from the start (the token gives full control of the bulb), and swapped in whole.
    with os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        json.dump(disk, f)
    os.replace(tmp, CONFIG)


def private_write(path, data):
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb") as f:
        f.write(data)


def ct_hex(kelvin):
    for (k0, c0), (k1, c1) in zip(CT_STOPS, CT_STOPS[1:]):
        if kelvin <= k1:
            t = max(0.0, (kelvin - k0) / (k1 - k0))
            return "#%02x%02x%02x" % tuple(round(a + (b - a) * t) for a, b in zip(c0, c1))
    return "#%02x%02x%02x" % CT_STOPS[-1][1]


def hsv_rgb(hue, sat=100):
    r, g, b = colorsys.hsv_to_rgb(hue / 360, sat / 100, 1)
    return (round(r * 255) << 16) | (round(g * 255) << 8) | round(b * 255)


def rgb_hue(rgb):
    return round(colorsys.rgb_to_hsv((rgb >> 16 & 255) / 255, (rgb >> 8 & 255) / 255, (rgb & 255) / 255)[0] * 360) % 360


def day_minutes(hhmm):
    h, m = hhmm.split(":")
    return int(h) * 60 + int(m)


def fade_minutes(cfg, now=None):
    """Minutes left until End while between Start and End (the window may cross midnight); outside it, 30."""
    now = now or dt.datetime.now()
    start, end = day_minutes(cfg["sunset_start"]), day_minutes(cfg["sunset_end"])
    left = (end - now.hour * 60 - now.minute) % 1440
    if not 0 < left <= (end - start) % 1440:
        return 30
    # Wall-clock minutes, then real time: a fade across a daylight-saving change is an hour shorter or longer.
    at_end = (now + dt.timedelta(minutes=left)).replace(second=0, microsecond=0)
    return max(1, round((at_end.astimezone() - now.astimezone()).total_seconds() / 60))


def discover(seconds=6):
    """Broadcast a miIO hello; returns the IPs of every Xiaomi device that answers."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    s.settimeout(1)
    found, deadline = set(), time.time() + seconds
    try:
        while time.time() < deadline:
            s.sendto(HELLO, ("<broadcast>", 54321))  # bulbs answer unreliably, so repeat every second
            try:
                while True:
                    data, (ip, _) = s.recvfrom(1024)
                    try:
                        parse_header(data)
                        found.add(ip)
                    except ValueError:
                        pass
            except socket.timeout:
                pass
    except OSError:
        pass
    finally:
        s.close()
    return found


class Bulb:
    def __init__(self, cfg):
        self.cfg = cfg
        self.dev = Device(cfg["ip"], cfg["token"], timeout=2)
        self.searched = False

    def send(self, cmd, params):
        try:
            return self.dev.send(cmd, params, retry_count=1)
        except OSError:  # timed out: the router may have given the bulb a new IP
            if self.searched or not self.find_new_ip():
                raise RuntimeError("Bulb not reachable")
            return self.send(cmd, params)

    def find_new_ip(self):
        """Only the bulb itself answers its own token. Saves its new IP."""
        self.searched = True
        tried = {self.cfg["ip"]}
        for _ in range(3):  # the bulb often misses the first scan after a failed call (seen live)
            for ip in discover() - tried:
                tried.add(ip)
                try:
                    Device(ip, self.cfg["token"], timeout=2).send("get_prop", ["power"])
                except Exception:
                    continue
                self.cfg["ip"] = ip
                save_config(self.cfg)
                self.dev = Device(ip, self.cfg["token"], timeout=2)
                return True
        return False

    def props(self):
        return dict(zip(PROPS, self.send("get_prop", PROPS)))

    def stop_fade(self, p=None):
        # The bulb keeps a flow running through set_bright (seen live), so stop it before any change.
        if (p or self.props())["flowing"] == "1":
            self.send("stop_cf", [])
            if self.cfg["sunset_off"]:  # the bulb has one sleep timer; leave one set elsewhere alone
                self.send("cron_del", [0, 0])

    def sunset(self):
        cfg, minutes = self.cfg, fade_minutes(self.cfg)
        self.send("set_power", ["on", "smooth", 300])  # an off bulb ignores the fade (seen live)
        # One step in white mode (2), then stay at the end (action 1); the off is the sleep timer, as stop_cf would run action 2.
        self.send("start_cf", [1, 1, f"{minutes * 60_000},2,{cfg['sunset_ct']},{cfg['sunset_bright']}"])
        if cfg["sunset_off"]:
            self.send("cron_add", [0, minutes])


def state(cfg, p):
    # color_mode: 1 = RGB, 2 = white (ct), 3 = HSV; HSV counts as a colour like RGB.
    mode = "rgb" if p["color_mode"] in ("1", "3") else "ct"
    rgb = hsv_rgb(int(p["hue"]), int(p["sat"])) if p["color_mode"] == "3" else int(p["rgb"] or 0)
    presets = [{"name": q["name"], "bright": q["bright"], "color": ct_hex(q["ct"]) if q["mode"] == "ct" else "#%06x" % q["rgb"]}
               for q in cfg["presets"]]
    return {"configured": True, "on": p["power"] == "on", "bright": int(p["bright"]), "ct": int(p["ct"]),
            "hue": rgb_hue(rgb), "mode": mode, "rgb": rgb,
            "color": "#%06x" % rgb if mode == "rgb" else ct_hex(int(p["ct"])), "fading": p["flowing"] == "1",
            "presets": presets, "sunset": f"{cfg['sunset_start']}–{cfg['sunset_end']}", "ip": cfg["ip"],
            "sunset_settings": {k: cfg[k] for k in DEFAULTS if k.startswith("sunset_")}}


def login():
    """Mi account QR login: writes the QR image for the widget, waits for the scan, saves the bulb (or lists several)."""
    from miqr import QrLogin  # only here: needs requests, which control never does
    q = QrLogin()
    private_write(QR_FILE, q.start())
    try:
        q.wait()
    finally:
        QR_FILE.unlink(missing_ok=True)
    devices = q.devices()
    lights = [d for d in devices if d.get("model", "").startswith("yeelink.light")] or devices
    if not lights:
        raise RuntimeError("Logged in, but no devices were found on this account.")
    found = [{"name": f"{d.get('name')} ({d.get('model')}, {d.get('localip') or 'no IP'}, ID {d.get('did')})",
              "ip": d.get("localip") or "", "token": d.get("token") or ""} for d in lights]
    private_write(FOUND_FILE, json.dumps(found).encode())
    return found


def pick(cfg, i):
    found = json.loads(FOUND_FILE.read_text())
    cfg.update(ip=found[i]["ip"], token=found[i]["token"])
    save_config(cfg)
    FOUND_FILE.unlink(missing_ok=True)


def run(cmd, arg):
    cfg = load_config()
    if cmd == "login":
        found = login()
        if len(found) == 1:
            pick(cfg, 0)
        else:
            return {"configured": False, "choose": [d["name"] for d in found]}  # tokens stay in the private file
    elif cmd == "pick":
        pick(cfg, int(arg))
    elif cmd == "setup":  # {"ip", "token", "sunset_*"} from the widget's setup page
        new = json.loads(arg)
        if "token" in new and not re.fullmatch("[0-9a-fA-F]{32}", new["token"]):
            raise ValueError("The token must be 32 characters of 0-9 and a-f.")
        for key in ("sunset_start", "sunset_end"):
            if key in new and not re.fullmatch(r"([01]\d|2[0-3]):[0-5]\d", new[key]):
                raise ValueError("Sunset times are HH:MM, e.g. 18:00.")
        cfg.update({k: v for k, v in new.items() if k in DEFAULTS and k != "presets"})
        save_config(cfg)
    if not cfg["token"] or not cfg["ip"]:
        return {"configured": False}

    bulb = Bulb(cfg)
    p = bulb.props()
    if cmd in ("bright", "ct", "hue", "rgb", "preset", "power", "sunset", "auto"):
        if cmd == "auto":  # "Dim every evening": only a lit bulb that isn't fading already
            if p["power"] == "on" and p["flowing"] == "0":
                bulb.sunset()
        elif cmd == "sunset":
            bulb.stop_fade(p) if p["flowing"] == "1" else bulb.sunset()
        else:
            bulb.stop_fade(p)
            if cmd == "power":
                bulb.send("set_power", [arg, "smooth", 300])
            elif cmd == "bright":
                bulb.send("set_bright", [int(arg), "smooth", 300])
            elif cmd == "ct":
                bulb.send("set_ct_abx", [int(arg), "smooth", 300])
            elif cmd in ("hue", "rgb"):
                bulb.send("set_rgb", [hsv_rgb(int(arg)) if cmd == "hue" else int(arg) & 0xFFFFFF, "smooth", 300])
            elif cmd == "preset":
                q = cfg["presets"][int(arg)]
                bulb.send("set_power", ["on", "smooth", 300])  # the bulb ignores colour changes while off
                if q["mode"] == "rgb":
                    bulb.send("set_rgb", [q["rgb"], "smooth", 300])
                else:
                    bulb.send("set_ct_abx", [q["ct"], "smooth", 300])
                bulb.send("set_bright", [q["bright"], "smooth", 300])
        p = bulb.props()
    elif cmd == "save":
        s = state(cfg, p)
        q = {"name": arg.strip(), "mode": s["mode"], "bright": s["bright"], "ct": s["ct"], "rgb": s["rgb"]}
        names = [x["name"] for x in cfg["presets"]]
        if q["name"] in names:  # same name replaces, keeping its place
            cfg["presets"][names.index(q["name"])] = q
        elif q["name"]:
            cfg["presets"].append(q)
        save_config(cfg)
    elif cmd == "delete":
        del cfg["presets"][int(arg)]
        save_config(cfg)
    return state(cfg, p)


def main():
    cmd, arg = (sys.argv + ["state", ""])[1:3]
    try:
        out = run(cmd, arg)
    except Exception as e:
        out = {"error": str(e) or type(e).__name__}
    print(json.dumps(out))


if __name__ == "__main__":
    main()
