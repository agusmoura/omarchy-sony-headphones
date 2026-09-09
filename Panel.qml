pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Sony headphones control panel.
//
// Layout: hero (name, status, battery) → tab strip → one tab's content.
// Keyboard: 1–4 or h/l on the tab strip switch tabs, j/k walk the rows,
// h/l adjust sliders and pick chips, Enter/Space activates, Esc closes.
// Sliders deliberately ignore the mouse wheel so scrolling the panel never
// changes a setting.
Panel {
  id: root
  moduleName: "agus.sony-headphones"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property var service: null

  readonly property color foreground: root.bar ? root.bar.foreground : Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property color urgent: root.bar ? root.bar.urgent : Color.urgent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
  readonly property bool live: service !== null && service.connected
  readonly property var caps: service ? service.status.capabilities : Model.defaultCapabilities()
  readonly property var eqPresets: service ? service.status.equalizer.availablePresets : []
  readonly property var deviceRows: service ? Model.connectedDevices(service.status).concat(Model.knownDevices(service.status)) : []
  readonly property var battery: service ? service.status.battery.main : Model.defaultBattery()

  // ---- tabs -----------------------------------------------------------
  readonly property var tabs: [
    { key: "sound", label: "Sound", glyph: "" },
    { key: "eq", label: "Equalizer", glyph: "" },
    { key: "devices", label: "Devices", glyph: "" },
    { key: "settings", label: "Settings", glyph: "" }
  ]
  property string currentTab: "sound"
  readonly property int currentTabIndex: tabIndex(currentTab)

  function tabIndex(key) {
    for (var i = 0; i < tabs.length; ++i) if (tabs[i].key === key) return i
    return 0
  }

  function selectTab(key) {
    if (key === currentTab) return
    currentTab = key
    powerOffArmed = false
    Qt.callLater(function() {
      root.resetScroll()
      root.clampCursor()
    })
  }

  property bool cursorActive: false
  property string focusSection: "tabs"
  property int selectedIndex: 0
  property bool powerOffArmed: false

  // ---- section catalogue (per tab) -------------------------------------
  function chips(section) {
    if (section === "tabs") return tabs.map(function(t) {
      return { key: t.key, label: t.label, glyph: t.glyph, selected: t.key === currentTab } })
    if (!live) return []
    var s = service
    if (section === "noise") {
      var a = []
      if (caps.noiseCancelling) a.push({ key: Model.NOISE_ANC, label: "Noise cancelling", glyph: "", selected: s.noiseMode === Model.NOISE_ANC })
      if (caps.ambientSound) a.push({ key: Model.NOISE_AMBIENT, label: "Ambient", glyph: "", selected: s.noiseMode === Model.NOISE_AMBIENT })
      a.push({ key: Model.NOISE_OFF, label: "Off", glyph: "", selected: s.noiseMode === Model.NOISE_OFF })
      return a
    }
    if (section === "stcSens") return ["auto", "high", "low"].map(function(k) {
      return { key: k, label: Model.sensitivityLabel(k), glyph: "", selected: s.speakToChatSensitivity === k } })
    if (section === "stcTime") return ["short", "medium", "long", "manual"].map(function(k) {
      return { key: k, label: Model.timeoutLabel(k), glyph: "", selected: s.speakToChatTimeout === k } })
    if (section === "eqPreset") return eqPresets.map(function(p) {
      return { key: p, label: Model.presetLabel(p), glyph: "", selected: s.equalizerPreset === p } })
    if (section === "connection") return [
      { key: "quality", label: "Sound quality", glyph: "", selected: s.connectionPriority === "quality" },
      { key: "stable", label: "Stable connection", glyph: "", selected: s.connectionPriority === "stable" }]
    if (section === "autoOff") return s.status.power.autoPowerOffOptions.map(function(k) {
      return { key: k, label: Model.autoPowerOffLabel(k), glyph: "", selected: s.autoPowerOff === k } })
    if (section === "ncButton") return ["nc_asm_off", "nc_asm", "nc_off", "asm_off"].map(function(k) {
      return { key: k, label: Model.ncButtonLabel(k), glyph: "", selected: s.ncButton === k } })
    if (section === "powerOff") return [{ key: "off", glyph: "⏻", selected: powerOffArmed,
      label: powerOffArmed ? "Click again to power off" : "Power off headphones" }]
    return []
  }

  readonly property var tabChips: chips("tabs")
  readonly property var noiseChips: chips("noise")
  readonly property var stcSensChips: chips("stcSens")
  readonly property var stcTimeChips: chips("stcTime")
  readonly property var eqPresetChips: chips("eqPreset")
  readonly property var connectionChips: chips("connection")
  readonly property var autoOffChips: chips("autoOff")
  readonly property var ncButtonChips: chips("ncButton")
  readonly property var powerOffChips: chips("powerOff")

  readonly property bool inSound: currentTab === "sound"
  readonly property bool inEq: currentTab === "eq"
  readonly property bool inDevices: currentTab === "devices"
  readonly property bool inSettings: currentTab === "settings"

  readonly property bool showNoise: live && inSound && noiseChips.length > 0
  readonly property bool showAmbient: live && inSound && caps.ambientSound
  readonly property bool ambientActive: showAmbient && service.noiseMode === Model.NOISE_AMBIENT
  readonly property bool showSpeak: live && inSound && caps.speakToChat
  readonly property bool showSpeakConfig: showSpeak && service.speakToChat
  readonly property bool showVolume: live && inSound && caps.playbackVolume
  readonly property bool showEq: live && inEq && eqPresets.length > 0
  readonly property bool showBands: showEq && Model.isCustomPreset(service.equalizerPreset)
  readonly property bool showDsee: live && inEq && caps.dsee
  readonly property bool showConnection: live && inDevices && caps.connectionMode
  readonly property bool showMultipoint: live && inDevices && caps.multipointToggle
  readonly property bool showDevices: live && inDevices && caps.pairedDeviceManagement && deviceRows.length > 0
  readonly property bool showAutoOff: live && inSettings && caps.autoPowerOff && autoOffChips.length > 0
  readonly property bool showPause: live && inSettings && caps.autoPause && service.status.behaviour.pauseWhenRemoved !== null
  readonly property bool showTouch: live && inSettings && caps.touchSensor
  readonly property bool showVoice: live && inSettings && caps.voiceGuidance && service.status.behaviour.voiceGuidance !== null
  readonly property bool showNcButton: live && inSettings && caps.noiseControlButton
  readonly property bool showPowerOff: live && inSettings && caps.shutdown

  readonly property var visibleSections: {
    var s = ["tabs"]
    if (!live) return s
    if (showNoise) s.push("noise")
    if (showAmbient) { s.push("ambient"); s.push("focus") }
    if (showSpeak) s.push("speak")
    if (showSpeakConfig) { s.push("stcSens"); s.push("stcTime") }
    if (showVolume) s.push("volume")
    if (showEq) s.push("eqPreset")
    if (showBands) s.push("eqBands")
    if (showDsee) s.push("dsee")
    if (showConnection) s.push("connection")
    if (showMultipoint) s.push("multipoint")
    if (showDevices) s.push("devices")
    if (showAutoOff) s.push("autoOff")
    if (showPause) s.push("pause")
    if (showTouch) s.push("touch")
    if (showVoice) s.push("voice")
    if (showNcButton) s.push("ncButton")
    if (showPowerOff) s.push("powerOff")
    return s
  }

  function sectionKind(section) {
    if (section === "ambient" || section === "volume") return "slider"
    if (section === "eqBands") return "bands"
    if (section === "devices") return "list"
    if (["focus", "speak", "dsee", "multipoint", "pause", "touch", "voice"].indexOf(section) >= 0) return "toggle"
    return "chips"
  }

  function sectionCount(section) {
    var kind = sectionKind(section)
    if (kind === "slider") return 0
    if (kind === "toggle") return 1
    if (kind === "bands") return 6
    if (kind === "list") return deviceRows.length
    return chips(section).length
  }

  function open() { root.controller.show() }
  function close() { root.controller.hide() }
  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.hostWidget || root, direction)
    return false
  }

  // ---- cursor -----------------------------------------------------------
  function firstIndexForSection(section) {
    if (section === "tabs") return currentTabIndex
    return sectionKind(section) === "slider" ? -1 : 0
  }

  function clampCursor() {
    if (visibleSections.indexOf(focusSection) < 0) {
      focusSection = visibleSections[0]
      selectedIndex = firstIndexForSection(focusSection)
      return
    }
    var count = sectionCount(focusSection)
    if (count === 0) { selectedIndex = -1; return }
    selectedIndex = Math.max(0, Math.min(count - 1, selectedIndex))
  }

  function setCursor(section, index, item) {
    cursorActive = true
    focusSection = section
    selectedIndex = index
    if (item) ensureCursorVisible(item)
  }

  function moveCursorVertical(delta) {
    if (!cursorActive) {
      cursorActive = true
      focusSection = visibleSections.length > 1 ? visibleSections[1] : "tabs"
      selectedIndex = firstIndexForSection(focusSection)
      return
    }
    if (focusSection === "eqBands" || focusSection === "devices") {
      var next = selectedIndex + delta
      if (next >= 0 && next < sectionCount(focusSection)) { selectedIndex = next; return }
    }
    var current = visibleSections.indexOf(focusSection)
    if (current < 0) current = 0
    var target = Math.max(0, Math.min(visibleSections.length - 1, current + delta))
    focusSection = visibleSections[target]
    selectedIndex = delta < 0 && (focusSection === "eqBands" || focusSection === "devices")
      ? sectionCount(focusSection) - 1 : firstIndexForSection(focusSection)
  }

  function moveCursorHorizontal(delta) {
    if (!cursorActive) {
      cursorActive = true
      focusSection = "tabs"
      selectedIndex = currentTabIndex
    }
    if (focusSection === "tabs") {
      var t = Math.max(0, Math.min(tabs.length - 1, currentTabIndex + delta))
      selectedIndex = t
      selectTab(tabs[t].key)
      focusSection = "tabs"
      return
    }
    if (!service) return
    if (focusSection === "ambient") { service.setAmbientLevel(service.ambientLevel + delta); return }
    if (focusSection === "volume") { service.setVolume(service.volume + delta * 5); return }
    if (focusSection === "eqBands") {
      var values = service.equalizerBands.slice()
      values[selectedIndex] = Model.clamp(values[selectedIndex] + delta, -10, 10)
      service.setEqualizerBands(values)
      return
    }
    var count = sectionCount(focusSection)
    if (sectionKind(focusSection) === "chips" && count > 0)
      selectedIndex = Math.max(0, Math.min(count - 1, selectedIndex + delta))
  }

  function activateChip(section, key) {
    if (section === "tabs") { selectTab(key); return }
    if (!live) return
    var s = service
    if (section === "noise") s.setNoiseMode(key)
    else if (section === "stcSens") s.setSpeakToChatSensitivity(key)
    else if (section === "stcTime") s.setSpeakToChatTimeout(key)
    else if (section === "eqPreset") s.setEqualizerPreset(key)
    else if (section === "connection") s.setConnectionPriority(key)
    else if (section === "autoOff") s.setAutoPowerOff(key)
    else if (section === "ncButton") s.setNcButton(key)
    else if (section === "powerOff") {
      if (powerOffArmed) { powerOffArmed = false; s.powerOff() }
      else { powerOffArmed = true; powerOffTimer.restart() }
    }
  }

  function toggleSection(section) {
    if (!live) return
    var s = service
    if (section === "focus") s.setFocusOnVoice(!s.focusOnVoice)
    else if (section === "speak") s.setSpeakToChat(!s.speakToChat)
    else if (section === "dsee") s.setDsee(!s.dseeEnabled)
    else if (section === "multipoint") s.setMultipoint(!s.multipoint)
    else if (section === "pause") s.setPauseWhenRemoved(!s.pauseWhenRemoved)
    else if (section === "touch") s.setTouchSensor(!s.touchSensor)
    else if (section === "voice") s.setVoiceGuidance(!s.voiceGuidance)
  }

  function toggleDevice(device) {
    if (!live || !device) return
    if (device.connected) service.disconnectDevice(device.address)
    else service.connectDevice(device.address)
  }

  function activateCursor() {
    if (!cursorActive) return
    var kind = sectionKind(focusSection)
    if (kind === "chips") {
      var list = chips(focusSection)
      if (selectedIndex >= 0 && selectedIndex < list.length) activateChip(focusSection, list[selectedIndex].key)
    } else if (kind === "toggle") toggleSection(focusSection)
    else if (kind === "list" && selectedIndex >= 0 && selectedIndex < deviceRows.length) toggleDevice(deviceRows[selectedIndex])
  }

  function resetScroll() {
    var flick = scrollArea ? scrollArea.contentItem : null
    if (flick && flick.contentY !== undefined) flick.contentY = 0
  }

  function ensureCursorVisible(item) {
    if (!item || !scrollArea) return
    var flick = scrollArea.contentItem
    if (!flick || flick.contentY === undefined) return
    var margin = Style.space(6)
    var point = item.mapToItem(flick.contentItem || flick, 0, 0)
    var top = point.y
    var bottom = top + (item.height || 0)
    var maxY = Math.max(0, (flick.contentHeight || 0) - flick.height)
    if (top < flick.contentY + margin) flick.contentY = Math.max(0, Math.min(maxY, top - margin))
    else if (bottom > flick.contentY + flick.height - margin)
      flick.contentY = Math.max(0, Math.min(maxY, bottom + margin - flick.height))
  }

  onVisibleSectionsChanged: Qt.callLater(clampCursor)

  onOpenedChanged: {
    if (!service) return
    service.setPanelOpen(root.opened)
    powerOffArmed = false
    if (root.opened) {
      service.refresh()
      cursorActive = false
      Qt.callLater(function() {
        root.clampCursor()
        root.resetScroll()
        keyCatcher.forceActiveFocus()
      })
    }
  }

  Timer {
    id: powerOffTimer
    interval: 4000
    repeat: false
    onTriggered: root.powerOffArmed = false
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.hostWidget || root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(content.implicitHeight, Style.space(720))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        if (dy !== 0) root.moveCursorVertical(dy)
        else if (dx !== 0) root.moveCursorHorizontal(dx)
      }
      onActivateRequested: root.activateCursor()
      onTextKey: function(text) {
        var key = String(text).toLowerCase()
        var n = parseInt(key, 10)
        if (n >= 1 && n <= root.tabs.length) { root.selectTab(root.tabs[n - 1].key); return }
        if (!root.live) return
        if (key === "n" && root.caps.noiseCancelling) root.service.setNoiseMode(Model.NOISE_ANC)
        else if (key === "a" && root.caps.ambientSound) root.service.setNoiseMode(Model.NOISE_AMBIENT)
        else if (key === "o") root.service.setNoiseMode(Model.NOISE_OFF)
        else if (key === "r") root.service.requestRefresh()
      }

      ScrollView {
        id: scrollArea
        anchors.fill: parent
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.vertical.policy: content.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        Binding {
          target: scrollArea.contentItem
          property: "interactive"
          value: content.implicitHeight > scrollArea.height
        }

        Column {
          id: content
          width: scrollArea.availableWidth
          spacing: Style.spacing.panelGap

          // ---- hero ---------------------------------------------------------
          PanelHero {
            width: parent.width
            title: root.service ? Model.deviceTitle(root.service.status) : "Sony Headphones"
            meta: {
              if (!root.service) return "Service unavailable"
              var st = root.service.status
              if (!st.connected) return Model.phaseLabel(st.phase)
              var parts = [Model.codecLabel(st.device.codec)]
              if (st.device.firmware !== "") parts.push("Firmware " + st.device.firmware)
              return parts.join(" · ")
            }
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: root.live ? 1.0 : 0.5
            iconComponent: Component {
              Text {
                text: Model.HEADPHONES_ICON
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
              }
            }
          }

          // battery, always in view
          RowLayout {
            visible: root.live && root.battery.present
            width: parent.width
            spacing: Style.spacing.controlGap
            Text {
              text: root.battery.charging === "yes" ? "󰂄" : (root.battery.level <= 20 ? "󰁻" : "󰁹")
              color: root.battery.level <= 20 && root.battery.charging !== "yes" ? root.urgent : root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.icon
            }
            Rectangle {
              Layout.fillWidth: true
              Layout.alignment: Qt.AlignVCenter
              implicitHeight: Style.space(6)
              radius: height / 2
              color: Style.normalFillFor(root.foreground, Color.accent)
              Rectangle {
                width: parent.width * (root.battery.level === Model.UNKNOWN_LEVEL ? 0 : root.battery.level / 100)
                height: parent.height
                radius: parent.radius
                color: root.battery.level <= 20 && root.battery.charging !== "yes" ? root.urgent : root.foreground
                Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
              }
            }
            Text {
              text: Model.levelText(root.battery.level) + (Model.chargingLabel(root.battery.charging) !== "" ? " · " + Model.chargingLabel(root.battery.charging) : "")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
          }

          Text {
            visible: root.service && (root.service.actionError !== "" || root.service.status.lastError !== "")
            width: parent.width
            text: root.service && root.service.actionError !== ""
              ? root.service.actionError
              : (root.service ? root.service.status.lastError : "")
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          // ---- tab strip ----------------------------------------------------
          ChipRow {
            visible: root.live
            width: parent.width
            sectionName: "tabs"
            chips: root.tabChips
            columns: 4
            stretch: true
          }

          PanelSeparator { visible: root.live; width: parent.width }

          // ================= SOUND =================
          Caption { visible: root.showNoise; text: "Noise control" }
          ChipRow {
            visible: root.showNoise
            width: parent.width
            sectionName: "noise"
            chips: root.noiseChips
            columns: 3
            stretch: true
          }
          SliderRow {
            visible: root.showAmbient
            width: parent.width
            opacity: root.ambientActive ? 1.0 : 0.45
            Behavior on opacity { NumberAnimation { duration: 120 } }
            sectionName: "ambient"
            label: root.ambientActive ? "Ambient level" : "Ambient level · switches to Ambient when moved"
            minimum: 0
            maximum: 20
            value: root.service ? root.service.ambientLevel : 0
            onCommitted: function(v) { root.service.setAmbientLevel(v) }
          }
          ToggleRow {
            visible: root.showAmbient
            opacity: root.ambientActive ? 1.0 : 0.45
            Behavior on opacity { NumberAnimation { duration: 120 } }
            sectionName: "focus"
            label: "Focus on voice"
            caption: "Let voices through, soften everything else"
            checked: root.service && root.service.focusOnVoice
          }

          Caption { visible: root.showSpeak; text: "Conversation" }
          ToggleRow {
            visible: root.showSpeak
            sectionName: "speak"
            label: "Speak-to-Chat"
            caption: "Pause music and let sound in when you start talking"
            checked: root.service && root.service.speakToChat
          }
          FieldLabel { visible: root.showSpeakConfig; text: "Voice sensitivity" }
          ChipRow {
            visible: root.showSpeakConfig
            width: parent.width
            sectionName: "stcSens"
            chips: root.stcSensChips
            columns: 3
            stretch: true
          }
          FieldLabel { visible: root.showSpeakConfig; text: "Resume music after silence" }
          ChipRow {
            visible: root.showSpeakConfig
            width: parent.width
            sectionName: "stcTime"
            chips: root.stcTimeChips
            columns: 4
            stretch: true
          }

          Caption { visible: root.showVolume; text: "Volume" }
          SliderRow {
            visible: root.showVolume
            width: parent.width
            sectionName: "volume"
            label: "Headphones"
            minimum: 0
            maximum: 100
            suffix: "%"
            value: root.service ? root.service.volume : 0
            onCommitted: function(v) { root.service.setVolume(v) }
          }

          // ================= EQUALIZER =================
          Caption { visible: root.showEq; text: "Preset" }
          ChipRow {
            visible: root.showEq
            width: parent.width
            sectionName: "eqPreset"
            chips: root.eqPresetChips
            columns: 3
            stretch: true
            compact: true
          }
          Caption { visible: root.showBands; text: "Bands" }
          Column {
            visible: root.showBands
            width: parent.width
            spacing: Style.spacing.sm
            Repeater {
              model: root.showBands ? 6 : 0
              BandRow {
                required property int index
                width: content.width
                bandIndex: index
              }
            }
          }
          Hint {
            visible: root.showEq && !root.showBands
            text: "Choose Custom, User 1 or User 2 to shape the bands yourself."
          }
          Caption { visible: root.showDsee; text: "Processing" }
          ToggleRow {
            visible: root.showDsee
            sectionName: "dsee"
            label: "DSEE " + (root.service ? Model.dseeTypeLabel(root.service.status.equalizer.dseeType) : "")
            caption: "Restore detail lost to audio compression"
            checked: root.service && root.service.dseeEnabled
          }

          // ================= DEVICES =================
          Caption { visible: root.showConnection; text: "Bluetooth priority" }
          ChipRow {
            visible: root.showConnection
            width: parent.width
            sectionName: "connection"
            chips: root.connectionChips
            columns: 2
            stretch: true
          }
          Hint {
            visible: root.showConnection
            text: root.service && root.service.connectionPriority === "quality"
              ? "Sound quality enables LDAC when the link is clean."
              : "Stable connection uses AAC or SBC and tolerates interference."
          }
          Caption { visible: root.showMultipoint || root.showDevices; text: "Multipoint" }
          ToggleRow {
            visible: root.showMultipoint
            sectionName: "multipoint"
            label: "Connect to two devices"
            caption: root.service && root.service.multipoint ? "On · LDAC drops to AAC while two devices are linked" : "Off · one device at a time"
            checked: root.service && root.service.multipoint
          }
          FieldLabel { visible: root.showDevices; text: "Paired devices · click to connect or disconnect" }
          Repeater {
            model: root.showDevices ? root.deviceRows : []
            DeviceRow {
              required property var modelData
              required property int index
              width: content.width
              device: modelData
              rowIndex: index
            }
          }

          // ================= SETTINGS =================
          Caption { visible: root.showAutoOff; text: "Automatic power off" }
          ChipRow {
            visible: root.showAutoOff
            width: parent.width
            sectionName: "autoOff"
            chips: root.autoOffChips
            columns: 3
            stretch: true
          }
          Caption { visible: root.showPause || root.showTouch || root.showVoice; text: "Behaviour" }
          ToggleRow {
            visible: root.showPause
            sectionName: "pause"
            label: "Pause when taken off"
            caption: "Wearing detection pauses and resumes playback"
            checked: root.service && root.service.pauseWhenRemoved
          }
          ToggleRow {
            visible: root.showTouch
            sectionName: "touch"
            label: "Touch sensor panel"
            caption: "Tap and swipe gestures on the right ear cup"
            checked: root.service && root.service.touchSensor
          }
          ToggleRow {
            visible: root.showVoice
            sectionName: "voice"
            label: "Voice guidance"
            caption: "Spoken status messages in the headphones"
            checked: root.service && root.service.voiceGuidance
          }
          Caption { visible: root.showNcButton; text: "NC/AMB button cycles through" }
          ChipRow {
            visible: root.showNcButton
            width: parent.width
            sectionName: "ncButton"
            chips: root.ncButtonChips
            columns: 2
            stretch: true
            compact: true
          }
          PanelSeparator { visible: root.showPowerOff; width: parent.width }
          ChipRow {
            visible: root.showPowerOff
            width: parent.width
            sectionName: "powerOff"
            chips: root.powerOffChips
            columns: 1
            stretch: true
            destructive: true
          }

          // ---- not connected ----------------------------------------------
          Text {
            visible: root.service && !root.service.connected
            width: parent.width
            text: {
              if (!root.service || !root.service.daemonReachable) return "Starting the control service…"
              var phase = root.service.status.phase
              if (phase === Model.PHASE_CONNECTING || phase === Model.PHASE_SYNCING || phase === Model.PHASE_DISCOVERING)
                return "Opening the control channel…"
              if (phase === Model.PHASE_ERROR && root.service.status.lastError !== "") return ""
              return "Connect your Sony headphones over Bluetooth. The control channel opens automatically."
            }
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
          }
        }
      }
    }
  }

  // ---- components -------------------------------------------------------
  component Caption: PanelSectionHeader {
    foreground: root.foreground
    fontFamily: root.fontFamily
  }

  component FieldLabel: Text {
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  component Hint: Text {
    width: parent ? parent.width : implicitWidth
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.bodySmall
    wrapMode: Text.WordWrap
  }

  component Chip: Button {
    id: chip
    property string glyph: ""
    property string label: ""
    property bool compact: false
    property bool destructive: false
    signal triggered()

    text: label
    iconText: chip.glyph
    bordered: true
    foreground: destructive ? root.urgent : root.foreground
    accent: destructive ? root.urgent : Color.accent
    fontFamily: root.fontFamily
    fontSize: compact ? Style.font.caption : Style.font.bodySmall
    iconSize: Style.font.icon
    horizontalPadding: compact ? Style.spacing.sm : Style.spacing.controlPaddingX
    onClicked: chip.triggered()
  }

  // Grid of chips. `stretch` makes every chip in a row the same width so
  // rows line up into a clean segmented control.
  component ChipRow: Item {
    id: chipRow
    property string sectionName: ""
    property var chips: []
    property int columns: 3
    property bool stretch: false
    property bool compact: false
    property bool destructive: false
    readonly property int columnCount: Math.max(1, Math.min(columns, chips.length))
    readonly property int rowCount: chips.length > 0 ? Math.ceil(chips.length / columnCount) : 0

    implicitHeight: rows.implicitHeight

    Column {
      id: rows
      width: parent.width
      spacing: Style.spacing.md

      Repeater {
        model: chipRow.rowCount

        RowLayout {
          id: rowSlot
          required property int index
          width: rows.width
          spacing: Style.spacing.md

          Item { visible: !chipRow.stretch; Layout.fillWidth: true }

          Repeater {
            model: chipRow.chips.slice(rowSlot.index * chipRow.columnCount,
              Math.min(chipRow.chips.length, (rowSlot.index + 1) * chipRow.columnCount))

            Chip {
              id: chipItem
              required property var modelData
              required property int index
              readonly property int chipIndex: rowSlot.index * chipRow.columnCount + index

              Layout.fillWidth: chipRow.stretch
              Layout.preferredWidth: chipRow.stretch ? 1 : implicitWidth
              glyph: String(modelData.glyph || "")
              label: modelData.label || ""
              compact: chipRow.compact
              destructive: chipRow.destructive
              selected: modelData.selected === true
              hasCursor: root.cursorActive && root.focusSection === chipRow.sectionName && root.selectedIndex === chipIndex
              onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(chipItem)
              onHovered: function(isHovered) {
                if (isHovered) root.setCursor(chipRow.sectionName, chipIndex, chipItem)
              }
              onTriggered: root.activateChip(chipRow.sectionName, modelData.key)
            }
          }

          Item { visible: !chipRow.stretch; Layout.fillWidth: true }
        }
      }
    }
  }

  // Slider that only reacts to drag and keyboard — never to the wheel, so
  // scrolling the panel cannot change a setting by accident.
  component QuietSlider: Item {
    id: slider
    property real value: 0
    property real minimum: 0
    property real maximum: 1
    property bool dragging: false
    property real liveValue: value
    readonly property real trackHeight: Math.max(4, Math.round(Style.spacing.controlHeight * 0.11))
    readonly property real knobSize: Math.max(14, Math.round(Style.spacing.controlHeight * 0.38))
    readonly property real range: Math.max(0.0001, maximum - minimum)
    readonly property real progress: Math.max(0, Math.min(1, (liveValue - minimum) / range))
    readonly property bool hot: area.containsMouse || dragging
    signal released(int value)

    onValueChanged: if (!dragging) liveValue = value
    implicitHeight: Math.max(Style.space(22), knobSize + Style.spacing.md)

    Rectangle {
      id: track
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.right: parent.right
      height: slider.trackHeight
      radius: height / 2
      color: Style.selectedFillFor(root.foreground, Color.accent)
    }
    Rectangle {
      anchors.verticalCenter: track.verticalCenter
      anchors.left: track.left
      height: track.height
      radius: track.radius
      color: root.foreground
      width: track.width * slider.progress
      Behavior on width { enabled: !slider.dragging; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
    }
    Rectangle {
      width: slider.knobSize
      height: slider.knobSize
      radius: slider.knobSize / 2
      color: root.foreground
      border.width: Math.max(1, Style.space(2))
      border.color: root.bar ? root.bar.background : Color.background
      anchors.verticalCenter: track.verticalCenter
      x: Math.max(0, Math.min(track.width - width, track.width * slider.progress - width / 2))
      scale: slider.hot ? 1.15 : 1.0
      Behavior on x { enabled: !slider.dragging; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
      Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
    }
    MouseArea {
      id: area
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton
      function valueFromX(x) {
        var clamped = Math.max(0, Math.min(track.width, x))
        return Math.round(Math.max(slider.minimum, Math.min(slider.maximum, slider.minimum + (clamped / track.width) * slider.range)))
      }
      onPressed: function(mouse) { slider.dragging = true; slider.liveValue = valueFromX(mouse.x) }
      onPositionChanged: function(mouse) { if (slider.dragging) slider.liveValue = valueFromX(mouse.x) }
      onReleased: function() {
        slider.dragging = false
        slider.released(Math.round(slider.liveValue))
      }
      // No onWheel on purpose: the wheel keeps scrolling the panel.
    }
  }

  component SliderRow: Column {
    id: sliderRow
    property string sectionName: ""
    property string label: ""
    property string suffix: ""
    property real minimum: 0
    property real maximum: 1
    property real value: 0
    signal committed(int value)
    readonly property bool cursorHere: root.cursorActive && root.focusSection === sectionName

    spacing: Style.spacing.labelGap

    RowLayout {
      width: parent.width
      Text { text: sliderRow.label; color: root.foreground; font.family: root.fontFamily; font.pixelSize: Style.font.body }
      Item { Layout.fillWidth: true }
      Text {
        text: Math.round(inner.dragging ? inner.liveValue : sliderRow.value) + sliderRow.suffix
        color: sliderRow.cursorHere ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }
    CursorSurface {
      id: surface
      width: parent.width
      height: inner.implicitHeight + Style.spacing.controlGap
      hasCursor: sliderRow.cursorHere
      onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(surface)
      foreground: root.foreground
      outline: true
      QuietSlider {
        id: inner
        anchors.fill: parent
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        minimum: sliderRow.minimum
        maximum: sliderRow.maximum
        value: sliderRow.value
        onReleased: function(v) { sliderRow.committed(v) }
      }
      HoverHandler { onHoveredChanged: if (hovered) root.setCursor(sliderRow.sectionName, -1, surface) }
    }
  }

  component BandRow: CursorSurface {
    id: band
    property int bandIndex: 0
    readonly property int bandValue: root.service ? root.service.equalizerBands[bandIndex] : 0
    readonly property bool cursorHere: root.cursorActive && root.focusSection === "eqBands" && root.selectedIndex === bandIndex

    hasCursor: cursorHere
    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(band)
    foreground: root.foreground
    outline: true
    height: bandSlider.implicitHeight + Style.spacing.controlGap

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      spacing: Style.spacing.controlGap
      Text {
        text: Model.bandLabels()[band.bandIndex]
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        Layout.preferredWidth: Style.space(72)
      }
      QuietSlider {
        id: bandSlider
        Layout.fillWidth: true
        minimum: -10
        maximum: 10
        value: band.bandValue
        onReleased: function(v) {
          var values = root.service.equalizerBands.slice()
          values[band.bandIndex] = v
          root.service.setEqualizerBands(values)
        }
      }
      Text {
        text: {
          var n = Math.round(bandSlider.dragging ? bandSlider.liveValue : band.bandValue)
          return (n > 0 ? "+" : "") + n
        }
        color: band.cursorHere ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        horizontalAlignment: Text.AlignRight
        Layout.preferredWidth: Style.space(26)
      }
    }
    HoverHandler { onHoveredChanged: if (hovered) root.setCursor("eqBands", band.bandIndex, band) }
  }

  component ToggleRow: Toggle {
    id: toggleRow
    property string sectionName: ""
    property string caption: ""

    width: parent ? parent.width : implicitWidth
    description: caption
    foreground: root.foreground
    accent: Color.accent
    fontFamily: root.fontFamily
    titleSize: Style.font.body
    descriptionSize: Style.font.bodySmall
    hasCursor: root.cursorActive && root.focusSection === sectionName
    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(toggleRow)
    onHovered: function(isHovered) { if (isHovered) root.setCursor(sectionName, 0, toggleRow) }
    onClicked: root.toggleSection(sectionName)
  }

  component DeviceRow: CursorSurface {
    id: row
    property var device: null
    property int rowIndex: 0
    readonly property bool rowSelected: root.cursorActive && root.focusSection === "devices" && root.selectedIndex === rowIndex
    readonly property bool isConnected: device && device.connected

    hasCursor: rowSelected
    current: isConnected
    foreground: root.foreground
    implicitHeight: rowContent.implicitHeight + Style.spacing.rowPaddingX
    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(row)

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onContainsMouseChanged: if (containsMouse) root.setCursor("devices", row.rowIndex, row)
      onClicked: root.toggleDevice(row.device)
    }

    Item {
      id: rowContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      implicitHeight: Math.max(deviceIcon.implicitHeight, info.implicitHeight, actionText.implicitHeight)

      Text {
        id: deviceIcon
        text: row.isConnected ? "󰂱" : "󰂯"
        color: row.isConnected ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.heading
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
      }
      Column {
        id: info
        spacing: Style.space(1)
        anchors.left: deviceIcon.right
        anchors.leftMargin: Style.space(10)
        anchors.right: actionText.left
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        Text {
          text: row.device ? row.device.name : ""
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
          width: parent.width
        }
        Text {
          visible: text !== ""
          text: row.device ? Model.deviceStatusText(row.device) : ""
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          width: parent.width
        }
      }
      Text {
        id: actionText
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        visible: row.rowSelected || rowMouse.containsMouse
        text: row.isConnected ? "Disconnect" : "Connect"
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }
  }
}
