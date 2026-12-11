"""Run: python3 -m unittest   (no bulb or network needed)."""
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parent / "package" / "contents" / "code"))
import bulb  # noqa: E402


class FakeBulb:
    """Answers like a Yeelight bulb and records every command."""
    sent = []

    def __init__(self, *args, **kwargs):
        pass

    state = {}

    def send(self, cmd, params, retry_count=None):
        FakeBulb.sent.append((cmd, params[0] if params else None))
        s = FakeBulb.state
        if cmd == "get_prop":
            return [s[p] for p in params]
        if cmd == "set_power":
            s["power"] = params[0]
        elif cmd == "set_rgb":
            s.update(color_mode="1", rgb=str(params[0]))
        elif cmd == "set_ct_abx":
            s.update(color_mode="2", ct=str(params[0]))
        elif cmd == "set_bright":
            s["bright"] = str(params[0])
        elif cmd == "start_cf":
            s["flowing"] = "1"
        elif cmd == "stop_cf":
            s["flowing"] = "0"
        return ["ok"]


class HelperTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.config = Path(tmp.name) / "mibulb.json"
        # The app's own keys must survive the widget's saves.
        self.config.write_text(json.dumps({"ip": "192.0.2.1", "token": "ab" * 16, "theme": "light", "presets": []}))
        for p in (mock.patch.object(bulb, "CONFIG", self.config), mock.patch.object(bulb, "Device", FakeBulb)):
            p.start()
            self.addCleanup(p.stop)
        FakeBulb.sent = []
        FakeBulb.state = {"power": "on", "bright": "62", "ct": "2700", "rgb": "0", "color_mode": "2", "hue": "0", "sat": "0", "flowing": "0"}

    def test_controls_presets_and_sunset(self):
        self.assertEqual(bulb.run("state", "")["bright"], 62)
        out = bulb.run("hue", "120")
        self.assertEqual((out["mode"], out["color"], out["hue"]), ("rgb", "#00ff00", 120))
        self.assertEqual(bulb.run("save", " Green ")["presets"], [{"name": "Green", "bright": 62, "color": "#00ff00"}])
        bulb.run("power", "off")
        self.assertTrue(bulb.run("preset", "0")["on"])  # a preset turns the bulb on first
        self.assertTrue(bulb.run("sunset", "")["fading"])
        FakeBulb.sent = []
        out = bulb.run("bright", "80")  # a change stops the fade first: the bulb would keep fading
        self.assertEqual([c for c, _ in FakeBulb.sent if c != "get_prop"], ["stop_cf", "set_bright"])
        self.assertFalse(out["fading"])
        bulb.run("delete", "0")
        saved = json.loads(self.config.read_text())
        self.assertEqual((saved["presets"], saved["theme"]), ([], "light"))

    def test_setup_checks_token_and_times(self):
        self.assertIn("token", self.run_main("setup", '{"token": "xyz"}')["error"])
        self.assertIn("HH:MM", self.run_main("setup", '{"sunset_start": "25:00"}')["error"])
        bulb.run("setup", '{"sunset_start": "19:30", "sunset_daily": true}')
        self.assertEqual(bulb.run("state", "")["sunset"], "19:30–21:00")
        self.config.write_text("{}")
        self.assertEqual(bulb.run("state", ""), {"configured": False})

    def run_main(self, *argv):
        with mock.patch.object(bulb.sys, "argv", ["bulb.py", *argv]), mock.patch("builtins.print") as out:
            bulb.main()
        return json.loads(out.call_args[0][0])


if __name__ == "__main__":
    unittest.main()
