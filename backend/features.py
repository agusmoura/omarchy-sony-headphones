"""Sony MDR v2 feature layer: init sequence, state decoding, commands.

Byte layouts follow libmdr (mos9527/SonyHeadphonesClient) and Gadgetbridge.
"""
import logging
from gi.repository import GLib

log = logging.getLogger("sony.features")

T_CMD1, T_CMD2 = 0x0C, 0x0E


class CommandError(Exception):
    pass


# ---- enums -------------------------------------------------------------
CODECS = {0x00: "unknown", 0x01: "sbc", 0x02: "aac", 0x10: "ldac", 0x20: "aptx", 0x21: "aptx_hd", 0x30: "lc3"}
CHARGING = {0x00: "no", 0x01: "yes", 0x02: "unknown", 0x03: "complete"}
EQ_PRESETS = {
    0x00: "off", 0x01: "rock", 0x02: "pop", 0x03: "jazz", 0x04: "dance", 0x05: "edm", 0x06: "r_and_b_hip_hop",
    0x07: "acoustic", 0x10: "bright", 0x11: "excited", 0x12: "mellow", 0x13: "relaxed", 0x14: "vocal",
    0x15: "treble", 0x16: "bass", 0x17: "speech", 0x20: "gaming", 0x21: "fps_1", 0x22: "fps_2", 0x23: "fps_3",
    0x30: "heavy", 0x31: "clear", 0x32: "hard", 0x33: "soft", 0xA0: "custom", 0xA1: "user_1", 0xA2: "user_2",
    0xA3: "user_3", 0xA4: "user_5", 0xA5: "user_5",
}
EQ_PRESET_IDS = {v: k for k, v in EQ_PRESETS.items()}
DSEE_TYPES = {0x00: "hx", 0x01: "standard", 0x02: "hx_ai", 0x03: "ultimate"}
PRIORITY = {0x00: "quality", 0x01: "stable", 0x02: "low_latency"}
PRIORITY_IDS = {v: k for k, v in PRIORITY.items()}
STC_SENS = {0x00: "auto", 0x01: "high", 0x02: "low"}
STC_TIME = {0x00: "short", 0x01: "medium", 0x02: "long", 0x03: "manual"}
AUTO_OFF = {0x00: "5min", 0x01: "30min", 0x02: "60min", 0x03: "180min", 0x04: "15min", 0x10: "when_removed", 0x11: "off"}
AUTO_OFF_IDS = {v: k for k, v in AUTO_OFF.items()}
NC_BUTTON = {0x01: "nc_asm_off", 0x02: "nc_asm", 0x03: "nc_off", 0x04: "asm_off", 0x00: "none"}
NC_BUTTON_IDS = {v: k for k, v in NC_BUTTON.items()}
PLAYBACK = {0x00: "unknown", 0x01: "playing", 0x02: "paused", 0x03: "stopped"}
VOICE_ASSISTANT = {0x30: "phone", 0x31: "google", 0x32: "alexa", 0x33: "tencent", 0x34: "sony", 0xFF: "none"}
VOICE_ASSISTANT_IDS = {v: k for k, v in VOICE_ASSISTANT.items()}
PLAY_CTRL = {"pause": 0x01, "next": 0x02, "previous": 0x03, "stop": 0x06, "play": 0x07}

# Table-1 function ids -> capability names published to the UI
CAP_T1 = {
    0x12: "codec", 0x13: "dsee_indicator", 0x20: "battery_single", 0x21: "battery_left_right", 0x22: "battery_case",
    0x23: "shutdown", 0x24: "auto_power_off", 0x25: "auto_power_off", 0x50: "equalizer", 0x6B: "noise_cancelling",
    0x69: "noise_control_button", 0x70: "adaptive_ambient_sound", 0xA1: "playback_control", 0xD1: "general_setting_1",
    0xD2: "general_setting_2", 0xE1: "connection_mode", 0xE2: "dsee", 0xF1: "auto_pause", 0xF4: "voice_assistant",
    0xFC: "speak_to_chat", 0xFD: "quick_access", 0x90: "alerts",
}
CAP_T2 = {0x30: "paired_device_management", 0x32: "paired_device_management", 0x31: "source_switch",
          0x40: "voice_guidance", 0x41: "voice_guidance", 0x42: "voice_guidance_volume", 0x43: "voice_guidance_volume",
          0x50: "safe_listening", 0x52: "safe_listening"}

USAGE = """commands:
  status | refresh | panel-open | panel-close
  noise off|anc|ambient          ambient-level 0..20        focus-on-voice on|off
  speak-to-chat on|off           speak-to-chat-sensitivity auto|high|low
  speak-to-chat-timeout short|medium|long|manual
  eq-preset <name>               eq-bands <cb> <400> <1k> <2.5k> <6.3k> <16k>   (-10..10)
  dsee on|off                    connection quality|stable
  auto-power-off off|5min|15min|30min|60min|180min|when_removed
  pause-when-removed on|off      voice-guidance on|off      voice-guidance-volume -2..2
  nc-button nc_asm_off|nc_asm|nc_off|asm_off
  multipoint on|off              touch-sensor on|off
  voice-assistant phone|google|alexa|none
  device connect|disconnect <MAC>   pairing on|off
  volume 0..100                  playback play|pause|next|previous
  power-off
"""


def onoff(b):        # OnOffSettingValue: 0 = ON
    return b == 0x00


def onoff_byte(v):
    return 0x00 if v else 0x01


def parse_bool(s):
    if s in ("on", "true", "1"):
        return True
    if s in ("off", "false", "0"):
        return False
    raise CommandError("expected on or off")


class Headphones:
    """Protocol state machine. `send(dtype, payload)` is injected; `on_change()` fires on state changes."""

    INIT_TIMEOUT_MS = 8000

    def __init__(self, send):
        self._send = send
        self.on_change = lambda: None
        self.reset()

    def reset(self):
        self.ready = False
        self.caps = set()
        self.caps2 = set()
        self.pending = set()
        self.init_timer = None
        self.name = ""
        self.model = ""
        self.firmware = ""
        self.protocol = 0
        self.codec = "unknown"
        self.battery = {"level": -1, "charging": "unknown", "present": False}
        self.noise = {"mode": "unknown", "ambient_level": 0, "focus_on_voice": False}
        self.nc_button = "unknown"
        self.eq = {"preset": "unknown", "preset_id": 0xA1, "bands": [], "clear_bass": 0, "available_presets": [],
                   "preset_names": {}}
        self.dsee = {"enabled": False, "type": "unknown"}
        self.priority = "unknown"
        self.stc = {"enabled": False, "sensitivity": "unknown", "timeout": "unknown"}
        self.auto_off = {"current": "unknown", "last": 0x00, "options": []}
        self.pause_when_removed = None
        self.voice_guidance = {"enabled": None, "volume": 0}
        self.gs = {}          # general settings: n -> {"label", "summary", "value"}
        self.playback = {"status": "unknown", "volume": 0, "volume_max": 30, "title": "", "artist": "", "album": ""}
        self.multipoint = {"pairing": False, "devices": []}
        self.peri_type = 0x02
        self.voice_assistant = {"current": "unknown", "options": []}

    # ---- sending helpers ----------------------------------------------
    def get(self, payload, table=T_CMD1, track=True):
        if track:
            self.pending.add((table, payload[0] + 1, payload[1] if len(payload) > 1 else None))
        self._send(table, bytes(payload))

    def set(self, payload, table=T_CMD1):
        self._send(table, bytes(payload))

    # ---- init ----------------------------------------------------------
    def start(self, name):
        self.name = name
        self.get(b"\x00\x00")
        self.init_timer = GLib.timeout_add(self.INIT_TIMEOUT_MS, self._init_timeout)

    def _init_timeout(self):
        self.init_timer = None
        if not self.ready:
            log.warning("init timeout, pending=%s; marking ready anyway", sorted(self.pending))
            self.pending.clear()
            self._mark_ready()
        return False

    def _after_init(self):
        self.get(b"\x04\x01")
        self.get(b"\x04\x02")
        self.get(b"\x06\x00")

    def _after_caps(self):
        g = self.get
        g(b"\x12\x02")
        g(b"\x22\x00")
        g(b"\x66\x17")
        if 0x69 in self.caps:
            g(b"\x66\x30")
        if 0x50 in self.caps:
            g(b"\x50\x00")
            g(b"\x56\x00")
        if 0xE2 in self.caps:
            g(b"\xe0\x01")
            g(b"\xe6\x01")
        if 0xE1 in self.caps:
            g(b"\xe6\x00")
        if 0xFC in self.caps:
            g(b"\xf6\x0c")
            g(b"\xfa\x0c")
        if 0x25 in self.caps:
            g(b"\x20\x05")
            g(b"\x26\x05")
        if 0xF1 in self.caps:
            g(b"\xf6\x01")
        for n in (0xD1, 0xD2, 0xD3, 0xD4):
            if n in self.caps:
                g(bytes([0xD0, n, 0x01]))
                g(bytes([0xD6, n]))
        if 0xA1 in self.caps:
            g(b"\xa0\x01")
            g(b"\xa6\x20")
            g(b"\xa2\x01")
            g(b"\xa6\x01")
        if 0xF4 in self.caps:
            g(b"\xf0\x04")
            g(b"\xf6\x04")
        if 0x90 in self.caps:
            self.set(b"\x94\x00\x00")
        self.get(b"\x06\x00", T_CMD2)

    def _after_caps2(self):
        g = self.get
        if 0x32 in self.caps2 or 0x30 in self.caps2:
            self.peri_type = 0x02 if 0x32 in self.caps2 else 0x00
            g(bytes([0x32, self.peri_type]), T_CMD2)
            g(bytes([0x36, self.peri_type]), T_CMD2)
        if self.caps2 & {0x40, 0x41, 0x42, 0x43}:
            g(b"\x46\x01", T_CMD2)
        if self.caps2 & {0x42, 0x43}:
            g(b"\x46\x20", T_CMD2)
        self._check_ready()

    def _check_ready(self):
        if not self.ready and not self.pending:
            self._mark_ready()

    def _mark_ready(self):
        self.ready = True
        if self.init_timer:
            GLib.source_remove(self.init_timer)
            self.init_timer = None
        log.info("synchronized: %s fw %s codec %s", self.model or self.name, self.firmware, self.codec)
        self.on_change()

    def refresh(self):
        self.get(b"\x22\x00", track=False)
        self.get(b"\x66\x17", track=False)
        self.get(b"\x56\x00", track=False)
        self.get(b"\x12\x02", track=False)
        if self.caps2 & {0x30, 0x32}:
            self.get(bytes([0x36, self.peri_type]), T_CMD2, track=False)

    # ---- receive -------------------------------------------------------
    def handle(self, dtype, p):
        if not p:
            return
        cmd = p[0]
        sub = p[1] if len(p) > 1 else None
        key = (dtype, cmd, sub)
        self.pending.discard(key)
        try:
            if dtype == T_CMD1:
                self._handle_t1(cmd, sub, p)
            elif dtype == T_CMD2:
                self._handle_t2(cmd, sub, p)
        except (IndexError, KeyError) as e:
            log.warning("could not decode %02x %s: %s", dtype, p.hex(), e)
        if self.ready:
            self.on_change()
        else:
            self._check_ready()

    def _handle_t1(self, cmd, sub, p):
        if cmd == 0x01:                       # INIT reply
            self.protocol = 2 if len(p) >= 8 else 1
            self._after_init()
        elif cmd == 0x05:                     # device info
            if sub == 0x01:
                self.model = p[3:3 + p[2]].decode("utf-8", "replace")
            elif sub == 0x02:
                self.firmware = p[3:3 + p[2]].decode("utf-8", "replace")
        elif cmd == 0x07:                     # capabilities
            n = p[2]
            self.caps = {p[3 + 2 * i] for i in range(n)}
            log.info("table-1 capabilities: %s", " ".join(f"{c:02x}" for c in sorted(self.caps)))
            self._after_caps()
        elif cmd in (0x13, 0x15) and sub == 0x02:
            self.codec = CODECS.get(p[2], "unknown")
        elif cmd in (0x23, 0x25) and sub == 0x00:
            self.battery = {"present": True, "level": p[2], "charging": CHARGING.get(p[3], "unknown")}
        elif cmd in (0x67, 0x69):
            if sub == 0x17 and len(p) >= 7:
                effect, mode, asm_mode, level = p[3], p[4], p[5], p[6]
                self.noise = {"mode": "off" if effect == 0 else ("anc" if mode == 0 else "ambient"),
                              "ambient_level": level, "focus_on_voice": asm_mode == 0x01}
            elif sub == 0x30:
                self.nc_button = NC_BUTTON.get(p[2], "unknown")
        elif cmd == 0x51 and sub == 0x00:     # available presets
            n = p[4]
            i = 5
            names = {}
            order = []
            for _ in range(n):
                pid, ln = p[i], p[i + 1]
                nm = p[i + 2:i + 2 + ln].decode("utf-8", "replace")
                key = EQ_PRESETS.get(pid, f"preset_{pid:02x}")
                names[key] = nm
                order.append(key)
                i += 2 + ln
            self.eq["available_presets"] = order
            self.eq["preset_names"] = names
        elif cmd in (0x57, 0x59) and sub == 0x00:
            pid, n = p[2], p[3]
            self.eq["preset_id"] = pid
            self.eq["preset"] = EQ_PRESETS.get(pid, f"preset_{pid:02x}")
            vals = [b - 10 for b in p[4:4 + n]] if n == 6 else [b - 6 for b in p[4:4 + n]]
            if n == 6:
                self.eq["clear_bass"] = vals[0]
                self.eq["bands"] = vals[1:]
            else:
                self.eq["bands"] = vals
        elif cmd == 0xE1 and sub == 0x01:
            self.dsee["type"] = DSEE_TYPES.get(p[2], "unknown")
        elif cmd in (0xE7, 0xE9):
            if sub == 0x01:
                self.dsee["enabled"] = p[2] == 0x01
            elif sub == 0x00:
                self.priority = PRIORITY.get(p[2], "unknown")
        elif cmd in (0xF7, 0xF9):
            if sub == 0x0C:
                self.stc["enabled"] = onoff(p[2])
            elif sub == 0x01:
                self.pause_when_removed = onoff(p[2])
            elif sub == 0x04:
                self.voice_assistant["current"] = VOICE_ASSISTANT.get(p[2], "unknown")
        elif cmd in (0xFB, 0xFD) and sub == 0x0C:
            self.stc["sensitivity"] = STC_SENS.get(p[2], "unknown")
            self.stc["timeout"] = STC_TIME.get(p[3], "unknown")
        elif cmd == 0x21 and sub == 0x05:
            self.auto_off["options"] = [AUTO_OFF.get(b, f"0x{b:02x}") for b in p[3:3 + p[2]]]
        elif cmd in (0x27, 0x29) and sub == 0x05:
            self.auto_off.update({"current": AUTO_OFF.get(p[2], "unknown"), "last": p[3]})
        elif cmd == 0xD1:                     # general setting description
            n = sub
            i = 4
            subject = p[i + 1:i + 1 + p[i]].decode("utf-8", "replace")
            i += 1 + p[i]
            summary = p[i + 1:i + 1 + p[i]].decode("utf-8", "replace") if i < len(p) else ""
            self.gs.setdefault(n, {})
            self.gs[n].update({"label": subject, "summary": summary})
        elif cmd in (0xD7, 0xD9):
            self.gs.setdefault(sub, {})
            self.gs[sub]["value"] = onoff(p[3])
        elif cmd == 0xA1 and sub == 0x01:
            self.playback["volume_max"] = p[2] or 30
        elif cmd in (0xA3, 0xA5) and sub == 0x01:
            self.playback["status"] = PLAYBACK.get(p[3], "unknown")
        elif cmd in (0xA7, 0xA9):
            if sub == 0x20:
                self.playback["volume"] = p[2]
            elif sub == 0x01:
                i = 2
                fields = []
                for _ in range(4):
                    if i + 1 >= len(p):
                        break
                    status, ln = p[i], p[i + 1]
                    fields.append(p[i + 2:i + 2 + ln].decode("utf-8", "replace") if status == 0x02 else "")
                    i += 2 + ln
                if len(fields) >= 3:
                    self.playback.update({"title": fields[0], "album": fields[1], "artist": fields[2]})
        elif cmd == 0xF1 and sub == 0x04:     # voice assistant capability: keyType, n, ids...
            n = p[3]
            self.voice_assistant["options"] = [VOICE_ASSISTANT.get(b, f"0x{b:02x}") for b in p[4:4 + n]]
        elif cmd == 0x99 and sub == 0x00:     # alert -> answer positive
            log.info("alert %02x action %02x; answering positive", p[2], p[3])
            self.set(bytes([0x98, 0x00, p[2], 0x01]))

    def _handle_t2(self, cmd, sub, p):
        if cmd == 0x07:
            n = p[2]
            self.caps2 = {p[3 + 2 * i] for i in range(n)}
            log.info("table-2 capabilities: %s", " ".join(f"{c:02x}" for c in sorted(self.caps2)))
            self._after_caps2()
        elif cmd in (0x33, 0x35):
            self.multipoint["pairing"] = p[2] == 0x01
        elif cmd in (0x37, 0x39) and sub in (0x00, 0x02):
            n = p[2]
            i = 3
            devs = []
            for _ in range(n):
                mac = p[i:i + 17].decode("ascii", "replace")
                i += 17
                conn = p[i]
                i += 1
                if sub == 0x02:
                    i += 3       # class of device
                ln = p[i]
                nm = p[i + 1:i + 1 + ln].decode("utf-8", "replace")
                i += 1 + ln
                devs.append({"address": mac, "name": nm, "connected": conn != 0, "slot": conn})
            active = p[i] if i < len(p) else 0
            for d in devs:
                d["playing"] = d["connected"] and d["slot"] == active
            self.multipoint["devices"] = devs
        elif cmd == 0x3D:
            log.info("peripheral action result: %s", p.hex())
            self.get(bytes([0x36, self.peri_type]), T_CMD2, track=False)
        elif cmd in (0x47, 0x49):
            if sub == 0x01:
                self.voice_guidance["enabled"] = onoff(p[2])
            elif sub == 0x20:
                self.voice_guidance["volume"] = int.from_bytes(p[2:3], "big", signed=True)

    def _gs_slot(self, needle):
        """General settings are device-described; find the slot whose label mentions `needle`."""
        for n, g in self.gs.items():
            if needle in g.get("label", "").upper() and "value" in g:
                return n
        return None

    # ---- snapshot -------------------------------------------------------
    def snapshot(self):
        caps = {name: False for name in set(CAP_T1.values()) | set(CAP_T2.values())}
        for c in self.caps:
            if c in CAP_T1:
                caps[CAP_T1[c]] = True
        for c in self.caps2:
            if c in CAP_T2:
                caps[CAP_T2[c]] = True
        caps["ambient_sound"] = caps["noise_cancelling"]
        caps["playback_volume"] = caps["playback_control"]
        caps["playback_metadata"] = caps["playback_control"]
        mp, touch = self._gs_slot("MULTIPOINT"), self._gs_slot("TOUCH")
        caps["multipoint_toggle"] = mp is not None
        caps["touch_sensor"] = touch is not None
        vmax = self.playback["volume_max"] or 30
        empty = {"present": False, "level": -1, "charging": "unknown"}
        return {
            "device": {"name": self.name, "model": self.model, "firmware": self.firmware,
                       "protocol": self.protocol, "codec": self.codec},
            "battery": {"main": self.battery, "left": empty, "right": empty, "case": empty},
            "capabilities": caps,
            "noise": {"mode": self.noise["mode"], "ambient_level": self.noise["ambient_level"],
                      "focus_on_voice": self.noise["focus_on_voice"], "adaptive": False,
                      "adaptive_sensitivity": "unknown", "button": self.nc_button},
            "speak_to_chat": {"enabled": self.stc["enabled"], "sensitivity": self.stc["sensitivity"],
                              "timeout": self.stc["timeout"]},
            "equalizer": {"preset": self.eq["preset"], "available_presets": self.eq["available_presets"],
                          "preset_names": self.eq["preset_names"], "clear_bass": self.eq["clear_bass"],
                          "bands": self.eq["bands"], "dsee_enabled": self.dsee["enabled"], "dsee_type": self.dsee["type"]},
            "playback": {"status": self.playback["status"],
                         "volume": round(self.playback["volume"] * 100 / vmax),
                         "title": self.playback["title"], "artist": self.playback["artist"],
                         "album": self.playback["album"]},
            "connection": {"priority": self.priority},
            "power": {"auto_power_off": self.auto_off["current"], "auto_power_off_options": self.auto_off["options"]},
            "behaviour": {"pause_when_removed": self.pause_when_removed,
                          "touch_sensor": self.gs[touch]["value"] if touch is not None else None,
                          "voice_guidance": self.voice_guidance["enabled"],
                          "voice_guidance_volume": self.voice_guidance["volume"]},
            "multipoint": {"enabled": self.gs[mp]["value"] if mp is not None else None,
                           "pairing": self.multipoint["pairing"], "devices": self.multipoint["devices"]},
            "general_settings": {f"{k:02x}": v for k, v in self.gs.items()},
            "voice_assistant": dict(self.voice_assistant),
        }

    # ---- commands ---------------------------------------------------------
    def apply(self, verb, args):
        def need(n):
            if len(args) != n:
                raise CommandError(f"{verb} takes {n} argument(s)")

        def cap(c, table=1):
            if c not in (self.caps if table == 1 else self.caps2):
                raise CommandError(f"{verb} is not supported by this device")

        if verb in ("noise", "ambient-level", "focus-on-voice"):
            need(1)
            cap(0x6B)
            n = dict(self.noise)
            if verb == "noise":
                if args[0] not in ("off", "anc", "ambient"):
                    raise CommandError("noise must be off, anc, or ambient")
                n["mode"] = args[0]
            elif verb == "ambient-level":
                lvl = _int(args[0], 0, 20)
                n["ambient_level"] = lvl
                if n["mode"] != "ambient":
                    n["mode"] = "ambient"
            else:
                n["focus_on_voice"] = parse_bool(args[0])
            effect = 0x00 if n["mode"] == "off" else 0x01
            mode = 0x01 if n["mode"] == "ambient" else 0x00
            self.set(bytes([0x68, 0x17, 0x01, effect, mode, 0x01 if n["focus_on_voice"] else 0x00,
                            max(1, n["ambient_level"]) if n["mode"] == "ambient" else n["ambient_level"]]))
            self.noise = n
        elif verb == "nc-button":
            need(1)
            cap(0x69)
            if args[0] not in NC_BUTTON_IDS:
                raise CommandError("nc-button must be one of " + ", ".join(NC_BUTTON_IDS))
            self.set(bytes([0x68, 0x30, NC_BUTTON_IDS[args[0]]]))
            self.nc_button = args[0]
        elif verb == "speak-to-chat":
            need(1)
            cap(0xFC)
            v = parse_bool(args[0])
            self.set(bytes([0xF8, 0x0C, onoff_byte(v), 0x01]))
            self.stc["enabled"] = v
        elif verb in ("speak-to-chat-sensitivity", "speak-to-chat-timeout"):
            need(1)
            cap(0xFC)
            sens = {v: k for k, v in STC_SENS.items()}
            tim = {v: k for k, v in STC_TIME.items()}
            s = self.stc["sensitivity"]
            t = self.stc["timeout"]
            if verb.endswith("sensitivity"):
                if args[0] not in sens:
                    raise CommandError("sensitivity must be auto, high, or low")
                s = args[0]
            else:
                if args[0] not in tim:
                    raise CommandError("timeout must be short, medium, long, or manual")
                t = args[0]
            self.set(bytes([0xFC, 0x0C, sens.get(s, 0), tim.get(t, 1)]))
            self.stc.update({"sensitivity": s, "timeout": t})
        elif verb == "eq-preset":
            need(1)
            cap(0x50)
            if args[0] not in EQ_PRESET_IDS:
                raise CommandError("unknown equalizer preset")
            if self.eq["available_presets"] and args[0] not in self.eq["available_presets"]:
                raise CommandError("preset not offered by this device")
            self.set(bytes([0x58, 0x00, EQ_PRESET_IDS[args[0]], 0x00]))
            self.eq["preset"] = args[0]
            GLib.timeout_add(300, lambda: (self.get(b"\x56\x00", track=False), False)[1])
        elif verb == "eq-bands":
            need(6)
            cap(0x50)
            vals = [_int(a, -10, 10) for a in args]
            pid = self.eq["preset_id"] if self.eq["preset_id"] in (0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5) else 0xA1
            self.set(bytes([0x58, 0x00, pid, 0x06] + [v + 10 for v in vals]))
            self.eq["clear_bass"], self.eq["bands"] = vals[0], vals[1:]
            GLib.timeout_add(300, lambda: (self.get(b"\x56\x00", track=False), False)[1])
        elif verb == "dsee":
            need(1)
            cap(0xE2)
            v = parse_bool(args[0])
            self.set(bytes([0xE8, 0x01, 0x01 if v else 0x00]))
            self.dsee["enabled"] = v
        elif verb == "connection":
            need(1)
            cap(0xE1)
            if args[0] not in ("quality", "stable"):
                raise CommandError("connection must be quality or stable")
            self.set(bytes([0xE8, 0x00, PRIORITY_IDS[args[0]]]))
            self.priority = args[0]
        elif verb == "auto-power-off":
            need(1)
            cap(0x25)
            opts = self.auto_off["options"] or list(AUTO_OFF_IDS)
            if args[0] not in opts:
                raise CommandError("auto-power-off must be one of " + ", ".join(opts))
            last = self.auto_off["last"]
            self.set(bytes([0x28, 0x05, AUTO_OFF_IDS[args[0]], last]))
            self.auto_off["current"] = args[0]
        elif verb == "pause-when-removed":
            need(1)
            cap(0xF1)
            v = parse_bool(args[0])
            self.set(bytes([0xF8, 0x01, onoff_byte(v)]))
            self.pause_when_removed = v
        elif verb in ("multipoint", "touch-sensor"):
            need(1)
            n = self._gs_slot("MULTIPOINT" if verb == "multipoint" else "TOUCH")
            if n is None:
                raise CommandError(f"{verb} is not supported by this device")
            v = parse_bool(args[0])
            self.set(bytes([0xD8, n, 0x00, onoff_byte(v)]))
            self.gs[n]["value"] = v
        elif verb == "voice-guidance":
            need(1)
            if not self.caps2 & {0x40, 0x41, 0x42, 0x43}:
                raise CommandError("voice guidance is not supported by this device")
            v = parse_bool(args[0])
            self.set(bytes([0x48, 0x01, onoff_byte(v)]), T_CMD2)
            self.voice_guidance["enabled"] = v
        elif verb == "voice-guidance-volume":
            need(1)
            if not self.caps2 & {0x42, 0x43}:
                raise CommandError("voice guidance volume is not supported by this device")
            v = _int(args[0], -2, 2)
            self.set(bytes([0x48, 0x20, v & 0xFF, 0x00]), T_CMD2)
            self.voice_guidance["volume"] = v
        elif verb == "voice-assistant":
            need(1)
            cap(0xF4)
            if args[0] not in VOICE_ASSISTANT_IDS:
                raise CommandError("voice-assistant must be one of " + ", ".join(VOICE_ASSISTANT_IDS))
            if self.voice_assistant["options"] and args[0] not in self.voice_assistant["options"]:
                raise CommandError("assistant not offered by this device")
            self.set(bytes([0xF8, 0x04, VOICE_ASSISTANT_IDS[args[0]]]))
            self.voice_assistant["current"] = args[0]
        elif verb == "device":
            need(2)
            if not self.caps2 & {0x30, 0x32}:
                raise CommandError("device management is not supported by this device")
            action = {"disconnect": 0x00, "connect": 0x01, "unpair": 0x02}.get(args[0])
            if action is None:
                raise CommandError("device action must be connect, disconnect, or unpair")
            mac = args[1].upper()
            if len(mac) != 17:
                raise CommandError("device address must look like AA:BB:CC:DD:EE:FF")
            self.set(bytes([0x3C, self.peri_type, action]) + mac.encode("ascii"), T_CMD2)
        elif verb == "pairing":
            need(1)
            if not self.caps2 & {0x30, 0x32}:
                raise CommandError("pairing mode is not supported by this device")
            v = parse_bool(args[0])
            self.set(bytes([0x34, self.peri_type, 0x01 if v else 0x00, 0x00]), T_CMD2)
            self.multipoint["pairing"] = v
        elif verb == "volume":
            need(1)
            cap(0xA1)
            pct = _int(args[0], 0, 100)
            vmax = self.playback["volume_max"] or 30
            raw = round(pct * vmax / 100)
            self.set(bytes([0xA8, 0x20, raw]))
            self.playback["volume"] = raw
        elif verb == "playback":
            need(1)
            cap(0xA1)
            if args[0] not in PLAY_CTRL:
                raise CommandError("playback must be play, pause, next, or previous")
            self.set(bytes([0xA4, 0x01, 0x00, PLAY_CTRL[args[0]]]))
        elif verb == "power-off":
            need(0)
            cap(0x23)
            self.set(bytes([0x24, 0x03, 0x01]))
        else:
            raise CommandError("invalid command or argument count")
        self.on_change()


def _int(s, lo, hi):
    try:
        v = int(s)
    except ValueError:
        raise CommandError(f"expected an integer from {lo} to {hi}")
    if v < lo or v > hi:
        raise CommandError(f"value must be from {lo} to {hi}")
    return v
