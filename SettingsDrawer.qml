pragma ComponentBehavior: Bound

import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons

ColumnLayout {
  id: drawer

  required property color fg
  required property int panelWidth
  required property int panelHeight
  required property string posAnchor
  required property int fontSize
  required property real bgOpacity
  required property bool countdownEnabled
  required property bool mirrored
  required property bool showGuide
  required property bool hideInCapture
  required property string pluginVersion
  required property string pinnedMonitor
  required property string activeScreenName
  required property var sizePresets
  required property var placementPresets

  signal sizePresetSelected(string presetId)
  signal placementSelected(string anchorId)
  signal fontSizeDelta(int delta)
  signal cycleOpacityRequested()
  signal toggleCountdownRequested()
  signal toggleMirroredRequested()
  signal toggleGuideRequested()
  signal togglePrivateRequested()
  signal monitorSelected(string monitorName)

  spacing: 4

  RowLayout {
    Layout.fillWidth: true
    spacing: 4

    Text {
      textFormat: Text.PlainText
      text: "Size"
      color: Qt.rgba(drawer.fg.r, drawer.fg.g, drawer.fg.b, 0.55)
      font.family: Commons.Style.font.family
      font.pixelSize: 10
      Layout.preferredWidth: 26
    }

    Repeater {
      model: drawer.sizePresets
      delegate: ControlButton {
        id: sizeBtn
        required property var modelData
        buttonWidth: 24
        label: sizeBtn.modelData.id
        active: drawer.panelWidth === sizeBtn.modelData.w && drawer.panelHeight === sizeBtn.modelData.h
        onClicked: drawer.sizePresetSelected(sizeBtn.modelData.id)
      }
    }

    Item { Layout.preferredWidth: 6 }

    Text {
      textFormat: Text.PlainText
      text: "Place"
      color: Qt.rgba(drawer.fg.r, drawer.fg.g, drawer.fg.b, 0.55)
      font.family: Commons.Style.font.family
      font.pixelSize: 10
      Layout.preferredWidth: 28
    }

    Repeater {
      model: drawer.placementPresets
      delegate: ControlButton {
        id: placeBtn
        required property var modelData
        buttonWidth: 24
        label: placeBtn.modelData.label
        active: drawer.posAnchor === placeBtn.modelData.id
        onClicked: drawer.placementSelected(placeBtn.modelData.id)
      }
    }

    Item { Layout.fillWidth: true }
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: 4

    Text {
      textFormat: Text.PlainText
      text: "Text"
      color: Qt.rgba(drawer.fg.r, drawer.fg.g, drawer.fg.b, 0.55)
      font.family: Commons.Style.font.family
      font.pixelSize: 10
      Layout.preferredWidth: 26
    }

    ControlButton { buttonWidth: 26; label: "A-"; onClicked: drawer.fontSizeDelta(-2) }
    Text {
      textFormat: Text.PlainText
      text: drawer.fontSize + "px"
      color: Qt.rgba(drawer.fg.r, drawer.fg.g, drawer.fg.b, 0.75)
      font.family: Commons.Style.font.family
      font.pixelSize: 10
      horizontalAlignment: Text.AlignHCenter
      Layout.preferredWidth: 28
    }
    ControlButton { buttonWidth: 26; label: "A+"; onClicked: drawer.fontSizeDelta(2) }

    Item { Layout.preferredWidth: 6 }

    Text {
      textFormat: Text.PlainText
      text: "Bg"
      color: Qt.rgba(drawer.fg.r, drawer.fg.g, drawer.fg.b, 0.55)
      font.family: Commons.Style.font.family
      font.pixelSize: 10
    }
    ControlButton { buttonWidth: 36; label: Math.round(drawer.bgOpacity * 100) + "%"; onClicked: drawer.cycleOpacityRequested() }

    Item { Layout.preferredWidth: 6 }

    ControlButton {
      buttonWidth: 34
      label: "3s"
      active: drawer.countdownEnabled
      onClicked: drawer.toggleCountdownRequested()
    }

    ControlButton {
      buttonWidth: 44
      label: "Mirror"
      active: drawer.mirrored
      onClicked: drawer.toggleMirroredRequested()
    }

    ControlButton {
      buttonWidth: 40
      label: "Guide"
      active: drawer.showGuide
      onClicked: drawer.toggleGuideRequested()
    }

    ControlButton {
      buttonWidth: 46
      label: "Private"
      active: drawer.hideInCapture
      onClicked: drawer.togglePrivateRequested()
    }

    Item { Layout.fillWidth: true }

    Text {
      textFormat: Text.PlainText
      text: "v" + drawer.pluginVersion
      color: Qt.rgba(drawer.fg.r, drawer.fg.g, drawer.fg.b, 0.4)
      font.family: Commons.Style.font.family
      font.pixelSize: 10
    }
  }

  RowLayout {
    visible: Quickshell.screens.length > 1
    Layout.fillWidth: true
    spacing: 4

    Text {
      textFormat: Text.PlainText
      text: "Disp"
      color: Qt.rgba(drawer.fg.r, drawer.fg.g, drawer.fg.b, 0.55)
      font.family: Commons.Style.font.family
      font.pixelSize: 10
      Layout.preferredWidth: 26
    }

    ControlButton {
      buttonWidth: 36
      label: "Auto"
      active: drawer.pinnedMonitor === ""
      onClicked: drawer.monitorSelected("auto")
    }

    Repeater {
      model: Quickshell.screens
      delegate: ControlButton {
        id: screenBtn
        required property var modelData
        readonly property string screenName: String(screenBtn.modelData.name || "")
        buttonWidth: Math.min(84, Math.max(42, screenName.length * 7 + 14))
        label: screenName
        active: drawer.pinnedMonitor === screenName || (drawer.pinnedMonitor === "" && drawer.activeScreenName === screenName)
        onClicked: drawer.monitorSelected(screenName)
      }
    }

    Item { Layout.fillWidth: true }
  }
}
