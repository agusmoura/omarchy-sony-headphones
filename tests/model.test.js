const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const source = fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8")
const context = {}
vm.createContext(context)
vm.runInContext(source, context, { filename: "Model.js" })

const live = JSON.stringify({
  schema_version: 1,
  daemon_version: "0.2.0",
  revision: 7,
  phase: "ready",
  connected: true,
  device: { name: "WH-1000XM5", model: "WH-1000XM5", firmware: "2.3.1", protocol: 2, codec: "ldac" },
  battery: {
    main: { present: true, level: 73, charging: "no" },
    left: { present: false, level: 0, charging: "unknown" },
    right: { present: false, level: 0, charging: "unknown" },
    case: { present: false, level: 0, charging: "unknown" }
  },
  capabilities: {
    battery_single: true,
    noise_cancelling: true,
    ambient_sound: true,
    speak_to_chat: true,
    equalizer: true,
    dsee: true,
    connection_mode: true
  },
  noise: { mode: "anc", ambient_level: 12, focus_on_voice: false, adaptive: false, adaptive_sensitivity: "standard" },
  speak_to_chat: { enabled: true, sensitivity: "auto", timeout: "medium" },
  equalizer: {
    preset: "bright",
    available_presets: ["off", "bright", "bass"],
    clear_bass: 2,
    bands: [-2, -1, 0, 1, 2],
    dsee_enabled: true,
    dsee_type: "ultimate"
  },
  playback: { status: "playing", volume: 42 },
  connection: { priority: "quality" },
  power: { auto_power_off: "when_removed", auto_power_off_options: ["when_removed", "off"] },
  behaviour: { pause_when_removed: true, touch_sensor: false, voice_guidance: true, voice_guidance_volume: 1 },
  voice_assistant: { current: "none", options: ["phone", "google", "none"] },
  multipoint: { enabled: true, pairing: false, devices: [
    { address: "FC:70:2E:1C:4C:42", name: "sage", connected: true, playing: true },
    { address: "C0:2C:5C:3E:32:FD", name: "phone", connected: false, playing: false }
  ] },
  last_error: ""
})

const status = context.parseStatus(live)
assert.equal(status.ok, true)
assert.equal(status.connected, true)
assert.equal(status.device.model, "WH-1000XM5")
assert.equal(status.device.codec, "ldac")
assert.equal(status.battery.main.level, 73)
assert.equal(status.capabilities.noiseCancelling, true)
assert.equal(status.capabilities.batteryCase, false)
assert.equal(status.noise.mode, "anc")
assert.equal(status.equalizer.bands.join(","), "-2,-1,0,1,2")
assert.equal(status.equalizer.availablePresets.join(","), "off,bright,bass")
assert.equal(context.codecLabel("ldac"), "LDAC")
assert.equal(status.power.autoPowerOff, "when_removed")
assert.equal(status.power.autoPowerOffOptions.join(","), "when_removed,off")
assert.equal(status.behaviour.touchSensor, false)
assert.equal(status.behaviour.voiceGuidance, true)
assert.equal(status.multipoint.enabled, true)
assert.equal(context.connectedDevices(status).length, 1)
assert.equal(context.knownDevices(status)[0].name, "phone")
assert.equal(context.bandValues(status).join(","), "2,-2,-1,0,1,2")
assert.equal(context.eqBandsArgs([2, -2, -1, 0, 1, 2]).join(" "), "eq-bands 2 -2 -1 0 1 2")
assert.equal(context.isCustomPreset("user_1"), true)
assert.equal(status.voiceAssistant.current, "none")
assert.equal(status.voiceAssistant.options.join(","), "phone,google,none")
assert.equal(context.assistantLabel("google"), "Google Assistant")
assert.equal(context.nowPlayingTitle(status), "Playing")
var curve = context.eqCurvePoints([0, 0, 0, 0, 0, 0], 10)
assert.equal(curve.length, 11)
assert.equal(curve[5].y, 0.5)
assert.equal(context.eqCurvePoints([10, 10, 10, 10, 10, 10], 4)[2].y, 0)
assert.equal(context.isCustomPreset("bright"), false)
assert.equal(context.autoPowerOffLabel("when_removed"), "When taken off")
assert.equal(context.deviceStatusText({ connected: true, playing: true }), "Connected · playing")
// missing optional sections fall back to safe defaults
var minimal = context.parseStatus(JSON.stringify({ schema_version: 1, phase: "idle", connected: false }))
assert.equal(minimal.ok, true)
assert.equal(minimal.behaviour.touchSensor, null)
assert.equal(minimal.multipoint.devices.length, 0)
assert.equal(context.deviceTitle(status), "WH-1000XM5")

const buds = context.parseStatus(JSON.stringify({
  schema_version: 1,
  connected: true,
  battery: {
    left: { present: true, level: 61, charging: "no" },
    right: { present: true, level: 59, charging: "yes" },
    case: { present: true, level: 88, charging: "no" }
  }
}))
assert.equal(context.bestBattery(buds), 60)
assert.equal(context.batteryRows(buds).length, 3)
assert.equal(context.chargingLabel(buds.battery.right.charging), "Charging")
assert.deepEqual(Array.from(buds.equalizer.availablePresets), [])

assert.equal(context.parseStatus("").ok, false)
assert.equal(context.parseStatus("not json").ok, false)
assert.equal(context.parseStatus("{}").ok, false)
const future = context.parseStatus('{"schema_version":2}')
assert.equal(future.schemaTooNew, true)
assert.match(future.lastError, /newer/)

assert.deepEqual(Array.from(context.noiseArgs("ambient")), ["noise", "ambient"])
assert.deepEqual(Array.from(context.noiseArgs("invalid")), [])
assert.deepEqual(Array.from(context.ambientArgs(99)), ["ambient-level", "20"])
assert.deepEqual(Array.from(context.volumeArgs(-5)), ["volume", "0"])
assert.deepEqual(Array.from(context.volumeArgs(101)), ["volume", "100"])
assert.equal(context.mdrVolumeToPercent(0), 0)
assert.equal(context.mdrVolumeToPercent(1), 3)
assert.equal(context.mdrVolumeToPercent(15), 50)
assert.equal(context.mdrVolumeToPercent(30), 100)
assert.equal(context.percentToMdrVolume(0), 0)
assert.equal(context.percentToMdrVolume(20), 6)
assert.equal(context.percentToMdrVolume(50), 15)
assert.equal(context.percentToMdrVolume(100), 30)
assert.equal(context.canonicalVolumePercent(18), 17)
assert.equal(context.canonicalVolumePercent(20), 20)
assert.equal(context.canonicalVolumePercent(50), 50)
assert.equal(context.canonicalVolumePercent(99), 100)
for (let percent = 0; percent <= 100; ++percent) {
  const canonical = context.canonicalVolumePercent(percent)
  assert.ok(Math.abs(canonical - percent) <= 2)
  assert.equal(context.canonicalVolumePercent(canonical), canonical)
}
assert.equal(context.levelText(context.UNKNOWN_LEVEL), "--")
assert.equal(context.elideError("x\n   y"), "x y")
assert.ok(context.elideError("x".repeat(400)).length <= context.MAX_ERROR_CHARS)

console.log("model.test.js: all checks passed")
