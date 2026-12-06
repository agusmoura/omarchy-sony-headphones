"""Unit tests for the Python backend. Run: python3 -m unittest discover -s tests

Payloads are real captures from a WH-1000XM5 (firmware 2.4.1)."""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "backend"))

import transport as T   # noqa: E402
import features as F    # noqa: E402


class FramingTests(unittest.TestCase):
    def test_encode_matches_reference(self):
        # INIT request as sent by every known client
        self.assertEqual(T.encode(0x0C, 0, b"\x00\x00").hex(), "3e0c000000000200000e3c")

    def test_escape_roundtrip(self):
        payload = bytes([0x3E, 0x3C, 0x3D, 0x10, 0x3E])
        frames = T.Parser().feed(T.encode(0x0C, 1, payload))
        self.assertEqual(frames, [(0x0C, 1, payload)])

    def test_parser_handles_fragments_and_multiple_frames(self):
        raw = T.encode(0x01, 1, b"") + T.encode(0x0C, 1, bytes.fromhex("23002900"))
        parser = T.Parser()
        first = parser.feed(raw[:5])
        rest = parser.feed(raw[5:])
        self.assertEqual(first, [])
        self.assertEqual(rest, [(0x01, 1, b""), (0x0C, 1, bytes.fromhex("23002900"))])

    def test_bad_checksum_dropped(self):
        frame = bytearray(T.encode(0x0C, 0, b"\x22\x00"))
        frame[-2] ^= 0xFF
        self.assertEqual(T.Parser().feed(bytes(frame)), [])


class DecodeTests(unittest.TestCase):
    def setUp(self):
        self.sent = []
        self.hp = F.Headphones(lambda t, p: self.sent.append((t, bytes(p))))
        self.hp.start("WH-1000XM5")
        self.sent.clear()

    def feed(self, hexstr, table=F.T_CMD1):
        self.hp.handle(table, bytes.fromhex(hexstr))

    def test_init_and_capabilities(self):
        self.feed("0100030020160000")
        self.assertEqual(self.hp.protocol, 2)
        self.feed("07002110ff12ff13ff14ff23ff252120ff27ffd1193226500a6b06700190ffa10bc1ffc2ffe10de20f"
                  "f41493ff691ad212f927b028b22bb62af123fd1bfc09b8ffb7ff19ff")
        self.assertIn(0x6B, self.hp.caps)
        self.assertIn(0x50, self.hp.caps)
        self.assertIn(0xFC, self.hp.caps)
        snap = self.hp.snapshot()
        self.assertTrue(snap["capabilities"]["noise_cancelling"])
        self.assertTrue(snap["capabilities"]["equalizer"])
        self.assertTrue(snap["capabilities"]["shutdown"])
        self.assertFalse(snap["capabilities"]["battery_case"])

    def test_battery(self):
        self.feed("23002900")
        self.assertEqual(self.hp.battery, {"present": True, "level": 41, "charging": "no"})

    def test_noise_ambient_focus(self):
        self.feed("67170101010111")
        self.assertEqual(self.hp.noise, {"mode": "ambient", "ambient_level": 17, "focus_on_voice": True})
        self.feed("67170101000011")
        self.assertEqual(self.hp.noise["mode"], "anc")
        self.feed("67170100000011")
        self.assertEqual(self.hp.noise["mode"], "off")

    def test_equalizer_bands_and_presets(self):
        self.feed("5700a1060f090d0e060a")
        self.assertEqual(self.hp.eq["preset"], "user_1")
        self.assertEqual(self.hp.eq["clear_bass"], 5)
        self.assertEqual(self.hp.eq["bands"], [-1, 3, 4, -4, 0])
        self.feed("510006150c000010001100120013001400150016001700a000a100a200")
        self.assertEqual(self.hp.eq["available_presets"][:3], ["off", "bright", "excited"])
        self.assertEqual(len(self.hp.eq["available_presets"]), 12)

    def test_general_settings_are_matched_by_label(self):
        self.feed("d1d1000113544f5543485f50414e454c5f53455454494e4700")
        self.feed("d7d10001")
        self.feed("d1d20001124d554c5449504f494e545f53455454494e47294d554c5449504f494e545f"
                  "53455454494e475f53554d4d4152595f4c4441435f415641494c41424c45")
        self.feed("d7d20000")
        snap = self.hp.snapshot()
        self.assertTrue(snap["multipoint"]["enabled"])
        self.assertFalse(snap["behaviour"]["touch_sensor"])
        self.assertTrue(snap["capabilities"]["multipoint_toggle"])

    def test_auto_power_off(self):
        self.feed("2105021011")
        self.feed("27051000")
        snap = self.hp.snapshot()["power"]
        self.assertEqual(snap["auto_power_off"], "when_removed")
        self.assertEqual(snap["auto_power_off_options"], ["when_removed", "off"])

    def test_paired_device_list(self):
        mac = b"FC:70:2E:1C:4C:42"
        payload = bytes([0x37, 0x02, 0x01]) + mac + bytes([0x02, 0x00, 0x01, 0x04, 0x04]) + b"sage" + bytes([0x02])
        self.hp.handle(F.T_CMD2, payload)
        devs = self.hp.snapshot()["multipoint"]["devices"]
        self.assertEqual(devs[0]["name"], "sage")
        self.assertTrue(devs[0]["connected"])
        self.assertTrue(devs[0]["playing"])

    def test_voice_assistant(self):
        self.feed("f1040004303132ff")
        self.feed("f70430")
        snap = self.hp.snapshot()["voice_assistant"]
        self.assertEqual(snap["options"], ["phone", "google", "alexa", "none"])
        self.assertEqual(snap["current"], "phone")

    def test_alert_is_answered_positively(self):
        self.feed("99000601")
        self.assertEqual(self.sent[-1], (F.T_CMD1, bytes.fromhex("98000601")))


class CommandTests(unittest.TestCase):
    def setUp(self):
        self.sent = []
        self.hp = F.Headphones(lambda t, p: self.sent.append((t, bytes(p))))
        self.hp.caps = {0x6B, 0x50, 0xE2, 0xE1, 0xFC, 0x25, 0xF1, 0xA1, 0x23, 0x69}
        self.hp.caps2 = {0x32, 0x41}
        self.hp.ready = True
        self.hp.noise = {"mode": "ambient", "ambient_level": 17, "focus_on_voice": True}
        self.hp.eq["preset_id"] = 0xA1
        self.hp.eq["available_presets"] = ["off", "bright", "user_1"]
        self.hp.auto_off["options"] = ["when_removed", "off"]

    def last(self):
        return self.sent[-1][1].hex()

    def test_noise_commands(self):
        self.hp.apply("noise", ["anc"])
        self.assertEqual(self.last(), "68170101000111")
        self.hp.apply("noise", ["off"])
        self.assertEqual(self.last(), "68170100000111")
        self.hp.apply("ambient-level", ["10"])
        self.assertEqual(self.last(), "6817010101010a")
        self.hp.apply("focus-on-voice", ["off"])
        self.assertEqual(self.last(), "6817010101000a")

    def test_equalizer_commands(self):
        self.hp.apply("eq-preset", ["bright"])
        self.assertEqual(self.last(), "58001000")
        with self.assertRaises(F.CommandError):
            self.hp.apply("eq-preset", ["rock"])
        self.hp.apply("eq-bands", ["5", "-1", "3", "4", "-4", "0"])
        self.assertEqual(self.last(), "5800a1060f090d0e060a")

    def test_reversed_booleans(self):
        self.hp.apply("speak-to-chat", ["on"])
        self.assertEqual(self.last(), "f80c0001")
        self.hp.apply("pause-when-removed", ["off"])
        self.assertEqual(self.last(), "f80101")
        self.hp.apply("dsee", ["on"])
        self.assertEqual(self.last(), "e80101")
        self.hp.apply("voice-guidance", ["off"])
        self.assertEqual(self.sent[-1], (F.T_CMD2, bytes.fromhex("480101")))

    def test_auto_power_off_validation(self):
        with self.assertRaises(F.CommandError):
            self.hp.apply("auto-power-off", ["15min"])
        self.hp.apply("auto-power-off", ["off"])
        self.assertEqual(self.last(), "28051100")

    def test_device_and_power_off(self):
        self.hp.apply("device", ["connect", "c0:2c:5c:3e:32:fd"])
        self.assertEqual(self.sent[-1][1], bytes.fromhex("3c0201") + b"C0:2C:5C:3E:32:FD")
        self.hp.apply("power-off", [])
        self.assertEqual(self.last(), "240301")
        with self.assertRaises(F.CommandError):
            self.hp.apply("bogus", [])


if __name__ == "__main__":
    unittest.main()


class PeerDaemonTests(unittest.TestCase):
    """A second daemon (another bar) must exit with EXIT_PEER, not crash."""

    def _run_main(self, error_name):
        import tempfile
        from unittest import mock
        import dbus
        import daemon as D
        err = dbus.exceptions.DBusException("UUID already registered", name=error_name)
        with tempfile.TemporaryDirectory() as tmp, \
                mock.patch.dict(os.environ, {"XDG_STATE_HOME": tmp}), \
                mock.patch.object(D.dbus, "SystemBus"), \
                mock.patch.object(D.dbus.mainloop.glib, "DBusGMainLoop"), \
                mock.patch.object(D, "Daemon", side_effect=err):
            D.main(["daemon"])

    def test_profile_taken_exits_peer(self):
        import daemon as D
        with self.assertRaises(SystemExit) as cm:
            self._run_main("org.bluez.Error.NotPermitted")
        self.assertEqual(cm.exception.code, D.EXIT_PEER)

    def test_other_dbus_error_still_raises(self):
        import dbus
        with self.assertRaises(dbus.exceptions.DBusException):
            self._run_main("org.bluez.Error.Failed")
