pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons

Rectangle {
  id: btn

  property string label: ""
  property bool active: false
  property int buttonWidth: 44
  property int fontSize: 11
  readonly property color fgColor: Commons.Color.menu.text
  readonly property color accentColor: Commons.Color.accent !== undefined ? Commons.Color.accent : "#89b4fa"

  signal clicked()

  Layout.preferredWidth: buttonWidth
  Layout.preferredHeight: 24
  radius: 6
  opacity: btn.enabled ? 1.0 : 0.55
  color: {
    if (btnArea.pressed) {
      return Qt.rgba(btn.fgColor.r, btn.fgColor.g, btn.fgColor.b, 0.22)
    }
    if (btn.active) {
      return Qt.rgba(btn.accentColor.r, btn.accentColor.g, btn.accentColor.b, btnArea.containsMouse ? 0.36 : 0.28)
    }
    return Qt.rgba(btn.fgColor.r, btn.fgColor.g, btn.fgColor.b, btnArea.containsMouse ? 0.16 : 0.10)
  }

  Behavior on color {
    ColorAnimation { duration: Commons.Style.duration(120) }
  }

  Text {
    anchors.centerIn: parent
    width: Math.min(implicitWidth, parent.width - 6)
    horizontalAlignment: Text.AlignHCenter
    elide: Text.ElideRight
    textFormat: Text.PlainText
    text: btn.label
    color: btn.fgColor
    font.family: Commons.Style.font.family
    font.pixelSize: btn.fontSize
    font.weight: Font.Medium
  }

  MouseArea {
    id: btnArea
    anchors.fill: parent
    enabled: btn.enabled
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: btn.clicked()
  }
}
