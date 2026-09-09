// No QML imports: this file is intentionally executable in the Node test harness.

var SUPPORTED_SCHEMA = 1
var UNKNOWN_LEVEL = -1

var PHASE_IDLE = "idle"
var PHASE_DISCOVERING = "discovering"
var PHASE_CONNECTING = "connecting"
var PHASE_SYNCING = "syncing"
var PHASE_READY = "ready"
var PHASE_ERROR = "error"

var NOISE_UNKNOWN = "unknown"
var NOISE_OFF = "off"
var NOISE_ANC = "anc"
var NOISE_AMBIENT = "ambient"

var MAX_ERROR_CHARS = 160
var HEADPHONES_ICON = "󰋋"
var MDR_VOLUME_MAXIMUM = 30
var VOLUME_PERCENT_MAXIMUM = 100

function defaultBattery() {
  return { present: false, level: UNKNOWN_LEVEL, charging: "unknown" }
}

function defaultCapabilities() {
  return {
    batterySingle: false,
    batteryLeftRight: false,
    batteryCase: false,
    playbackMetadata: false,
    playbackControl: false,
    playbackVolume: false,
    noiseCancelling: false,
    ambientSound: false,
    adaptiveAmbientSound: false,
    speakToChat: false,
    listeningMode: false,
    equalizer: false,
    dsee: false,
    pairedDeviceManagement: false,
    pairingMode: false,
    generalSettings: false,
    assignableControls: false,
    noiseControlButton: false,
    autoPowerOff: false,
    wearingDetection: false,
    autoPause: false,
    headGesture: false,
    voiceGuidance: false,
    voiceGuidanceVolume: false,
    shutdown: false,
    connectionMode: false,
    safeListening: false,
    multipointToggle: false,
    touchSensor: false,
    autoPause: false,
    quickAccess: false,
    codec: false,
    voiceAssistant: false
  }
}

function defaultStatus() {
  return {
    ok: false,
    schemaTooNew: false,
    schemaVersion: 0,
    daemonVersion: "",
    revision: 0,
    phase: PHASE_IDLE,
    connected: false,
    device: { name: "", model: "", firmware: "", protocol: 0, codec: "unknown" },
    battery: {
      main: defaultBattery(),
      left: defaultBattery(),
      right: defaultBattery(),
      case: defaultBattery()
    },
    capabilities: defaultCapabilities(),
    noise: {
      mode: NOISE_UNKNOWN,
      ambientLevel: 1,
      focusOnVoice: false,
      adaptive: false,
      adaptiveSensitivity: "unknown",
      button: "unknown"
    },
    speakToChat: { enabled: false, sensitivity: "unknown", timeout: "unknown" },
    equalizer: {
      preset: "unknown", availablePresets: [], clearBass: 0, bands: [], dseeEnabled: false, dseeType: "unknown"
    },
    playback: { status: "unknown", volume: 0, title: "", artist: "", album: "" },
    connection: { priority: "unknown" },
    power: { autoPowerOff: "unknown", autoPowerOffOptions: [] },
    behaviour: { pauseWhenRemoved: null, touchSensor: null, voiceGuidance: null, voiceGuidanceVolume: 0 },
    multipoint: { enabled: null, pairing: false, devices: [] },
    voiceAssistant: { current: "unknown", options: [] },
    lastError: ""
  }
}

function boolOrNull(value) {
  return value === true ? true : (value === false ? false : null)
}

function intOr(value, fallback) {
  var number = Number(value)
  return isFinite(number) ? Math.round(number) : fallback
}

function bool(value) {
  return value === true
}

function stringOr(value, fallback) {
  return typeof value === "string" ? value : fallback
}

function batteryFrom(raw) {
  var result = defaultBattery()
  if (!raw || typeof raw !== "object" || raw.present !== true) return result
  result.present = true
  result.level = clamp(intOr(raw.level, UNKNOWN_LEVEL), 0, 100)
  result.charging = stringOr(raw.charging, "unknown")
  return result
}

function capabilityFrom(raw) {
  var result = defaultCapabilities()
  if (!raw || typeof raw !== "object") return result
  var map = {
    battery_single: "batterySingle",
    battery_left_right: "batteryLeftRight",
    battery_case: "batteryCase",
    playback_metadata: "playbackMetadata",
    playback_control: "playbackControl",
    playback_volume: "playbackVolume",
    noise_cancelling: "noiseCancelling",
    ambient_sound: "ambientSound",
    adaptive_ambient_sound: "adaptiveAmbientSound",
    speak_to_chat: "speakToChat",
    listening_mode: "listeningMode",
    equalizer: "equalizer",
    dsee: "dsee",
    paired_device_management: "pairedDeviceManagement",
    pairing_mode: "pairingMode",
    general_settings: "generalSettings",
    assignable_controls: "assignableControls",
    noise_control_button: "noiseControlButton",
    auto_power_off: "autoPowerOff",
    wearing_detection: "wearingDetection",
    auto_pause: "autoPause",
    head_gesture: "headGesture",
    voice_guidance: "voiceGuidance",
    voice_guidance_volume: "voiceGuidanceVolume",
    shutdown: "shutdown",
    connection_mode: "connectionMode",
    safe_listening: "safeListening",
    multipoint_toggle: "multipointToggle",
    touch_sensor: "touchSensor",
    auto_pause: "autoPause",
    quick_access: "quickAccess",
    codec: "codec",
    voice_assistant: "voiceAssistant"
  }
  for (var key in map) result[map[key]] = bool(raw[key])
  return result
}

function parseStatus(raw) {
  var result = defaultStatus()
  var text = String(raw || "").trim()
  if (text === "") {
    result.lastError = "The Sony headphones status file is empty"
    return result
  }

  var value
  try {
    value = JSON.parse(text)
  } catch (error) {
    result.lastError = "Could not parse the Sony headphones status file"
    return result
  }
  if (!value || typeof value !== "object" || value.schema_version === undefined) {
    result.lastError = "The status file has no schema_version"
    return result
  }

  result.schemaVersion = intOr(value.schema_version, 0)
  if (result.schemaVersion > SUPPORTED_SCHEMA) {
    result.schemaTooNew = true
    result.lastError = "Daemon schema " + result.schemaVersion + " is newer than panel schema " + SUPPORTED_SCHEMA
    return result
  }

  result.ok = true
  result.daemonVersion = stringOr(value.daemon_version, "")
  result.revision = intOr(value.revision, 0)
  result.phase = stringOr(value.phase, PHASE_IDLE)
  result.connected = bool(value.connected)
  result.lastError = stringOr(value.last_error, "")

  var device = value.device || {}
  result.device = {
    name: stringOr(device.name, ""),
    model: stringOr(device.model, ""),
    firmware: stringOr(device.firmware, ""),
    protocol: intOr(device.protocol, 0),
    codec: stringOr(device.codec, "unknown")
  }

  var battery = value.battery || {}
  result.battery = {
    main: batteryFrom(battery.main),
    left: batteryFrom(battery.left),
    right: batteryFrom(battery.right),
    case: batteryFrom(battery["case"])
  }
  result.capabilities = capabilityFrom(value.capabilities)

  var noise = value.noise || {}
  result.noise = {
    mode: stringOr(noise.mode, NOISE_UNKNOWN),
    ambientLevel: clamp(intOr(noise.ambient_level, 0), 0, 20),
    focusOnVoice: bool(noise.focus_on_voice),
    adaptive: bool(noise.adaptive),
    adaptiveSensitivity: stringOr(noise.adaptive_sensitivity, "unknown"),
    button: stringOr(noise.button, "unknown")
  }

  var speak = value.speak_to_chat || {}
  result.speakToChat = {
    enabled: bool(speak.enabled),
    sensitivity: stringOr(speak.sensitivity, "unknown"),
    timeout: stringOr(speak.timeout, "unknown")
  }

  var equalizer = value.equalizer || {}
  result.equalizer = {
    preset: stringOr(equalizer.preset, "unknown"),
    availablePresets: Array.isArray(equalizer.available_presets)
      ? equalizer.available_presets.filter(function (preset) { return typeof preset === "string" })
      : [],
    clearBass: clamp(intOr(equalizer.clear_bass, 0), -10, 10),
    bands: Array.isArray(equalizer.bands) ? equalizer.bands.map(function (band) {
      return clamp(intOr(band, 0), -10, 10)
    }) : [],
    dseeEnabled: bool(equalizer.dsee_enabled),
    dseeType: stringOr(equalizer.dsee_type, "unknown")
  }

  var playback = value.playback || {}
  result.playback = {
    status: stringOr(playback.status, "unknown"),
    volume: clamp(intOr(playback.volume, 0), 0, 100),
    title: stringOr(playback.title, ""),
    artist: stringOr(playback.artist, ""),
    album: stringOr(playback.album, "")
  }
  var connection = value.connection || {}
  result.connection = { priority: stringOr(connection.priority, "unknown") }

  var power = value.power || {}
  result.power = {
    autoPowerOff: stringOr(power.auto_power_off, "unknown"),
    autoPowerOffOptions: Array.isArray(power.auto_power_off_options)
      ? power.auto_power_off_options.filter(function (o) { return typeof o === "string" }) : []
  }
  var behaviour = value.behaviour || {}
  result.behaviour = {
    pauseWhenRemoved: boolOrNull(behaviour.pause_when_removed),
    touchSensor: boolOrNull(behaviour.touch_sensor),
    voiceGuidance: boolOrNull(behaviour.voice_guidance),
    voiceGuidanceVolume: clamp(intOr(behaviour.voice_guidance_volume, 0), -2, 2)
  }
  var multipoint = value.multipoint || {}
  result.multipoint = {
    enabled: boolOrNull(multipoint.enabled),
    pairing: bool(multipoint.pairing),
    devices: Array.isArray(multipoint.devices) ? multipoint.devices.filter(function (d) {
      return d && typeof d === "object" && typeof d.address === "string"
    }).map(function (d) {
      return {
        address: d.address,
        name: stringOr(d.name, "") || d.address,
        connected: bool(d.connected),
        playing: bool(d.playing)
      }
    }) : []
  }
  var assistant = value.voice_assistant || {}
  result.voiceAssistant = {
    current: stringOr(assistant.current, "unknown"),
    options: Array.isArray(assistant.options)
      ? assistant.options.filter(function (o) { return typeof o === "string" }) : []
  }
  return result
}

function assistantLabel(value) {
  var labels = { phone: "Phone assistant", google: "Google Assistant", alexa: "Amazon Alexa", tencent: "Tencent Xiaowei", sony: "Sony", none: "Off" }
  return labels[value] || "Unknown"
}

function assistantShortLabel(value) {
  var labels = { phone: "Phone", google: "Google", alexa: "Alexa", tencent: "Xiaowei", sony: "Sony", none: "Off" }
  return labels[value] || "Unknown"
}

function ncButtonShortLabel(value) {
  var labels = { nc_asm_off: "NC · AMB · Off", nc_asm: "NC · AMB", nc_off: "NC · Off", asm_off: "AMB · Off", none: "Disabled" }
  return labels[value] || "Unknown"
}

function playbackIcon(status) {
  return status === "playing" ? "󰏤" : "󰐊"
}

function nowPlayingTitle(status) {
  var p = status.playback
  if (p.title !== "") return p.title
  if (p.status === "playing") return "Playing"
  if (p.status === "paused") return "Paused"
  return "Nothing playing"
}

function nowPlayingSubtitle(status) {
  var p = status.playback
  var parts = []
  if (p.artist !== "") parts.push(p.artist)
  if (p.album !== "") parts.push(p.album)
  return parts.join(" · ")
}

// Smooth curve through the six equalizer points for the preview graph:
// returns [{x, y}] in 0..1 space, y=0.5 is flat.
function eqCurvePoints(values, samples) {
  var n = values.length
  var out = []
  if (n < 2) return out
  for (var i = 0; i <= samples; ++i) {
    var t = i / samples * (n - 1)
    var k = Math.min(n - 2, Math.floor(t))
    var u = t - k
    var p0 = values[Math.max(0, k - 1)], p1 = values[k], p2 = values[k + 1], p3 = values[Math.min(n - 1, k + 2)]
    // Catmull-Rom
    var y = 0.5 * ((2 * p1) + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u + (-p0 + 3 * p1 - 3 * p2 + p3) * u * u * u)
    out.push({ x: i / samples, y: 0.5 - clamp(y, -10, 10) / 20 })
  }
  return out
}

function autoPowerOffLabel(value) {
  var labels = {
    off: "Never", "5min": "After 5 min", "15min": "After 15 min", "30min": "After 30 min",
    "60min": "After 1 h", "180min": "After 3 h", when_removed: "When taken off"
  }
  return labels[value] || "Unknown"
}

function sensitivityLabel(value) {
  var labels = { auto: "Auto", high: "High", low: "Low" }
  return labels[value] || "Unknown"
}

function timeoutLabel(value) {
  var labels = { short: "5 s", medium: "15 s", long: "30 s", manual: "Manual" }
  return labels[value] || "Unknown"
}

function ncButtonLabel(value) {
  var labels = {
    nc_asm_off: "NC / Ambient / Off", nc_asm: "NC / Ambient", nc_off: "NC / Off", asm_off: "Ambient / Off", none: "Disabled"
  }
  return labels[value] || "Unknown"
}

function dseeTypeLabel(value) {
  var labels = { standard: "", hx: "HX", hx_ai: "Extreme", ultimate: "Ultimate" }
  return labels[value] || ""
}

function isCustomPreset(preset) {
  return preset === "custom" || /^user_\d$/.test(String(preset))
}

function bandLabels() {
  return ["Clear Bass", "400 Hz", "1 kHz", "2.5 kHz", "6.3 kHz", "16 kHz"]
}

function bandValues(status) {
  var eq = status.equalizer
  var out = [eq.clearBass]
  for (var i = 0; i < 5; ++i) out.push(i < eq.bands.length ? eq.bands[i] : 0)
  return out
}

function eqBandsArgs(values) {
  var args = ["eq-bands"]
  for (var i = 0; i < 6; ++i) args.push(String(clamp(intOr(values[i], 0), -10, 10)))
  return args
}

function connectedDevices(status) {
  return status.multipoint.devices.filter(function (d) { return d.connected })
}

function knownDevices(status) {
  return status.multipoint.devices.filter(function (d) { return !d.connected })
}

function deviceStatusText(device) {
  if (!device.connected) return ""
  return device.playing ? "Connected · playing" : "Connected"
}

function clamp(value, minimum, maximum) {
  return Math.max(minimum, Math.min(maximum, value))
}

function deviceTitle(status) {
  if (status.device.model !== "") return status.device.model
  if (status.device.name !== "") return status.device.name
  return "Sony Headphones"
}

function phaseLabel(phase) {
  if (phase === PHASE_DISCOVERING) return "Discovering"
  if (phase === PHASE_CONNECTING) return "Connecting"
  if (phase === PHASE_SYNCING) return "Synchronizing"
  if (phase === PHASE_READY) return "Connected"
  if (phase === PHASE_ERROR) return "Connection error"
  return "Idle"
}

function levelText(level) {
  return level === UNKNOWN_LEVEL ? "--" : String(level) + "%"
}

function chargingLabel(value) {
  if (value === "yes") return "Charging"
  if (value === "complete") return "Charged"
  return ""
}

function batteryRows(status) {
  var rows = []
  var battery = status.battery
  if (battery.main.present) rows.push({ key: "main", label: "Headphones", value: battery.main })
  if (battery.left.present) rows.push({ key: "left", label: "Left", value: battery.left })
  if (battery.right.present) rows.push({ key: "right", label: "Right", value: battery.right })
  if (battery["case"].present) rows.push({ key: "case", label: "Case", value: battery["case"] })
  return rows
}

function bestBattery(status) {
  var battery = status.battery
  if (battery.main.present) return battery.main.level
  if (battery.left.present && battery.right.present) return Math.round((battery.left.level + battery.right.level) / 2)
  if (battery.left.present) return battery.left.level
  if (battery.right.present) return battery.right.level
  return UNKNOWN_LEVEL
}

function noiseLabel(mode) {
  if (mode === NOISE_OFF) return "Off"
  if (mode === NOISE_ANC) return "Noise cancelling"
  if (mode === NOISE_AMBIENT) return "Ambient sound"
  return "Unknown"
}

function codecLabel(codec) {
  var labels = { sbc: "SBC", aac: "AAC", ldac: "LDAC", aptx: "aptX", aptx_hd: "aptX HD", lc3: "LC3" }
  return labels[codec] || "Unknown codec"
}

function presetLabel(preset) {
  var labels = {
    off: "Off", rock: "Rock", pop: "Pop", jazz: "Jazz", dance: "Dance", edm: "EDM",
    r_and_b_hip_hop: "R&B / Hip-Hop", acoustic: "Acoustic", bright: "Bright", excited: "Excited",
    mellow: "Mellow", relaxed: "Relaxed", vocal: "Vocal", treble: "Treble Boost", bass: "Bass Boost",
    speech: "Speech", heavy: "Heavy", clear: "Clear", hard: "Hard", soft: "Soft", gaming: "Gaming",
    fps_1: "FPS 1", fps_2: "FPS 2", fps_3: "FPS 3", custom: "Custom",
    user_1: "User 1", user_2: "User 2", user_3: "User 3", user_4: "User 4", user_5: "User 5"
  }
  return labels[preset] || "Unknown"
}

function elideError(text) {
  var value = String(text || "").replace(/\s+/g, " ").trim()
  if (value.length <= MAX_ERROR_CHARS) return value
  return value.substring(0, MAX_ERROR_CHARS - 1) + "…"
}

function noiseArgs(mode) {
  if (mode !== NOISE_OFF && mode !== NOISE_ANC && mode !== NOISE_AMBIENT) return []
  return ["noise", mode]
}

function toggleArgs(command, enabled) {
  return [command, enabled ? "on" : "off"]
}

function ambientArgs(level) {
  return ["ambient-level", String(clamp(intOr(level, 0), 0, 20))]
}

function mdrVolumeToPercent(level) {
  var clamped = clamp(intOr(level, 0), 0, MDR_VOLUME_MAXIMUM)
  return Math.round(clamped * VOLUME_PERCENT_MAXIMUM / MDR_VOLUME_MAXIMUM)
}

function percentToMdrVolume(percent) {
  var clamped = clamp(intOr(percent, 0), 0, VOLUME_PERCENT_MAXIMUM)
  return Math.round(clamped * MDR_VOLUME_MAXIMUM / VOLUME_PERCENT_MAXIMUM)
}

function canonicalVolumePercent(percent) {
  return mdrVolumeToPercent(percentToMdrVolume(percent))
}

function volumeArgs(volume) {
  return ["volume", String(clamp(intOr(volume, 0), 0, VOLUME_PERCENT_MAXIMUM))]
}
