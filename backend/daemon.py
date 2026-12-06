"""sony-headphonesd (Python): persistent MDR v2 control daemon.

- Discovers connected BlueZ devices advertising the Sony MDR v2 UUID
- Keeps the RFCOMM control channel open while the device is connected
- Publishes ${XDG_STATE_HOME}/sony-headphones/status.json atomically
- Accepts newline commands on ${XDG_RUNTIME_DIR}/sony-headphones/daemon.sock
"""
import os, sys, json, socket, stat, logging, logging.handlers, time, tempfile
import dbus, dbus.mainloop.glib
from gi.repository import GLib

import transport as T
import features as F

log = logging.getLogger("sony.daemon")

VERSION = "0.3.0"
# Exit code when another daemon already holds the headphones. The plugin runs
# one daemon per bar (one bar per monitor); the losers treat this as alive.
EXIT_PEER = 3


def state_dir():
    return os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "sony-headphones")


def runtime_dir():
    base = os.environ.get("XDG_RUNTIME_DIR") or f"/tmp/sony-headphones-{os.getuid()}"
    return os.path.join(base, "sony-headphones")


def private_dir(path):
    os.makedirs(path, exist_ok=True)
    os.chmod(path, 0o700)
    return path


def atomic_write(path, text):
    private_dir(os.path.dirname(path))
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".status.")
    try:
        with os.fdopen(fd, "w") as f:
            f.write(text)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp, 0o600)
        os.replace(tmp, path)
    except Exception:
        os.unlink(tmp)
        raise


class Daemon:
    RECONNECT_DELAY = 3          # first retry; doubles up to RECONNECT_MAX
    RECONNECT_MAX = 30

    def __init__(self, bus, loop, device_filter=None):
        self.bus = bus
        self.loop = loop
        self.device_filter = device_filter
        self.session = None
        self.device_path = None
        self.device_name = ""
        self.hp = F.Headphones(self._send)   # protocol state machine
        self.hp.on_change = self.publish
        self.state_path = os.path.join(state_dir(), "status.json")
        self.phase = "idle"
        self.last_error = ""
        self.connecting = False
        self.retry_timer = None
        self.retry_delay = self.RECONNECT_DELAY
        self.profile = T.BluezProfile(bus, "/io/github/sony_headphones/profile", T.UUID_V2, self._on_fd)
        bus.add_signal_receiver(self._props_changed, "PropertiesChanged", "org.freedesktop.DBus.Properties",
                                path_keyword="path", arg0="org.bluez.Device1")
        bus.add_signal_receiver(self._iface_added, "InterfacesAdded", "org.freedesktop.DBus.ObjectManager")
        self.publish()
        GLib.idle_add(self.scan)

    # ---- discovery ----------------------------------------------------
    def scan(self):
        if self.session or self.connecting:
            return False
        om = dbus.Interface(self.bus.get_object("org.bluez", "/"), "org.freedesktop.DBus.ObjectManager")
        for path, ifaces in om.GetManagedObjects().items():
            dev = ifaces.get("org.bluez.Device1")
            if not dev or not dev.get("Connected"):
                continue
            uuids = [str(u).lower() for u in dev.get("UUIDs", [])]
            addr = str(dev.get("Address", ""))
            if T.UUID_V2 not in uuids:
                continue
            if self.device_filter and addr.upper() != self.device_filter.upper():
                continue
            self.device_name = str(dev.get("Alias") or dev.get("Name") or "Sony headphones")
            self._connect(str(path))
            return False
        self._set_phase("idle", "No connected Sony headphones found")
        return False

    def _props_changed(self, iface, changed, invalidated, path=None):
        if "Connected" in changed:
            if changed["Connected"]:
                log.info("%s connected, scanning", path)
                self.retry_delay = self.RECONNECT_DELAY
                GLib.timeout_add(1500, self.scan)
            elif path == self.device_path and self.session:
                log.info("%s disconnected", path)
                self.session.close()

    def _iface_added(self, path, ifaces):
        if "org.bluez.Device1" in ifaces:
            GLib.timeout_add(1500, self.scan)

    # ---- connection ---------------------------------------------------
    def _connect(self, path):
        self.connecting = True
        self.device_path = path
        self._set_phase("connecting", "")
        dev = dbus.Interface(self.bus.get_object("org.bluez", path), "org.bluez.Device1")
        dev.ConnectProfile(T.UUID_V2, reply_handler=self._connect_ok, error_handler=self._connect_err, timeout=30)

    def _connect_ok(self):
        pass  # NewConnection arrives via the profile

    def _connect_err(self, err):
        self.connecting = False
        raw = str(err)
        log.warning("ConnectProfile failed: %s", raw)
        if "refused" in raw.lower():
            msg = ("The headphones refused the control channel. Close the Sony Sound Connect app "
                   "on your phone (or disconnect it); retrying in the background.")
        elif "ProfileUnavailable" in raw or "No more profiles" in raw:
            msg = "BlueZ has not discovered the Sony control service yet; retrying."
        else:
            msg = "Could not open the control channel: " + raw.split(":")[-1].strip()
        self._set_phase("error", msg)
        self._schedule_retry()

    def _schedule_retry(self):
        if self.retry_timer:
            return
        delay = self.retry_delay
        self.retry_delay = min(self.RECONNECT_MAX, self.retry_delay * 2)

        def fire():
            self.retry_timer = None
            self.scan()
            return False
        self.retry_timer = GLib.timeout_add(delay * 1000, fire)

    def _on_fd(self, device, fd):
        self.connecting = False
        self.retry_delay = self.RECONNECT_DELAY
        log.info("control channel open for %s", device)
        self.session = T.Session(fd, self.hp.handle, self._on_close)
        self._set_phase("syncing", "")
        self.hp.start(self.device_name)

    def _on_close(self):
        was_ready = self.hp.ready
        self.session = None
        self.hp.reset()
        self._set_phase("idle", "" if was_ready else "The headphones closed the control channel before finishing setup; retrying.")
        self._schedule_retry()

    def _send(self, dtype, payload):
        if self.session:
            self.session.send(dtype, payload)

    # ---- state --------------------------------------------------------
    def _set_phase(self, phase, error):
        self.phase, self.last_error = phase, error
        self.publish()

    def snapshot(self):
        s = self.hp.snapshot()
        s.update({
            "schema_version": 1,
            "daemon_version": VERSION,
            "phase": "ready" if (self.session and self.hp.ready) else self.phase,
            "connected": bool(self.session and self.hp.ready),
            "last_error": self.last_error if not (self.session and self.hp.ready) else "",
        })
        return s

    def publish(self):
        snap = self.snapshot()
        snap["revision"] = getattr(self, "_rev", 0) + 1
        self._rev = snap["revision"]
        try:
            atomic_write(self.state_path, json.dumps(snap) + "\n")
        except OSError as e:
            log.error("could not write state: %s", e)

    # ---- command socket -----------------------------------------------
    def serve(self):
        path = os.path.join(private_dir(runtime_dir()), "daemon.sock")
        if os.path.exists(path):
            probe = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                probe.connect(path)
                probe.close()
                print("another sony-headphonesd is already running", file=sys.stderr)
                sys.exit(EXIT_PEER)
            except OSError:
                os.unlink(path)
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(path)
        os.chmod(path, 0o600)
        srv.listen(8)
        srv.setblocking(False)
        self.sock_path = path
        GLib.io_add_watch(srv.fileno(), GLib.IO_IN, lambda *_: self._accept(srv))

    def _accept(self, srv):
        try:
            client, _ = srv.accept()
        except OSError:
            return True
        client.settimeout(1)
        try:
            data = client.recv(4096)
            line = data.decode("utf-8", "replace").strip()
            reply = self.command(line)
            client.sendall((reply + "\n").encode())
        except OSError:
            pass
        finally:
            client.close()
        return True

    def command(self, line):
        words = line.split()
        if not words:
            return "error empty request"
        verb = words[0]
        if verb == "status":
            return "ok " + json.dumps(self.snapshot())
        if verb in ("panel-open", "panel-close"):
            return "ok"
        if verb == "refresh":
            if not (self.session and self.hp.ready):
                return "error Headphones are not synchronized yet"
            self.hp.refresh()
            return "ok"
        if not (self.session and self.hp.ready):
            return "error Headphones are not synchronized yet"
        try:
            self.hp.apply(verb, words[1:])
        except F.CommandError as e:
            return f"error {e}"
        return "ok"

    def shutdown(self):
        if self.session:
            self.session.close()
        for p in (getattr(self, "sock_path", None), self.state_path):
            try:
                if p:
                    os.unlink(p)
            except OSError:
                pass


def ctl(words):
    """CLI mode: forward one command to the running daemon."""
    if not words or words[0] in ("-h", "--help"):
        print("usage: sony-headphones <command> [args]\n" + F.USAGE)
        return 0 if words else 2
    if words[0] == "status":
        try:
            with open(os.path.join(state_dir(), "status.json")) as f:
                sys.stdout.write(f.read())
            return 0
        except OSError:
            print("status file not found; is the daemon running?", file=sys.stderr)
            return 1
    path = os.path.join(runtime_dir(), "daemon.sock")
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(5)
    try:
        s.connect(path)
        s.sendall((" ".join(words) + "\n").encode())
        s.shutdown(socket.SHUT_WR)
        reply = s.recv(65536).decode().rstrip("\n")
    except OSError as e:
        print(f"could not contact the daemon: {e}", file=sys.stderr)
        return 1
    if reply == "ok":
        return 0
    if reply.startswith("ok "):
        print(reply[3:])
        return 0
    print(reply[6:] if reply.startswith("error ") else reply, file=sys.stderr)
    return 1


def main(argv):
    if not argv or argv[0] != "daemon":
        sys.exit(ctl(argv))
    debug = "--debug" in argv or os.environ.get("SONY_HEADPHONES_DEBUG") == "1"
    logging.basicConfig(level=logging.DEBUG if debug else logging.INFO,
                        format="%(asctime)s %(name)s %(levelname)s %(message)s")
    # Keep a small rotating log next to the state file so users can attach it
    # to bug reports without re-running anything.
    try:
        handler = logging.handlers.RotatingFileHandler(
            os.path.join(private_dir(state_dir()), "daemon.log"), maxBytes=256 * 1024, backupCount=1)
        handler.setFormatter(logging.Formatter("%(asctime)s %(name)s %(levelname)s %(message)s"))
        handler.setLevel(logging.DEBUG if debug else logging.INFO)
        logging.getLogger().addHandler(handler)
    except OSError as e:
        log.warning("could not open daemon.log: %s", e)
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    loop = GLib.MainLoop()
    try:
        d = Daemon(bus, loop, os.environ.get("SONY_HEADPHONES_DEVICE"))
    except dbus.exceptions.DBusException as e:
        # BlueZ allows one Profile1 per UUID: a running daemon already owns it.
        if e.get_dbus_name() not in ("org.bluez.Error.NotPermitted", "org.bluez.Error.AlreadyExists"):
            raise
        print("another sony-headphonesd is already running", file=sys.stderr)
        sys.exit(EXIT_PEER)
    d.serve()
    for sig in (2, 15):
        GLib.unix_signal_add(GLib.PRIORITY_HIGH, sig, lambda *_: (loop.quit(), False)[1])
    try:
        loop.run()
    finally:
        d.shutdown()


if __name__ == "__main__":
    main(sys.argv[1:])
