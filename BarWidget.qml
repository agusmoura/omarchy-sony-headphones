import QtQuick
import Quickshell.Io
import qs.Ui
import "Model.js" as Model

BarWidget {
  id: root
  moduleName: "io.github.agusmoura.sony-headphones"

  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false
  readonly property bool hideWhenDisconnected: setting("hideWhenDisconnected", false) === true
  readonly property var mainBattery: sony.status.battery.main
  // Low battery paints the icon in the theme's urgent colour, like omarchy.power does.
  readonly property bool batteryLow: sony.connected && mainBattery.present
    && mainBattery.level >= 0 && mainBattery.level <= 20 && mainBattery.charging !== "yes"

  // Cycle NC -> Ambient -> Off -> NC, like the button on the headphones.
  function cycleNoise() {
    if (!sony.connected) return
    if (sony.noiseMode === Model.NOISE_ANC && sony.status.capabilities.ambientSound) sony.setNoiseMode(Model.NOISE_AMBIENT)
    else if (sony.noiseMode === Model.NOISE_AMBIENT) sony.setNoiseMode(Model.NOISE_OFF)
    else if (sony.status.capabilities.noiseCancelling) sony.setNoiseMode(Model.NOISE_ANC)
    else sony.setNoiseMode(Model.NOISE_AMBIENT)
  }
  function open() { if (panelLoader.item) panelLoader.item.open() }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function toggle() { if (panelLoader.item) panelLoader.item.toggle() }
  function closeForPopoutSwitch() { if (panelLoader.item) panelLoader.item.closeForPopoutSwitch() }
  function injectPanel() {
    if (!panelLoader.item) return
    panelLoader.item.bar = root.bar
    panelLoader.item.anchorItem = button
    panelLoader.item.hostWidget = root
    panelLoader.item.service = sony
  }

  visible: !hideWhenDisconnected || sony.connected || sony.status.phase !== Model.PHASE_IDLE
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight
  onBarChanged: injectPanel()

  Service {
    id: sony
    settings: root.settings
  }

  // omarchy-shell io.github.agusmoura.sony-headphones toggle|open|close|cycleNoise|noise anc
  IpcHandler {
    target: "io.github.agusmoura.sony-headphones"
    function toggle(): void { root.toggle() }
    function open(): void { root.open() }
    function close(): void { root.close() }
    function cycleNoise(): void { root.cycleNoise() }
    function noise(mode: string): void { if (sony.connected) sony.setNoiseMode(mode) }
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Model.HEADPHONES_ICON
    opacity: sony.connected ? 1.0 : 0.48
    active: root.batteryLow
    tooltipText: sony.connected
      ? Model.deviceTitle(sony.status) + " · " + Model.levelText(Model.bestBattery(sony.status))
        + " · " + Model.noiseLabel(sony.noiseMode)
        + (sony.noiseMode === Model.NOISE_AMBIENT ? " " + sony.ambientLevel : "")
        + " · " + Model.codecLabel(sony.status.device.codec)
      : "Sony headphones not connected"
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton) root.toggle()
      else if (buttonCode === Qt.RightButton) root.cycleNoise()
    }
  }
}
