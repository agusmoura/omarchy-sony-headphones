import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

// Owns the Python control daemon and the watched status file. One Service per
// bar widget; the daemon refuses to start twice, so a second instance simply
// exits and the restart timer backs off.
Item {
  id: root

  property var settings: ({})
  property var status: Model.defaultStatus()
  property bool daemonReachable: false
  property string actionError: ""

  property string _pendingField: ""
  property var _pendingValue: null
  property var _queued: null

  readonly property string pluginDir: Qt.resolvedUrl(".").toString().replace(/^file:\/\//, "").replace(/\/$/, "")
  readonly property string ctlPath: pluginDir + "/sony-headphonesctl"
  readonly property bool manageDaemon: setting("manageDaemon", true) !== false
  readonly property string deviceAddress: String(setting("deviceAddress", "") || "")
  readonly property string statePath: (Quickshell.env("XDG_STATE_HOME")
    || Quickshell.env("HOME") + "/.local/state") + "/sony-headphones/status.json"
  readonly property bool busy: commandProcess.running
  // A status file can outlive a crashed daemon; never trust it while the
  // daemon we manage is not running.
  readonly property bool daemonAlive: !manageDaemon || daemonProcess.running || _peerDaemon
  readonly property bool connected: status.connected && daemonAlive
  readonly property string noiseMode: _pendingField === "noiseMode" ? _pendingValue : status.noise.mode
  readonly property int ambientLevel: _pendingField === "ambientLevel" ? _pendingValue : status.noise.ambientLevel
  readonly property bool focusOnVoice: _pendingField === "focusOnVoice" ? _pendingValue : status.noise.focusOnVoice
  readonly property bool speakToChat: _pendingField === "speakToChat" ? _pendingValue : status.speakToChat.enabled
  readonly property string speakToChatSensitivity: _pendingField === "stcSensitivity" ? _pendingValue : status.speakToChat.sensitivity
  readonly property string speakToChatTimeout: _pendingField === "stcTimeout" ? _pendingValue : status.speakToChat.timeout
  readonly property bool dseeEnabled: _pendingField === "dseeEnabled" ? _pendingValue : status.equalizer.dseeEnabled
  readonly property string equalizerPreset: _pendingField === "equalizerPreset" ? _pendingValue : status.equalizer.preset
  readonly property var equalizerBands: _pendingField === "equalizerBands" ? _pendingValue : Model.bandValues(status)
  readonly property string connectionPriority: _pendingField === "connectionPriority" ? _pendingValue : status.connection.priority
  readonly property int volume: _pendingField === "volume" ? _pendingValue : status.playback.volume
  readonly property string autoPowerOff: _pendingField === "autoPowerOff" ? _pendingValue : status.power.autoPowerOff
  readonly property bool pauseWhenRemoved: _pendingField === "pauseWhenRemoved" ? _pendingValue : status.behaviour.pauseWhenRemoved === true
  readonly property bool touchSensor: _pendingField === "touchSensor" ? _pendingValue : status.behaviour.touchSensor === true
  readonly property bool voiceGuidance: _pendingField === "voiceGuidance" ? _pendingValue : status.behaviour.voiceGuidance === true
  readonly property bool multipoint: _pendingField === "multipoint" ? _pendingValue : status.multipoint.enabled === true
  readonly property string ncButton: _pendingField === "ncButton" ? _pendingValue : status.noise.button
  readonly property string voiceAssistant: _pendingField === "voiceAssistant" ? _pendingValue : status.voiceAssistant.current
  readonly property bool pairing: _pendingField === "pairing" ? _pendingValue : status.multipoint.pairing

  readonly property int settleHoldMs: 4000
  readonly property int actionErrorMs: 3500

  function setting(name, fallback) {
    var value = settings ? settings[name] : undefined
    return value === undefined || value === null ? fallback : value
  }

  function refresh() { stateFile.reload() }

  function _reported(field) {
    if (field === "noiseMode") return status.noise.mode
    if (field === "ambientLevel") return status.noise.ambientLevel
    if (field === "focusOnVoice") return status.noise.focusOnVoice
    if (field === "speakToChat") return status.speakToChat.enabled
    if (field === "stcSensitivity") return status.speakToChat.sensitivity
    if (field === "stcTimeout") return status.speakToChat.timeout
    if (field === "dseeEnabled") return status.equalizer.dseeEnabled
    if (field === "equalizerPreset") return status.equalizer.preset
    if (field === "equalizerBands") return Model.bandValues(status).join(",")
    if (field === "connectionPriority") return status.connection.priority
    if (field === "volume") return status.playback.volume
    if (field === "autoPowerOff") return status.power.autoPowerOff
    if (field === "pauseWhenRemoved") return status.behaviour.pauseWhenRemoved
    if (field === "touchSensor") return status.behaviour.touchSensor
    if (field === "voiceGuidance") return status.behaviour.voiceGuidance
    if (field === "multipoint") return status.multipoint.enabled
    if (field === "ncButton") return status.noise.button
    if (field === "voiceAssistant") return status.voiceAssistant.current
    if (field === "pairing") return status.multipoint.pairing
    return undefined
  }

  function _pendingMatches() {
    if (_pendingField === "") return false
    var reported = _reported(_pendingField)
    if (_pendingField === "equalizerBands") return reported === _pendingValue.join(",")
    return reported === _pendingValue
  }

  function applyLine(raw) {
    var parsed = Model.parseStatus(raw)
    daemonReachable = true
    status = parsed
    if (parsed.ok && _pendingMatches()) clearPending()
  }

  function stateGone() {
    daemonReachable = false
    status = Model.defaultStatus()
  }

  function clearPending() {
    _pendingField = ""
    _pendingValue = null
    settleTimer.stop()
  }

  function _send(args, field, optimistic) {
    if (!args || args.length === 0) return
    var request = { args: args, field: field || "", optimistic: optimistic }
    if (request.field !== "") {
      _pendingValue = request.optimistic
      _pendingField = request.field
      settleTimer.restart()
    }
    if (commandProcess.running) {
      _queued = request
      return
    }
    actionError = ""
    commandProcess.command = [ctlPath].concat(request.args)
    commandProcess.running = true
  }

  function setPanelOpen(opened) { if (opened) requestRefresh() }
  function requestRefresh() { if (connected) _send(["refresh"], "", null) }
  function setNoiseMode(mode) { _send(Model.noiseArgs(mode), "noiseMode", mode) }
  function setAmbientLevel(level) {
    var value = Model.clamp(Math.round(level), 0, 20)
    _send(Model.ambientArgs(value), "ambientLevel", value)
  }
  function setFocusOnVoice(enabled) { _send(Model.toggleArgs("focus-on-voice", enabled), "focusOnVoice", enabled) }
  function setSpeakToChat(enabled) { _send(Model.toggleArgs("speak-to-chat", enabled), "speakToChat", enabled) }
  function setSpeakToChatSensitivity(value) { _send(["speak-to-chat-sensitivity", value], "stcSensitivity", value) }
  function setSpeakToChatTimeout(value) { _send(["speak-to-chat-timeout", value], "stcTimeout", value) }
  function setDsee(enabled) { _send(Model.toggleArgs("dsee", enabled), "dseeEnabled", enabled) }
  function setEqualizerPreset(preset) { _send(["eq-preset", preset], "equalizerPreset", preset) }
  function setEqualizerBands(values) { _send(Model.eqBandsArgs(values), "equalizerBands", values.slice()) }
  function setConnectionPriority(priority) { _send(["connection", priority], "connectionPriority", priority) }
  function setVolume(value) {
    var canonical = Model.clamp(Math.round(value), 0, 100)
    _send(Model.volumeArgs(canonical), "volume", canonical)
  }
  function setAutoPowerOff(value) { _send(["auto-power-off", value], "autoPowerOff", value) }
  function setPauseWhenRemoved(enabled) { _send(Model.toggleArgs("pause-when-removed", enabled), "pauseWhenRemoved", enabled) }
  function setTouchSensor(enabled) { _send(Model.toggleArgs("touch-sensor", enabled), "touchSensor", enabled) }
  function setVoiceGuidance(enabled) { _send(Model.toggleArgs("voice-guidance", enabled), "voiceGuidance", enabled) }
  function setMultipoint(enabled) { _send(Model.toggleArgs("multipoint", enabled), "multipoint", enabled) }
  function setNcButton(value) { _send(["nc-button", value], "ncButton", value) }
  function setVoiceAssistant(value) { _send(["voice-assistant", value], "voiceAssistant", value) }
  function setPairing(enabled) { _send(Model.toggleArgs("pairing", enabled), "pairing", enabled) }
  function forgetDevice(address) { _send(["device", "unpair", address], "", null) }
  function connectDevice(address) { _send(["device", "connect", address], "", null) }
  function disconnectDevice(address) { _send(["device", "disconnect", address], "", null) }
  function playback(action) { _send(["playback", action], "", null) }
  function powerOff() { _send(["power-off"], "", null) }

  Timer {
    id: settleTimer
    interval: root.settleHoldMs
    repeat: false
    onTriggered: { root.clearPending(); root.refresh() }
  }

  Timer {
    id: errorTimer
    interval: root.actionErrorMs
    repeat: false
    onTriggered: root.actionError = ""
  }

  FileView {
    id: stateFile
    path: root.statePath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.applyLine(text())
    onLoadFailed: root.stateGone()
  }

  Process {
    id: commandProcess
    running: false
    command: []
    stderr: StdioCollector { id: commandError; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root.clearPending()
        root.actionError = Model.elideError(commandError.text || "The headphones rejected the command")
        errorTimer.restart()
      }
      root.refresh()
      if (root._queued) {
        var next = root._queued
        root._queued = null
        root._send(next.args, next.field, next.optimistic)
      }
    }
  }

  // The control daemon. Started with the widget, stopped when the widget
  // unloads. If it exits (crash, or another instance already owns the
  // socket) we retry with a growing delay instead of spinning.
  property int _daemonRestarts: 0
  // Another bar (one per monitor) already runs the daemon; ours exited with
  // EXIT_PEER (3) and we read the shared status file instead.
  property bool _peerDaemon: false

  Process {
    id: daemonProcess
    running: root.manageDaemon
    command: {
      var cmd = [root.ctlPath, "daemon"]
      return cmd
    }
    environment: root.deviceAddress !== "" ? ({ SONY_HEADPHONES_DEVICE: root.deviceAddress }) : ({})
    stderr: StdioCollector { id: daemonLog; waitForEnd: false }
    onExited: function(exitCode) {
      if (!root.manageDaemon) return
      var peer = exitCode === 3
      if (peer && !root._peerDaemon) console.info("sony-headphones: using the control service another bar started")
      root._peerDaemon = peer
      if (!peer) root._daemonRestarts += 1
      // While a peer runs, retry often so this bar takes over soon if that bar goes away.
      daemonRestart.interval = peer ? 10000 : Math.min(60000, 2000 * Math.pow(2, Math.min(root._daemonRestarts, 5)))
      daemonRestart.restart()
    }
  }

  Timer {
    id: daemonRestart
    repeat: false
    onTriggered: if (root.manageDaemon && !daemonProcess.running) daemonProcess.running = true
  }
}
