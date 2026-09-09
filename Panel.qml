pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Ui
import "Model.js" as Model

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
  readonly property var batteryRows: service ? Model.batteryRows(service.status) : []
  readonly property var eqPresets: service ? service.status.equalizer.availablePresets : []
  property bool showAllDevices: false
  property bool showMore: false
  readonly property var knownDevices: service ? Model.knownDevices(service.status) : []
  readonly property var deviceRows: service
    ? Model.connectedDevices(service.status).concat(showAllDevices ? knownDevices : []) : []
  property bool cursorActive: false
  property string focusSection: "noise"
  property int selectedIndex: 0
  property bool powerOffArmed: false

  // ---- section catalogue --------------------------------------------------
  function buttonActions(section) {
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
    if (section === "powerOff") return [{ key: "off", label: powerOffArmed ? "Confirm power off" : "Power off", glyph: "⏻", selected: powerOffArmed }]
    if (section === "moreSettings") return [{ key: "toggle", glyph: showMore ? "" : "",
      label: showMore ? "Hide headphone settings" : "Headphone settings", selected: false }]
    if (section === "moreDevices") return [{ key: "toggle", glyph: showAllDevices ? "" : "",
      label: showAllDevices ? "Hide paired devices" : "Show " + knownDevices.length + " paired device" + (knownDevices.length === 1 ? "" : "s"), selected: false }]
    return []
  }

  readonly property var noiseActions: buttonActions("noise")
  readonly property var stcSensActions: buttonActions("stcSens")
  readonly property var stcTimeActions: buttonActions("stcTime")
  readonly property var eqPresetActions: buttonActions("eqPreset")
  readonly property var connectionActions: buttonActions("connection")
  readonly property var autoOffActions: buttonActions("autoOff")
  readonly property var ncButtonActions: buttonActions("ncButton")
  readonly property var powerOffActions: buttonActions("powerOff")
  readonly property var moreDevicesActions: buttonActions("moreDevices")
  readonly property var moreSettingsActions: buttonActions("moreSettings")

  readonly property bool showAmbient: live && caps.ambientSound
  readonly property bool showSpeak: live && caps.speakToChat
  readonly property bool showSpeakConfig: showSpeak && service.speakToChat
  readonly property bool showEq: live && eqPresets.length > 0
  readonly property bool showBands: showEq && Model.isCustomPreset(service.equalizerPreset)
  readonly property bool showDsee: live && caps.dsee
  readonly property bool showVolume: live && caps.playbackVolume
  readonly property bool showConnection: live && caps.connectionMode
  readonly property bool showMultipoint: live && caps.multipointToggle
  readonly property bool showDevices: live && caps.pairedDeviceManagement && deviceRows.length > 0
  readonly property bool showMoreDevices: live && caps.pairedDeviceManagement && knownDevices.length > 0
  readonly property bool hasMore: live && (caps.autoPowerOff || caps.autoPause || caps.touchSensor
    || caps.voiceGuidance || caps.noiseControlButton || caps.shutdown)
  readonly property bool showAutoOff: showMore && caps.autoPowerOff && autoOffActions.length > 0
  readonly property bool showPause: showMore && caps.autoPause && service.status.behaviour.pauseWhenRemoved !== null
  readonly property bool showTouch: showMore && caps.touchSensor
  readonly property bool showVoice: showMore && caps.voiceGuidance && service.status.behaviour.voiceGuidance !== null
  readonly property bool showNcButton: showMore && caps.noiseControlButton
  readonly property bool showPowerOff: showMore && caps.shutdown

  readonly property var visibleSections: {
    var s = []
    if (noiseActions.length > 0) s.push("noise")
    if (showAmbient) { s.push("ambient"); s.push("focus") }
    if (showSpeak) s.push("speak")
    if (showSpeakConfig) { s.push("stcSens"); s.push("stcTime") }
    if (showEq) s.push("eqPreset")
    if (showBands) s.push("eqBands")
    if (showDsee) s.push("dsee")
    if (showVolume) s.push("volume")
    if (showConnection) s.push("connection")
    if (showMultipoint) s.push("multipoint")
    if (showDevices) s.push("devices")
    if (showMoreDevices) s.push("moreDevices")
    if (hasMore) s.push("moreSettings")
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
    return "buttons"
  }

  function sectionCount(section) {
    var kind = sectionKind(section)
    if (kind === "slider") return 0
    if (kind === "toggle") return 1
    if (kind === "bands") return 6
    if (kind === "list") return deviceRows.length
    return buttonActions(section).length
  }

  function open() { root.controller.show() }
  function close() { root.controller.hide() }
  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.hostWidget || root, direction)
    return false
  }

  // ---- cursor ----------------------------------------------------------
  function firstIndexForSection(section) { return sectionKind(section) === "slider" ? -1 : 0 }

  function clampCursor() {
    if (visibleSections.length === 0) { cursorActive = false; return }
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
    if (visibleSections.length === 0) return
    if (!cursorActive) { cursorActive = true; clampCursor(); return }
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
    if (!cursorActive) { moveCursorVertical(1); return }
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
    if (sectionKind(focusSection) === "buttons" && count > 0)
      selectedIndex = Math.max(0, Math.min(count - 1, selectedIndex + delta))
  }

  function activateAction(section, key) {
    if (!live) return
    var s = service
    if (section === "noise") s.setNoiseMode(key)
    else if (section === "stcSens") s.setSpeakToChatSensitivity(key)
    else if (section === "stcTime") s.setSpeakToChatTimeout(key)
    else if (section === "eqPreset") s.setEqualizerPreset(key)
    else if (section === "connection") s.setConnectionPriority(key)
    else if (section === "autoOff") s.setAutoPowerOff(key)
    else if (section === "ncButton") s.setNcButton(key)
    else if (section === "moreDevices") showAllDevices = !showAllDevices
    else if (section === "moreSettings") showMore = !showMore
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
    if (!cursorActive || !live) return
    var kind = sectionKind(focusSection)
    if (kind === "buttons") {
      var actions = buttonActions(focusSection)
      if (selectedIndex >= 0 && selectedIndex < actions.length) activateAction(focusSection, actions[selectedIndex].key)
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
    showAllDevices = false
    showMore = false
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
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(content.implicitHeight, Style.space(640))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        if (!root.live) return
        if (dy !== 0) root.moveCursorVertical(dy)
        else if (dx !== 0) root.moveCursorHorizontal(dx)
      }
      onActivateRequested: root.activateCursor()
      onTextKey: function(text) {
        if (!root.live) return
        var key = String(text).toLowerCase()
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

          PanelHero {
            width: parent.width
            title: root.service ? Model.deviceTitle(root.service.status) : "Sony Headphones"
            meta: {
              if (!root.service) return "Service unavailable"
              var status = Model.phaseLabel(root.service.status.phase)
              if (root.service.status.connected) {
                var detail = Model.codecLabel(root.service.status.device.codec)
                if (root.service.status.device.firmware !== "") detail += " · firmware " + root.service.status.device.firmware
                status += " · " + detail
              }
              return status
            }
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconComponent: Component {
              Text {
                text: Model.HEADPHONES_ICON
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
              }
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

          // ---- battery -----------------------------------------------------
          SectionTitle { visible: root.batteryRows.length > 0; text: "BATTERY" }
          Repeater {
            model: root.batteryRows
            BatteryRow {
              required property var modelData
              width: content.width
              label: modelData.label
              battery: modelData.value
            }
          }

          // ---- sound control -----------------------------------------------
          SectionTitle { visible: root.noiseActions.length > 0; text: "SOUND CONTROL" }
          CenteredButtonGroup {
            visible: root.noiseActions.length > 0
            width: parent.width
            sectionName: "noise"
            actions: root.noiseActions
            maximumColumns: 3
          }
          LabeledSlider {
            visible: root.showAmbient
            width: parent.width
            sectionName: "ambient"
            label: "Ambient level"
            minimum: 0
            maximum: 20
            value: root.service ? root.service.ambientLevel : 0
            onCommitted: function(v) { root.service.setAmbientLevel(v) }
          }
          ToggleRow {
            visible: root.showAmbient
            sectionName: "focus"
            label: "Focus on voice"
            caption: "Prioritize voices in ambient mode"
            checked: root.service && root.service.focusOnVoice
          }
          ToggleRow {
            visible: root.showSpeak
            sectionName: "speak"
            label: "Speak-to-Chat"
            caption: "Pause audio and let sound in when you talk"
            checked: root.service && root.service.speakToChat
          }
          SubLabel { visible: root.showSpeakConfig; text: "Voice detection sensitivity" }
          CenteredButtonGroup {
            visible: root.showSpeakConfig
            width: parent.width
            sectionName: "stcSens"
            actions: root.stcSensActions
            maximumColumns: 3
          }
          SubLabel { visible: root.showSpeakConfig; text: "Resume after silence" }
          CenteredButtonGroup {
            visible: root.showSpeakConfig
            width: parent.width
            sectionName: "stcTime"
            actions: root.stcTimeActions
            maximumColumns: 4
          }

          // ---- sound -------------------------------------------------------
          SectionTitle { visible: root.showEq || root.showDsee; text: "SOUND" }
          CenteredButtonGroup {
            visible: root.showEq
            width: parent.width
            sectionName: "eqPreset"
            actions: root.eqPresetActions
            maximumColumns: 3
            compact: true
          }
          Column {
            visible: root.showBands
            width: parent.width
            spacing: Style.spacing.labelGap
            Repeater {
              model: root.showBands ? 6 : 0
              BandRow {
                required property int index
                width: content.width
                bandIndex: index
              }
            }
          }
          ToggleRow {
            visible: root.showDsee
            sectionName: "dsee"
            label: "DSEE"
            caption: root.service ? "Upscale compressed audio · " + root.service.status.equalizer.dseeType.toUpperCase().replace("_", " ") : ""
            checked: root.service && root.service.dseeEnabled
          }

          // ---- volume ------------------------------------------------------
          SectionTitle { visible: root.showVolume; text: "VOLUME" }
          LabeledSlider {
            visible: root.showVolume
            width: parent.width
            sectionName: "volume"
            label: "Headphone volume"
            minimum: 0
            maximum: 100
            suffix: "%"
            value: root.service ? root.service.volume : 0
            onCommitted: function(v) { root.service.setVolume(v) }
          }

          // ---- connection --------------------------------------------------
          SectionTitle { visible: root.showConnection || root.showMultipoint || root.showDevices; text: "CONNECTION" }
          CenteredButtonGroup {
            visible: root.showConnection
            width: parent.width
            sectionName: "connection"
            actions: root.connectionActions
            maximumColumns: 2
          }
          ToggleRow {
            visible: root.showMultipoint
            sectionName: "multipoint"
            label: "Connect to two devices"
            caption: root.service && root.service.multipoint ? "Multipoint on · LDAC limited to one device" : "Multipoint off"
            checked: root.service && root.service.multipoint
          }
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
          CenteredButtonGroup {
            visible: root.showMoreDevices
            width: parent.width
            sectionName: "moreDevices"
            actions: root.moreDevicesActions
            maximumColumns: 1
            compact: true
          }

          // ---- headphones behaviour ----------------------------------------
          SectionTitle { visible: root.hasMore; text: "HEADPHONES" }
          CenteredButtonGroup {
            visible: root.hasMore
            width: parent.width
            sectionName: "moreSettings"
            actions: root.moreSettingsActions
            maximumColumns: 1
            compact: true
          }
          SubLabel { visible: root.showAutoOff; text: "Automatic power off" }
          CenteredButtonGroup {
            visible: root.showAutoOff
            width: parent.width
            sectionName: "autoOff"
            actions: root.autoOffActions
            maximumColumns: 3
          }
          ToggleRow {
            visible: root.showPause
            sectionName: "pause"
            label: "Pause when taken off"
            caption: "Wearing detection controls playback"
            checked: root.service && root.service.pauseWhenRemoved
          }
          ToggleRow {
            visible: root.showTouch
            sectionName: "touch"
            label: "Touch sensor panel"
            caption: "Gestures on the right ear cup"
            checked: root.service && root.service.touchSensor
          }
          ToggleRow {
            visible: root.showVoice
            sectionName: "voice"
            label: "Voice guidance"
            caption: "Spoken notifications in the headphones"
            checked: root.service && root.service.voiceGuidance
          }
          SubLabel { visible: root.showNcButton; text: "NC/AMB button cycles" }
          CenteredButtonGroup {
            visible: root.showNcButton
            width: parent.width
            sectionName: "ncButton"
            actions: root.ncButtonActions
            maximumColumns: 2
            compact: true
          }
          CenteredButtonGroup {
            visible: root.showPowerOff
            width: parent.width
            sectionName: "powerOff"
            actions: root.powerOffActions
            maximumColumns: 1
          }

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
  component SectionTitle: PanelSectionHeader {
    foreground: root.foreground
    fontFamily: root.fontFamily
  }

  component SubLabel: Text {
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  component ActionButton: Button {
    id: action
    property string glyph: ""
    property string label: ""
    property bool compact: false
    signal triggered()

    text: label
    iconText: action.glyph
    bordered: true
    foreground: root.foreground
    accent: Color.accent
    fontFamily: root.fontFamily
    fontSize: compact ? Style.font.caption : Style.font.bodySmall
    iconSize: Style.font.icon
    horizontalPadding: compact ? Style.spacing.sm : Style.spacing.controlPaddingX
    onClicked: action.triggered()
  }

  component CenteredButtonGroup: Item {
    id: buttonGroup
    property string sectionName: ""
    property var actions: []
    property int maximumColumns: 3
    property bool compact: false
    readonly property int columnCount: width < Style.space(290)
      ? 1
      : Math.max(1, Math.min(maximumColumns, actions.length))
    readonly property int rowCount: actions.length > 0 ? Math.ceil(actions.length / columnCount) : 0

    implicitHeight: rows.implicitHeight

    Column {
      id: rows
      width: parent.width
      spacing: Style.spacing.md

      Repeater {
        model: buttonGroup.rowCount

        Item {
          id: rowSlot
          required property int index
          width: rows.width
          implicitHeight: buttonRow.implicitHeight

          RowLayout {
            id: buttonRow
            width: parent.width
            spacing: Style.spacing.md

            Item { Layout.fillWidth: true }

            Repeater {
              model: buttonGroup.actions.slice(
                rowSlot.index * buttonGroup.columnCount,
                Math.min(buttonGroup.actions.length, (rowSlot.index + 1) * buttonGroup.columnCount))

              ActionButton {
                id: groupedButton
                required property var modelData
                required property int index
                readonly property int actionIndex: rowSlot.index * buttonGroup.columnCount + index

                glyph: String(modelData.glyph || "")
                label: modelData.label || ""
                compact: buttonGroup.compact
                selected: modelData.selected === true
                hasCursor: root.cursorActive && root.focusSection === buttonGroup.sectionName
                  && root.selectedIndex === actionIndex
                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(groupedButton)
                onHovered: function(isHovered) {
                  if (isHovered) root.setCursor(buttonGroup.sectionName, actionIndex, groupedButton)
                }
                onTriggered: root.activateAction(buttonGroup.sectionName, modelData.key)
              }
            }

            Item { Layout.fillWidth: true }
          }
        }
      }
    }
  }

  component LabeledSlider: Column {
    id: sliderBlock
    property string sectionName: ""
    property int sectionIndex: -1
    property string label: ""
    property string suffix: ""
    property bool signed: false
    property real minimum: 0
    property real maximum: 1
    property real value: 0
    signal committed(int value)

    readonly property bool cursorHere: root.cursorActive && root.focusSection === sectionName
      && (sectionIndex < 0 || root.selectedIndex === sectionIndex)

    spacing: Style.spacing.labelGap

    function display(v) {
      var n = Math.round(v)
      return (signed && n > 0 ? "+" : "") + n + suffix
    }

    RowLayout {
      width: parent.width
      Text { text: sliderBlock.label; color: root.foreground; font.family: root.fontFamily; font.pixelSize: Style.font.body }
      Item { Layout.fillWidth: true }
      Text {
        text: sliderBlock.display(slider.dragging ? slider.liveValue : sliderBlock.value)
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }

    CursorSurface {
      id: surface
      width: parent.width
      height: slider.implicitHeight + Style.spacing.controlGap
      hasCursor: sliderBlock.cursorHere
      onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(surface)
      foreground: root.foreground
      outline: true

      PanelSlider {
        id: slider
        property real releaseValue: 0
        bar: root.bar
        anchors.fill: parent
        anchors.leftMargin: Style.space(6)
        anchors.rightMargin: Style.space(6)
        minimum: sliderBlock.minimum
        maximum: sliderBlock.maximum
        step: 1
        integer: true
        onMoved: function(v) { releaseValue = v }
        onReleased: function() { sliderBlock.committed(Math.round(releaseValue)) }
        Binding {
          target: slider
          property: "value"
          value: sliderBlock.value
          when: !slider.dragging
        }
      }
      HoverHandler {
        onHoveredChanged: if (hovered) root.setCursor(sliderBlock.sectionName, sliderBlock.sectionIndex, surface)
      }
    }
  }

  // Compact equalizer band: label | slider | value on one line.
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
        Layout.preferredWidth: Style.space(78)
      }
      PanelSlider {
        id: bandSlider
        property real releaseValue: 0
        bar: root.bar
        Layout.fillWidth: true
        minimum: -10
        maximum: 10
        step: 1
        integer: true
        onMoved: function(v) { releaseValue = v }
        onReleased: function() {
          var values = root.service.equalizerBands.slice()
          values[band.bandIndex] = Math.round(releaseValue)
          root.service.setEqualizerBands(values)
        }
        Binding {
          target: bandSlider
          property: "value"
          value: band.bandValue
          when: !bandSlider.dragging
        }
      }
      Text {
        text: {
          var n = Math.round(bandSlider.dragging ? bandSlider.liveValue : band.bandValue)
          return (n > 0 ? "+" : "") + n
        }
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        horizontalAlignment: Text.AlignRight
        Layout.preferredWidth: Style.space(28)
      }
    }
    HoverHandler {
      onHoveredChanged: if (hovered) root.setCursor("eqBands", band.bandIndex, band)
    }
  }

  component BatteryRow: RowLayout {
    id: batteryRow
    property string label: ""
    property var battery: Model.defaultBattery()

    spacing: Style.spacing.controlGap
    Text {
      text: batteryRow.label
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      Layout.preferredWidth: Style.space(78)
    }
    Rectangle {
      Layout.fillWidth: true
      Layout.alignment: Qt.AlignVCenter
      implicitHeight: Style.space(6)
      radius: height / 2
      color: Style.normalFillFor(root.foreground, Color.accent)
      Rectangle {
        width: parent.width * (batteryRow.battery.level === Model.UNKNOWN_LEVEL ? 0 : batteryRow.battery.level / 100)
        height: parent.height
        radius: parent.radius
        color: batteryRow.battery.level >= 0 && batteryRow.battery.level <= 20
          && batteryRow.battery.charging !== "yes" ? root.urgent : root.foreground
      }
    }
    Text {
      text: Model.levelText(batteryRow.battery.level)
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      horizontalAlignment: Text.AlignRight
      Layout.preferredWidth: Style.space(38)
    }
    Text {
      visible: Model.chargingLabel(batteryRow.battery.charging) !== ""
      text: Model.chargingLabel(batteryRow.battery.charging)
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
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
    onHovered: function(isHovered) {
      if (isHovered) root.setCursor(sectionName, 0, toggleRow)
    }
    onClicked: root.toggleSection(sectionName)
  }

  component DeviceRow: CursorSurface {
    id: row
    property var device: null
    property int rowIndex: 0
    readonly property bool rowSelected: root.cursorActive && root.focusSection === "devices" && root.selectedIndex === rowIndex

    hasCursor: rowSelected
    current: device && device.connected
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

    PanelToolTip {
      visible: rowMouse.containsMouse
      text: row.device && row.device.connected ? "Disconnect" : "Connect"
      fontFamily: root.fontFamily
    }

    Item {
      id: rowContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      implicitHeight: Math.max(deviceIcon.implicitHeight, info.implicitHeight)

      Text {
        id: deviceIcon
        text: row.device && row.device.connected ? "󰂱" : "󰂯"
        color: row.device && row.device.connected ? root.foreground : root.dim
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
        anchors.right: parent.right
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
    }
  }
}
