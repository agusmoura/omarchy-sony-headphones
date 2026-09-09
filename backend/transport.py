"""Sony MDR transport: BlueZ Profile1 RFCOMM + framing + ACK/seq discipline.

Pure stdlib + python-dbus + GLib (all shipped with Omarchy).
"""
import os, socket, time, logging, collections
import dbus, dbus.service, dbus.mainloop.glib
from gi.repository import GLib

log = logging.getLogger("sony.transport")

UUID_V2 = "956c7b26-d49a-4ba8-b03f-b17d393cb6e2"
UUID_V1 = "96cc203e-5068-46ad-b32d-e316f5e069ba"

HEADER, TRAILER, ESCAPE, ESC_MASK = 0x3E, 0x3C, 0x3D, 0xEF
T_ACK, T_CMD1, T_CMD2 = 0x01, 0x0C, 0x0E


def encode(dtype, seq, payload):
    body = bytes([dtype, seq & 1]) + len(payload).to_bytes(4, "big") + payload
    raw = body + bytes([sum(body) & 0xFF])
    out = bytearray([HEADER])
    for b in raw:
        if b in (HEADER, TRAILER, ESCAPE):
            out += bytes([ESCAPE, b & ESC_MASK])
        else:
            out.append(b)
    out.append(TRAILER)
    return bytes(out)


class Parser:
    """Incremental frame parser. feed() returns list of (type, seq, payload)."""

    def __init__(self):
        self.buf = bytearray()

    def feed(self, data):
        self.buf += data
        frames = []
        while True:
            start = self.buf.find(HEADER)
            if start < 0:
                self.buf.clear()
                break
            end = self.buf.find(TRAILER, start + 1)
            if end < 0:
                del self.buf[:start]
                break
            chunk = self.buf[start + 1:end]
            del self.buf[:end + 1]
            raw = bytearray()
            i = 0
            bad = False
            while i < len(chunk):
                b = chunk[i]
                if b == ESCAPE:
                    if i + 1 >= len(chunk):
                        bad = True
                        break
                    raw.append(chunk[i + 1] | ~ESC_MASK & 0xFF)
                    i += 2
                else:
                    raw.append(b)
                    i += 1
            if bad or len(raw) < 7:
                log.warning("dropped malformed frame %s", chunk.hex())
                continue
            if (sum(raw[:-1]) & 0xFF) != raw[-1]:
                log.warning("bad checksum %s", raw.hex())
                continue
            length = int.from_bytes(raw[2:6], "big")
            payload = bytes(raw[6:6 + length])
            if len(payload) != length:
                log.warning("bad length %s", raw.hex())
                continue
            frames.append((raw[0], raw[1], payload))
        return frames


class Session:
    """One RFCOMM control session. on_message(dtype, payload) receives every
    non-ACK frame (after it has been ACKed). send() queues a request; the next
    one goes out only after the device ACKs the previous (device retransmits
    otherwise)."""

    ACK_TIMEOUT = 1.0
    MAX_RETRIES = 3

    def __init__(self, fd, on_message, on_close):
        self.sock = socket.socket(fileno=fd)
        self.sock.setblocking(False)
        self.parser = Parser()
        self.on_message = on_message
        self.on_close = on_close
        self.seq = 0
        self.queue = collections.deque()
        self.inflight = None  # (dtype, payload, retries, sent_at)
        self.ack_timer = None
        self.watch = GLib.io_add_watch(self.sock.fileno(), GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, self._readable)
        self.closed = False

    # ---- public -------------------------------------------------------
    def send(self, dtype, payload):
        self.queue.append((dtype, bytes(payload)))
        self._pump()

    def close(self):
        if self.closed:
            return
        self.closed = True
        if self.watch:
            GLib.source_remove(self.watch)
            self.watch = None
        if self.ack_timer:
            GLib.source_remove(self.ack_timer)
            self.ack_timer = None
        try:
            self.sock.close()
        except OSError:
            pass
        self.on_close()

    # ---- internals ----------------------------------------------------
    def _raw_send(self, data):
        try:
            self.sock.sendall(data)
        except OSError as e:
            log.warning("send failed: %s", e)
            self.close()

    def _pump(self):
        if self.inflight or not self.queue or self.closed:
            return
        dtype, payload = self.queue.popleft()
        self.inflight = [dtype, payload, 0]
        self._transmit()

    def _transmit(self):
        dtype, payload, retries = self.inflight
        log.debug("TX type=%02x seq=%d %s", dtype, self.seq, payload.hex())
        self._raw_send(encode(dtype, self.seq, payload))
        if self.ack_timer:
            GLib.source_remove(self.ack_timer)
        self.ack_timer = GLib.timeout_add(int(self.ACK_TIMEOUT * 1000), self._ack_timeout)

    def _ack_timeout(self):
        self.ack_timer = None
        if not self.inflight:
            return False
        self.inflight[2] += 1
        if self.inflight[2] > self.MAX_RETRIES:
            log.warning("no ACK after %d retries for %s", self.MAX_RETRIES, self.inflight[1].hex())
            self.inflight = None
            self._pump()
            return False
        self._transmit()
        return False

    def _readable(self, fd, cond):
        if cond & (GLib.IO_HUP | GLib.IO_ERR):
            log.info("control channel closed (hup)")
            self.close()
            return False
        try:
            data = self.sock.recv(4096)
        except BlockingIOError:
            return True
        except OSError as e:
            log.info("control channel closed: %s", e)
            self.close()
            return False
        if not data:
            self.close()
            return False
        for dtype, seq, payload in self.parser.feed(data):
            if dtype == T_ACK:
                if self.inflight:
                    if self.ack_timer:
                        GLib.source_remove(self.ack_timer)
                        self.ack_timer = None
                    self.inflight = None
                    self.seq ^= 1
                    self._pump()
                continue
            # ACK every data frame immediately with seq = 1 - received seq
            self._raw_send(encode(T_ACK, 1 - (seq & 1), b""))
            log.debug("RX type=%02x seq=%d %s", dtype, seq, payload.hex())
            try:
                self.on_message(dtype, payload)
            except Exception:
                log.exception("on_message failed")
        return True


class BluezProfile(dbus.service.Object):
    """Registers as Profile1 client for the Sony UUID; hands new fds to a callback."""

    def __init__(self, bus, path, uuid, on_fd):
        super().__init__(bus, path)
        self.on_fd = on_fd
        self.uuid = uuid
        pm = dbus.Interface(bus.get_object("org.bluez", "/org/bluez"), "org.bluez.ProfileManager1")
        pm.RegisterProfile(path, uuid, {"Name": "Sony Headphones Control", "Role": "client", "AutoConnect": False})

    @dbus.service.method("org.bluez.Profile1", in_signature="oha{sv}")
    def NewConnection(self, device, fd, props):
        self.on_fd(str(device), os.dup(fd.take()))

    @dbus.service.method("org.bluez.Profile1", in_signature="o")
    def RequestDisconnection(self, device):
        log.info("bluez requested disconnection for %s", device)

    @dbus.service.method("org.bluez.Profile1")
    def Release(self):
        log.info("profile released")
