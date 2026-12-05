pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs.Commons as Commons
import "TeleprompterUtils.js" as Utils

Item {
  id: editorRoot

  required property color fg
  required property color borderCol
  required property int maxScriptBytes
  required property string scriptSaveError
  required property bool scriptSaveBlocked
  required property bool scriptSaveNeedsConfirm
  required property bool scriptLoaded
  required property int editorScriptRevision
  required property int scriptRevision
  required property bool overwriteScriptConfirmed
  required property bool scriptWritePending

  property alias text: scriptEditor.text

  signal cancelRequested()
  signal saveRequested(string text)
  signal overwriteConfirmInvalidated()

  function focusEditor() {
    scriptEditor.forceActiveFocus()
  }

  function clearEditor() {
    scriptEditor.text = ""
    scriptEditor.forceActiveFocus()
  }

  Rectangle {
    id: editorWarning
    visible: editorRoot.visible && (editorRoot.scriptSaveError !== "" || editorRoot.scriptSaveBlocked || editorRoot.scriptSaveNeedsConfirm)
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.topMargin: 6
    anchors.leftMargin: 12
    anchors.rightMargin: 12
    height: visible ? Math.max(40, warningText.contentHeight + 14) : 0
    radius: 6
    color: Qt.rgba(0.95, 0.65, 0.2, 0.18)
    border.width: 1
    border.color: Qt.rgba(0.95, 0.65, 0.2, 0.45)

    Text {
      id: warningText
      anchors.fill: parent
      anchors.margins: 7
      verticalAlignment: Text.AlignVCenter
      wrapMode: Text.WordWrap
      textFormat: Text.PlainText
      text: editorRoot.scriptSaveError !== ""
        ? editorRoot.scriptSaveError
        : (editorRoot.scriptSaveBlocked
            ? "Waiting for the script to finish loading. Save will be available when the read completes."
            : (!editorRoot.scriptLoaded
                ? (editorRoot.overwriteScriptConfirmed
                    ? "Press Save again to overwrite the unreadable script file."
                    : "The current script could not be read. Saving will ask for confirmation.")
                : (editorRoot.editorScriptRevision !== editorRoot.scriptRevision
                    ? (editorRoot.overwriteScriptConfirmed
                        ? "Press Save again to overwrite the script that changed on disk."
                        : "The script changed on disk since you opened the editor. Saving will ask for confirmation.")
                    : (editorRoot.overwriteScriptConfirmed
                        ? "Press Save again to overwrite the original file and discard its unseen remainder."
                        : "This file is larger than " + Math.round(editorRoot.maxScriptBytes / 1024)
                          + " KiB. Only the first part is shown; saving replaces the original."))))
      color: editorRoot.fg
      font.family: Commons.Style.font.family
      font.pixelSize: 10
    }
  }

  ScrollView {
    anchors.top: editorWarning.visible ? editorWarning.bottom : parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.margins: 12
    anchors.bottomMargin: 16
    anchors.topMargin: 6
    clip: true

    TextArea {
      id: scriptEditor
      color: editorRoot.fg
      font.family: Commons.Style.font.family
      font.pixelSize: 14
      wrapMode: TextEdit.Wrap
      padding: 10
      selectByMouse: true
      onTextChanged: {
        if (Utils.utf8ByteLength(text) > editorRoot.maxScriptBytes) {
          const capped = Utils.truncateToUtf8Bytes(text, editorRoot.maxScriptBytes)
          const pos = Math.min(cursorPosition, capped.length)
          text = capped
          cursorPosition = pos
        }
        if (editorRoot.overwriteScriptConfirmed) editorRoot.overwriteConfirmInvalidated()
      }
      background: Rectangle {
        color: Qt.rgba(editorRoot.fg.r, editorRoot.fg.g, editorRoot.fg.b, 0.06)
        border.width: 1
        border.color: Qt.rgba(editorRoot.borderCol.r, editorRoot.borderCol.g, editorRoot.borderCol.b, 0.35)
        radius: 8
      }
      Keys.onEscapePressed: if (!editorRoot.scriptWritePending) editorRoot.cancelRequested()
      Keys.onPressed: function(event) {
        if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_S || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
          event.accepted = true
          if (event.isAutoRepeat) return
          editorRoot.saveRequested(scriptEditor.text)
        }
      }
    }
  }
}
