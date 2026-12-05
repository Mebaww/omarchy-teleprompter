pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Wayland
import QtQuick
import "TeleprompterUtils.js" as Utils

PanelWindow {
  id: dragWindow

  required property bool panelVisible
  required property bool dragLayerReady
  required property var activeScreen
  required property bool editing
  required property bool settingsOpen
  required property int cardX
  required property int cardY
  required property int cardW
  required property int cardH
  required property real dragStripWidth
  required property string posAnchor
  required property real posRelX
  required property real posRelY
  required property int edgePad
  required property int minPanelWidth
  required property int maxPanelWidth
  required property int minPanelHeight
  required property int maxPanelHeight

  readonly property alias mode: stageInput.mode
  readonly property alias hoveredResize: stageInput.hoveredResize
  readonly property alias stageWidth: dragStage.width
  readonly property alias stageHeight: dragStage.height

  signal dragStarted(int x, int y, real relX, real relY)
  signal dragMoved(int x, int y, real relX, real relY)
  signal resized(int w, int h)
  signal interactionEnded()

  visible: dragWindow.panelVisible && dragWindow.dragLayerReady
  screen: dragWindow.activeScreen

  onVisibleChanged: {
    if (!visible) stageInput.mode = ""
  }

  WlrLayershell.namespace: "omarchy-teleprompter-drag"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  exclusionMode: ExclusionMode.Ignore
  color: "transparent"

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  mask: stageInput.pressed && stageInput.mode !== "" ? null : idleInputMask

  Region {
    id: idleInputMask
    item: dragWindow.panelVisible ? dragZoneProxy : null
    Region { item: dragWindow.panelVisible && !dragWindow.editing && !dragWindow.settingsOpen ? resizeZoneProxy : null }
  }

  Item {
    id: dragStage
    anchors.fill: parent

    Item {
      id: dragZoneProxy
      x: dragWindow.cardX
      y: dragWindow.cardY
      width: Math.max(40, dragWindow.dragStripWidth)
      height: 42
    }

    Item {
      id: resizeZoneProxy
      x: dragWindow.cardX + dragWindow.cardW - 20
      y: dragWindow.cardY + dragWindow.cardH - 20
      width: 20
      height: 20
    }

    MouseArea {
      id: stageInput
      anchors.fill: parent
      hoverEnabled: true
      preventStealing: true

      property string mode: ""
      property point startCursor: Qt.point(0, 0)
      property point startCardPos: Qt.point(0, 0)
      property size startCardSize: Qt.size(0, 0)

      readonly property bool hoveredResize: containsMouse && inResizeZone(mouseX, mouseY)
      readonly property bool hoveredDrag: containsMouse && inDragZone(mouseX, mouseY)

      function inResizeZone(mx, my) {
        if (dragWindow.editing || dragWindow.settingsOpen) return false
        return mx >= resizeZoneProxy.x && mx <= resizeZoneProxy.x + resizeZoneProxy.width
          && my >= resizeZoneProxy.y && my <= resizeZoneProxy.y + resizeZoneProxy.height
      }

      function inDragZone(mx, my) {
        return mx >= dragZoneProxy.x && mx <= dragZoneProxy.x + dragZoneProxy.width
          && my >= dragZoneProxy.y && my <= dragZoneProxy.y + dragZoneProxy.height
      }

      cursorShape: {
        if (mode === "drag") return Qt.ClosedHandCursor
        if (mode === "resize" || hoveredResize) return Qt.SizeFDiagCursor
        if (hoveredDrag) return Qt.SizeAllCursor
        return Qt.ArrowCursor
      }

      onPressed: function(mouse) {
        if (mouse.button !== Qt.LeftButton) {
          mode = ""
          mouse.accepted = false
          return
        }
        if (inResizeZone(mouse.x, mouse.y)) {
          mode = "resize"
          startCursor = Qt.point(mouse.x, mouse.y)
          startCardSize = Qt.size(dragWindow.cardW, dragWindow.cardH)
        } else if (inDragZone(mouse.x, mouse.y)) {
          mode = "drag"
          startCursor = Qt.point(mouse.x, mouse.y)
          startCardPos = Qt.point(dragWindow.cardX, dragWindow.cardY)
          const maxX = Math.max(1, dragStage.width - dragWindow.cardW)
          const maxY = Math.max(1, dragStage.height - dragWindow.cardH)
          dragWindow.dragStarted(
            dragWindow.cardX,
            dragWindow.cardY,
            Utils.clamp(dragWindow.cardX / maxX, 0, 1),
            Utils.clamp(dragWindow.cardY / maxY, 0, 1)
          )
        } else {
          mode = ""
          mouse.accepted = false
        }
      }

      onPositionChanged: function(mouse) {
        if (!pressed || mode === "") return
        if (mode === "drag") {
          const maxX = Math.max(0, dragStage.width - dragWindow.cardW)
          const maxY = Math.max(0, dragStage.height - dragWindow.cardH)
          const nextX = Utils.clamp(Math.round(startCardPos.x + (mouse.x - startCursor.x)), 0, maxX)
          const nextY = Utils.clamp(Math.round(startCardPos.y + (mouse.y - startCursor.y)), 0, maxY)
          dragWindow.dragMoved(nextX, nextY, maxX > 0 ? (nextX / maxX) : 0.5, maxY > 0 ? (nextY / maxY) : 0)
        } else if (mode === "resize") {
          const leftAnchored = dragWindow.posAnchor === "top-left" || dragWindow.posAnchor === "bottom-left"
            || (dragWindow.posAnchor === "custom" && dragWindow.posRelX === 0)
          const topAnchored = dragWindow.posAnchor === "top-left" || dragWindow.posAnchor === "top-center" || dragWindow.posAnchor === "top-right"
            || (dragWindow.posAnchor === "custom" && dragWindow.posRelY === 0)
          const screenMaxW = Math.max(240, leftAnchored ? (dragStage.width - dragWindow.cardX) : (dragStage.width - dragWindow.edgePad * 2))
          const screenMaxH = Math.max(110, topAnchored ? (dragStage.height - dragWindow.cardY) : (dragStage.height - dragWindow.edgePad * 2))
          const nextW = Utils.clamp(Math.round(startCardSize.width + (mouse.x - startCursor.x)), Math.min(dragWindow.minPanelWidth, screenMaxW), Math.min(dragWindow.maxPanelWidth, screenMaxW))
          const nextH = Utils.clamp(Math.round(startCardSize.height + (mouse.y - startCursor.y)), Math.min(dragWindow.minPanelHeight, screenMaxH), Math.min(dragWindow.maxPanelHeight, screenMaxH))
          dragWindow.resized(nextW, nextH)
        }
      }

      onReleased: {
        if (mode !== "") dragWindow.interactionEnded()
        mode = ""
      }
      onCanceled: {
        if (mode !== "") dragWindow.interactionEnded()
        mode = ""
      }
    }
  }
}
