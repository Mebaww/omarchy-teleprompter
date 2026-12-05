pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import "TeleprompterUtils.js" as Utils

Item {
  id: root

  property var shell: null
  property var manifest: null
  readonly property string pluginVersion: (manifest && manifest.version) ? String(manifest.version) : "1.1.4"
  // Bumped when a setting's default changes so older state files can migrate.
  readonly property int settingsSchemaVersion: 2

  property bool opened: false
  property bool playing: false
  property bool editing: false
  property bool settingsOpen: false
  property bool layoutTransitionsReady: false
  property bool settingsLoaded: false
  property bool playWhenSettingsLoaded: false
  property bool remapping: false
  property bool closeRecoveryAttempted: false
  property bool dragLayerReady: false

  property real scrollSpeed: 18
  readonly property real minSpeed: 2
  readonly property real maxSpeed: 100
  readonly property real speedStep: 2

  property int fontSize: 20
  readonly property int minFontSize: 12
  readonly property int maxFontSize: 36

  property real bgOpacity: 0.88
  readonly property real minOpacity: 0.35
  readonly property real maxOpacity: 0.98

  property bool mirrored: false
  property bool countdownEnabled: false
  property bool showGuide: true
  // Fail closed until settings resolve: the overlay must never appear in the
  // capture-visible namespace before a saved Private preference is known.
  // The documented default (Private off) is applied once we know the settings
  // file is genuinely absent.
  property bool hideInCapture: true
  property string mappedNamespace: "omarchy-teleprompter"
  property int countdownValue: 0

  property int panelWidth: 660
  property int panelHeight: 200
  readonly property int minPanelWidth: 520
  readonly property int maxPanelWidth: 1200
  readonly property int minPanelHeight: 130
  readonly property int maxPanelHeight: 650

  property string posAnchor: "top-center"
  property real posRelX: -1
  property real posRelY: -1
  property int posX: -1
  property int posY: 12

  // Empty pinnedMonitor follows the focused monitor when opened, then stays locked to it until closed.
  property string pinnedMonitor: ""
  property string sessionMonitorName: ""
  property var monitorLayouts: ({})

  readonly property var activeScreen: resolveScreen(root.pinnedMonitor !== "" ? root.pinnedMonitor : root.sessionMonitorName)
  readonly property string activeScreenName: activeScreen ? String(activeScreen.name || "") : ""
  readonly property bool panelVisible: root.opened && root.settingsLoaded && !root.remapping && root.activeScreen !== null

  readonly property int edgePad: 16
  readonly property int topPad: 12
  readonly property int stageW: (dragWindow.visible && dragWindow.stageWidth > 0) ? dragWindow.stageWidth : (activeScreen ? activeScreen.width : 1366)
  readonly property int stageH: (dragWindow.visible && dragWindow.stageHeight > 0) ? dragWindow.stageHeight : (activeScreen ? activeScreen.height : 768)
  readonly property int multiScreenExtraHeight: Quickshell.screens.length > 1 ? 28 : 0
  readonly property int settingsExtraHeight: (!root.editing && root.settingsOpen) ? (68 + multiScreenExtraHeight) : 0

  property int cardW: {
    const availW = Math.max(240, stageW - edgePad * 2)
    return Math.min(root.panelWidth, availW)
  }
  property int cardH: {
    const availH = Math.max(110, stageH - edgePad * 2)
    const desiredH = (root.editing ? Math.max(260, root.panelHeight) : root.panelHeight) + settingsExtraHeight
    return Math.min(desiredH, availH)
  }
  property int cardX: {
    const maxX = Math.max(0, stageW - cardW)
    if (root.posAnchor === "top-left" || root.posAnchor === "bottom-left") return Math.min(maxX, edgePad)
    if (root.posAnchor === "top-right" || root.posAnchor === "bottom-right") return Math.max(0, maxX - edgePad)
    if (root.posAnchor === "top-center" || root.posAnchor === "center" || root.posAnchor === "bottom-center") return Math.round(maxX / 2)
    if (dragWindow.mode === "drag" && root.posX >= 0) return Utils.clamp(root.posX, 0, maxX)
    if (root.posRelX >= 0) return Utils.clamp(Math.round(root.posRelX * maxX), 0, maxX)
    return root.posX >= 0 ? Utils.clamp(root.posX, 0, maxX) : Math.round(maxX / 2)
  }
  property int cardY: {
    const maxY = Math.max(0, stageH - cardH)
    if (root.posAnchor === "top-left" || root.posAnchor === "top-center" || root.posAnchor === "top-right") return Math.min(maxY, topPad)
    if (root.posAnchor === "bottom-left" || root.posAnchor === "bottom-center" || root.posAnchor === "bottom-right") return Math.max(0, maxY - edgePad)
    if (root.posAnchor === "center") return Math.round(maxY / 2)
    if (dragWindow.mode === "drag" || root.posRelY < 0) return Utils.clamp(root.posY, 0, maxY)
    return Utils.clamp(Math.round(root.posRelY * maxY), 0, maxY)
  }

  Behavior on cardX {
    enabled: root.layoutTransitionsReady && dragWindow.mode === ""
    NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Commons.Style.easeOut }
  }
  Behavior on cardY {
    enabled: root.layoutTransitionsReady && dragWindow.mode === ""
    NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Commons.Style.easeOut }
  }
  Behavior on cardW {
    enabled: root.layoutTransitionsReady && dragWindow.mode !== "resize"
    NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Commons.Style.easeOut }
  }
  Behavior on cardH {
    enabled: root.layoutTransitionsReady && dragWindow.mode !== "resize"
    NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Commons.Style.easeOut }
  }

  property string scriptPath: Quickshell.env("HOME") + "/.local/state/omarchy/teleprompter.txt"
  property string settingsPath: Quickshell.env("HOME") + "/.local/state/omarchy/teleprompter-settings.json"
  // Bound file reads so a giant state file cannot exhaust the shell's memory or
  // stall text layout. Scripts over this size are truncated when read.
  readonly property int maxScriptBytes: 131072
  readonly property int maxSettingsBytes: 65536
  // Script read state. A normal save is only allowed when the editor was
  // populated from a completed read of the current file.
  property bool scriptReadActive: false
  property bool scriptReadPending: false
  property bool scriptLoaded: false
  property bool scriptFileSeen: false
  property int scriptRevision: 0
  property int editorScriptRevision: -1
  property string scriptDiskToken: ""
  property string pendingDiskToken: ""
  property string editorDiskToken: ""
  property bool enterEditWhenLoaded: false
  property bool scriptTruncated: false
  property bool overwriteScriptConfirmed: false
  // Write state. The editor stays open until scriptWriter confirms the write
  // so a failed save can never look successful or discard the editor text.
  property bool scriptWritePending: false
  property string pendingScriptText: ""
  property bool pendingScriptForce: false
  property string pendingScriptExpectedToken: ""
  property string scriptSaveError: ""
  readonly property bool scriptReadBusy: root.scriptReadActive || root.scriptReadPending
  readonly property bool scriptSaveBlocked: root.editing && root.scriptReadBusy
  readonly property bool scriptSaveNeedsConfirm: root.editing && !root.scriptReadBusy
    && (!root.scriptLoaded || root.editorScriptRevision !== root.scriptRevision || root.scriptTruncated)
  property string scriptText: "I was doing research\nwith like ten tabs open the other day.\n\nI wanted to close everything,\nbut I couldn't\nbecause I needed all of them again later.\n\nSo I added session saving to Recall —\nmy smart bookmark tool\nthat syncs across every device.\n\nOne click saves the whole browser session.\n\nI can close everything,\nkeep my browser clean,\nand jump right back in where I left off.\n\nAnd the best part?\nI can pull up that exact same session\non any of my devices."

  readonly property color bg: Commons.Color.menu.background
  readonly property color fg: Commons.Color.menu.text
  readonly property color borderCol: Commons.Color.menu.border
  readonly property color accentCol: Commons.Color.accent !== undefined ? Commons.Color.accent : "#89b4fa"

  // Watches the script for external edits. Writes go through `scriptWriter`
  // below so empty scripts and write failures are handled explicitly.
  FileView {
    id: scriptFile
    path: root.scriptPath
    watchChanges: true
    preload: false
    onFileChanged: root.loadScript()
  }

  // Writes the script through stdin into a same-directory temp file, then
  // renames it over the destination. A failed write leaves the old file
  // untouched, and an empty script writes a genuinely empty file. The header
  // handshake lets an abandoned write abort instead of truncating the script.
  Process {
    id: scriptWriter
    command: [
      "/bin/sh", "-c",
      "umask 077; " +
      "IFS= read -r mode || exit 3; " +
      "[ \"$mode\" = N ] || [ \"$mode\" = F ] || exit 3; " +
      "IFS= read -r expected || exit 3; " +
      "dest=$(readlink -f -- \"$1\" 2>/dev/null) || dest=$1; " +
      "[ \"$dest\" != \"/\" ] && dest=${dest%/}; " +
      "mkdir -p -- \"$(dirname -- \"$dest\")\" || exit 1; " +
      "tmp=$(mktemp -- \"${dest}.tmp.XXXXXX\") || exit 1; " +
      "trap 'rm -f -- \"$tmp\"' EXIT HUP INT TERM; " +
      "cat > \"$tmp\" || exit 1; " +
      "if [ \"$mode\" = N ]; then " +
      "  if [ -e \"$dest\" ]; then actual=$(stat -L -c '%d:%i:%s:%y' -- \"$dest\" 2>/dev/null) || exit 4; " +
      "  else actual=missing; fi; " +
      "  [ \"$actual\" = \"$expected\" ] || exit 4; " +
      "fi; " +
      "if [ -e \"$dest\" ]; then chmod --reference=\"$dest\" \"$tmp\" 2>/dev/null || true; fi; " +
      "mv -f -- \"$tmp\" \"$dest\"",
      "sh", root.scriptPath
    ]
    stdinEnabled: true
    onStarted: {
      if (root.scriptWritePending) {
        write((root.pendingScriptForce ? "F" : "N") + "\n")
        write(root.pendingScriptExpectedToken + "\n")
        write(root.pendingScriptText)
      } else {
        write("A\n")
      }
      stdinEnabled = false
    }
    onExited: function(exitCode) {
      // Re-open stdin so the next save can reuse this process.
      scriptWriter.stdinEnabled = true
      if (!root.scriptWritePending) return
      if (exitCode === 0) root.finishScriptWrite()
      else if (exitCode === 4) root.handleScriptWriteConflict()
      else root.failScriptWrite("The script could not be saved. Your text is still in the editor.")
    }
  }

  Process {
    id: scriptStat
    command: [
      "/bin/sh", "-c",
      "if [ -e \"$1\" ]; then stat -L -c '%d:%i:%s:%y' -- \"$1\" 2>/dev/null || echo unknown; else echo missing; fi",
      "sh", root.scriptPath
    ]
    stdout: StdioCollector { id: scriptStatOut; waitForEnd: true }

    onExited: function() {
      if (!root.scriptReadActive) return
      root.pendingDiskToken = String(scriptStatOut.text || "").trim()
      scriptReader.running = true
    }

    onRunningChanged: {
      if (!running) {
        Qt.callLater(function() {
          if (!scriptStat.running && !scriptReader.running && !scriptProbe.running && root.scriptReadActive) {
            root.scriptLoaded = false
            root.scriptDiskToken = ""
            root.finishScriptRead()
          }
        })
      }
    }
  }

  Process {
    id: scriptReader
    command: ["head", "-c", String(root.maxScriptBytes + 1), "--", root.scriptPath]
    stdout: StdioCollector { id: scriptReaderOut; waitForEnd: true }

    onExited: function(exitCode) {
      if (!root.scriptReadActive) return
      if (exitCode !== 0) {
        // `head` fails for a missing or unreadable file. Let the probe
        // distinguish "not created yet" from "exists but cannot be read".
        scriptProbe.running = true
        return
      }
      const content = String(scriptReaderOut.text || "")
      const bytes = scriptReaderOut.data ? scriptReaderOut.data.byteLength : 0
      const truncated = bytes > root.maxScriptBytes
      let bounded = content
      if (truncated) {
        while (bounded.endsWith("\uFFFD")) bounded = bounded.slice(0, -1)
        bounded = Utils.truncateToUtf8Bytes(bounded, root.maxScriptBytes)
      }
      // Qt strips a leading UTF-8 BOM while decoding, so account for it when
      // checking that the bytes round-tripped. BOMs are common in scripts
      // written by Windows editors and the text itself is still valid.
      let bomBytes = 0
      if (scriptReaderOut.data && scriptReaderOut.data.byteLength >= 3) {
        try {
          const head = new Uint8Array(scriptReaderOut.data)
          if (head[0] === 0xEF && head[1] === 0xBB && head[2] === 0xBF) bomBytes = 3
        } catch (e) {}
      }
      // Even a successful `head` can produce lossy text when the file is not
      // valid UTF-8 or contains NUL bytes. Writing that decoded text back
      // would replace the original bytes, so treat the read as unconfirmed.
      if (!truncated && (bounded.indexOf("\u0000") !== -1
                         || Utils.utf8ByteLength(bounded) + bomBytes !== bytes)) {
        // Never leave the onboarding sample looking like the unreadable
        // file's content; keep the last known text only if it came from a
        // successful read.
        if (!root.scriptFileSeen) root.scriptText = ""
        root.scriptLoaded = false
        root.scriptFileSeen = true
        root.scriptTruncated = false
        root.scriptDiskToken = ""
        console.warn("Teleprompter: script file is not valid text; saving will require confirmation")
        root.finishScriptRead()
        return
      }
      root.scriptLoaded = true
      root.scriptFileSeen = true
      root.scriptTruncated = truncated
      root.overwriteScriptConfirmed = false
      root.scriptDiskToken = (root.pendingDiskToken !== "" && root.pendingDiskToken !== "missing" && root.pendingDiskToken !== "unknown")
        ? root.pendingDiskToken
        : ""
      // Always assign, so an intentionally emptied file clears the display.
      root.scriptText = bounded
      root.scriptRevision += 1
      if (truncated) {
        console.warn("Teleprompter: script file exceeded " + root.maxScriptBytes + " bytes and was truncated")
      }
      root.finishScriptRead()
    }
  }

  // A failed read can mean the script is absent (normal first run) or present
  // but unreadable. Only the former is safe to treat as a completed read.
  Process {
    id: scriptProbe
    command: [
      "/bin/sh", "-c",
      "if [ -e \"$1\" ]; then echo exists; else " +
      "p=$1; while [ ! -e \"$p\" ]; do n=${p%/*}; [ \"$n\" = \"$p\" ] && break; p=$n; done; " +
      "if [ -e \"$p\" ] && [ -x \"$p\" ]; then echo missing; else echo unknown; fi; fi",
      "sh", root.scriptPath
    ]
    stdout: StdioCollector { id: scriptProbeOut; waitForEnd: true }

    onExited: function(exitCode) {
      if (!root.scriptReadActive) return
      const result = String(scriptProbeOut.text || "").trim()
      if (result === "missing") {
        // No script file yet: there is no unread content, so first-run
        // editing and saving remain normal. Clear text that came from a file
        // that has since been deleted, but keep the starter sample on a truly
        // first run.
        root.scriptLoaded = true
        root.scriptTruncated = false
        root.overwriteScriptConfirmed = false
        root.scriptDiskToken = "missing"
        if (root.scriptFileSeen) {
          root.scriptText = ""
          root.scriptFileSeen = false
        }
        root.scriptRevision += 1
      } else {
        // The file exists but cannot be read, or the path cannot be checked.
        // Do not present the starter sample as if it were the file content.
        if (!root.scriptFileSeen) root.scriptText = ""
        root.scriptLoaded = false
        root.scriptDiskToken = ""
        console.warn("Teleprompter: script file could not be read; saving will require confirmation")
      }
      root.finishScriptRead()
    }
  }

  Timer {
    id: scriptReadTimeout
    interval: 4000
    repeat: false
    onTriggered: {
      if (!root.scriptReadActive) return
      console.warn("Teleprompter: script read timed out; saving will require confirmation")
      root.scriptReadActive = false
      root.scriptReadPending = false
      if (!root.scriptFileSeen) root.scriptText = ""
      root.scriptLoaded = false
      root.scriptTruncated = false
      root.scriptDiskToken = ""
      if (scriptStat.running) scriptStat.running = false
      if (scriptReader.running) scriptReader.running = false
      if (scriptProbe.running) scriptProbe.running = false
      if (root.enterEditWhenLoaded) {
        root.enterEditWhenLoaded = false
        Qt.callLater(function() { root.enterEditMode() })
      }
    }
  }

  // A write that never reports completion must not trap the editor in a
  // pending state. The writer is stopped and its late start (if any) aborts
  // via the header handshake, so the text stays in the editor for a retry.
  Timer {
    id: scriptWriteTimeout
    interval: 5000
    repeat: false
    onTriggered: {
      if (!root.scriptWritePending) return
      if (scriptWriter.running) scriptWriter.running = false
      root.failScriptWrite("The script save timed out. Check the file and try again.")
    }
  }

  // Writer only; reading goes through the bounded processes below.
  FileView {
    id: settingsFile
    path: root.settingsPath
    preload: false
    atomicWrites: true
    onSaveFailed: function(error) {
      console.warn("Teleprompter: settings could not be saved")
    }
  }

  // Distinguish a genuinely missing settings file (first run) from a file that
  // exists but cannot be read, or a path we cannot even check. Anything we
  // cannot prove is absent keeps Private enabled.
  Process {
    id: settingsProbe
    command: [
      "/bin/sh", "-c",
      "if [ -e \"$1\" ]; then echo exists; else " +
      "p=$1; while [ ! -e \"$p\" ]; do n=${p%/*}; [ \"$n\" = \"$p\" ] && break; p=$n; done; " +
      "if [ -e \"$p\" ] && [ -x \"$p\" ]; then echo missing; else echo unknown; fi; fi",
      "sh", root.settingsPath
    ]
    stdout: StdioCollector { id: settingsProbeOut; waitForEnd: true }

    onExited: function(exitCode) {
      if (root.settingsLoaded) return
      const result = String(settingsProbeOut.text || "").trim()
      if (result === "exists") {
        settingsReader.running = true
      } else if (result === "missing") {
        // No saved settings: apply the documented default (Private off).
        root.hideInCapture = false
        root.finishSettingsLoad(true)
      } else {
        console.warn("Teleprompter: settings file could not be checked; keeping Private enabled")
        root.finishSettingsLoad(false)
      }
    }
  }

  Process {
    id: settingsReader
    command: ["head", "-c", String(root.maxSettingsBytes + 1), "--", root.settingsPath]
    stdout: StdioCollector { id: settingsReaderOut; waitForEnd: true }

    onExited: function(exitCode) {
      if (root.settingsLoaded) return
      const bytes = settingsReaderOut.data ? settingsReaderOut.data.byteLength : 0
      let parsed = false
      let invalidShape = false
      // Only parse a complete, size-limited file; never a truncated one.
      if (exitCode === 0 && bytes > 0 && bytes <= root.maxSettingsBytes) {
        const raw = String(settingsReaderOut.text || "")
        if (raw && raw.trim().length > 0) {
          try {
            const data = JSON.parse(raw)
            if (!Utils.settingsAreValid(data)) {
              invalidShape = true
            } else {
              if (typeof data.scrollSpeed === "number") root.scrollSpeed = Utils.clamp(Math.round(data.scrollSpeed), root.minSpeed, root.maxSpeed)
              if (typeof data.fontSize === "number") root.fontSize = Utils.clamp(Math.round(data.fontSize), root.minFontSize, root.maxFontSize)
              if (typeof data.bgOpacity === "number") root.bgOpacity = Utils.clamp(data.bgOpacity, root.minOpacity, root.maxOpacity)
              if (typeof data.panelWidth === "number") root.panelWidth = Utils.clamp(Math.round(data.panelWidth), root.minPanelWidth, root.maxPanelWidth)
              if (typeof data.panelHeight === "number") root.panelHeight = Utils.clamp(Math.round(data.panelHeight), root.minPanelHeight, root.maxPanelHeight)
              if (typeof data.posAnchor === "string" && Utils.isPlacementAnchor(data.posAnchor)) root.posAnchor = data.posAnchor
              if (typeof data.posRelX === "number" && data.posRelX >= 0) root.posRelX = Utils.clamp(data.posRelX, 0, 1)
              if (typeof data.posRelY === "number" && data.posRelY >= 0) root.posRelY = Utils.clamp(data.posRelY, 0, 1)
              if (typeof data.posX === "number" && data.posX >= 0) root.posX = Math.round(data.posX)
              if (typeof data.posY === "number" && data.posY >= 0) root.posY = Math.round(data.posY)
              if (typeof data.pinnedMonitor === "string") root.pinnedMonitor = data.pinnedMonitor
              if (typeof data.monitorLayouts === "object" && data.monitorLayouts !== null) root.monitorLayouts = data.monitorLayouts
              if (typeof data.mirrored === "boolean") root.mirrored = data.mirrored
              if (typeof data.countdownEnabled === "boolean") root.countdownEnabled = data.countdownEnabled
              if (typeof data.showGuide === "boolean") root.showGuide = data.showGuide
              // Honor an explicitly saved Private preference even when the
              // file predates the current schema. A valid legacy file that
              // never stored the setting falls back to the documented
              // default. An unknown future schema without a value is not
              // safe to guess, so it keeps Private enabled.
              if (Utils.hasOwn(data, "hideInCapture")) {
                root.hideInCapture = data.hideInCapture
              } else if (typeof data.settingsVersion === "number"
                         && data.settingsVersion > root.settingsSchemaVersion) {
                root.hideInCapture = true
              } else {
                root.hideInCapture = false
              }
              parsed = true
            }
          } catch (e) {}
        }
      } else if (bytes > root.maxSettingsBytes) {
        console.warn("Teleprompter: settings file exceeded " + root.maxSettingsBytes + " bytes and was ignored")
      }
      if (parsed) {
        root.finishSettingsLoad(true)
      } else {
        if (invalidShape) {
          console.warn("Teleprompter: settings file has an invalid shape; keeping Private enabled")
        } else {
          console.warn("Teleprompter: settings could not be read safely; keeping Private enabled")
        }
        root.finishSettingsLoad(false)
      }
    }
  }

  // Never let a hung read leave the overlay stuck closed or fail open.
  Timer {
    id: settingsLoadTimeout
    interval: 3000
    repeat: false
    onTriggered: {
      if (!root.settingsLoaded) {
        console.warn("Teleprompter: settings read timed out; keeping Private enabled")
        root.finishSettingsLoad(false)
        // Do not leave a hung reader alive behind a fail-closed panel.
        if (settingsProbe.running) settingsProbe.running = false
        if (settingsReader.running) settingsReader.running = false
      }
    }
  }

  Component.onCompleted: {
    root.loadScript()
    root.loadSettings()
  }

  Component.onDestruction: {
    if (saveSettingsTimer.running) {
      saveSettingsTimer.stop()
      root.writeSettingsNow()
    }
  }

  Timer {
    id: saveSettingsTimer
    interval: 300
    repeat: false
    onTriggered: root.writeSettingsNow()
  }

  function writeSettingsNow() {
    if (!root.settingsLoaded) return
    root.snapshotCurrentMonitorLayout()
    const payload = {
      settingsVersion: root.settingsSchemaVersion,
      scrollSpeed: root.scrollSpeed,
      fontSize: root.fontSize,
      bgOpacity: Math.round(root.bgOpacity * 100) / 100,
      panelWidth: root.panelWidth,
      panelHeight: root.panelHeight,
      posAnchor: root.posAnchor,
      posRelX: Math.round(root.posRelX * 1000) / 1000,
      posRelY: Math.round(root.posRelY * 1000) / 1000,
      posX: root.posX,
      posY: root.posY,
      pinnedMonitor: root.pinnedMonitor,
      monitorLayouts: root.monitorLayouts,
      mirrored: root.mirrored,
      countdownEnabled: root.countdownEnabled,
      showGuide: root.showGuide,
      hideInCapture: root.hideInCapture
    }
    settingsFile.setText(JSON.stringify(payload, null, 2))
  }

  IpcHandler {
    target: "io.github.mebaww.teleprompter"
    function open(): void { root.open("{}") }
    function close(): void { root.dismiss() }
    function toggle(): void { root.toggle() }
    function togglePlay(): void { root.togglePlay() }
    function resetTop(): void { root.resetToTop() }
    function speedUp(): void { root.setSpeed(root.scrollSpeed + root.speedStep) }
    function speedDown(): void { root.setSpeed(root.scrollSpeed - root.speedStep) }
    function setPlacement(anchor: string): void { root.applyPlacement(anchor) }
    function setSizePreset(preset: string): void { root.applySizePreset(preset) }
    function setMonitor(monitorName: string): void { root.selectMonitor(monitorName) }
    function nextMonitor(): void { root.cycleMonitor() }
    // Only explicit boolean words may change Private over IPC; anything else
    // is ignored rather than silently disabling capture protection.
    function setPrivate(enabled: string): void {
      const value = String(enabled).trim().toLowerCase()
      if (value === "true" || value === "on" || value === "1") root.setHideInCapture(true)
      else if (value === "false" || value === "off" || value === "0") root.setHideInCapture(false)
      else console.warn("Teleprompter: ignoring invalid setPrivate argument")
    }
    function togglePrivate(): void { root.setHideInCapture(!root.hideInCapture) }
    function version(): string { return root.pluginVersion }
  }

  Timer {
    id: countdownTimer
    interval: 1000
    repeat: true
    onTriggered: {
      if (root.countdownValue > 1) {
        root.countdownValue -= 1
      } else {
        root.countdownValue = 0
        countdownTimer.stop()
        if (root.opened && !root.editing) {
          root.playing = true
        }
      }
    }
  }

  Connections {
    target: Quickshell
    function onScreensChanged() {
      root.closeRecoveryAttempted = false
      if (!root.opened || root.remapping) return
      if (!root.screenByName(root.sessionMonitorName)) {
        root.sessionMonitorName = root.focusedScreenName()
        root.restoreMonitorLayout(root.activeScreenName)
        root.remapPanel()
      }
    }
  }

  function loadScript() {
    if (root.scriptReadActive) {
      root.scriptReadPending = true
      return
    }
    root.scriptReadActive = true
    root.pendingDiskToken = ""
    scriptReadTimeout.restart()
    scriptStat.running = true
  }

  function finishScriptRead() {
    scriptReadTimeout.stop()
    if (root.scriptReadPending) {
      root.scriptReadActive = false
      // Leave scriptReadPending true until the queued read starts so the UI
      // cannot enable Save in the gap between reads.
      Qt.callLater(function() { root.startQueuedScriptRead() })
      return
    }
    root.scriptReadActive = false
    if (root.enterEditWhenLoaded) {
      root.enterEditWhenLoaded = false
      Qt.callLater(function() { root.enterEditMode() })
    }
  }

  function startQueuedScriptRead() {
    root.scriptReadPending = false
    root.loadScript()
  }

  function finishScriptWrite() {
    if (!root.scriptWritePending) return
    scriptWriteTimeout.stop()
    const written = root.pendingScriptText
    root.scriptWritePending = false
    root.pendingScriptText = ""
    root.pendingScriptForce = false
    root.pendingScriptExpectedToken = ""
    root.scriptText = written
    root.scriptSaveError = ""
    if (root.editing) {
      // If the user kept typing while the write was in flight, keep the editor
      // open so those newer keystrokes are not lost; a file-change read will
      // ask for confirmation before the next write.
      if (scriptEditorView.text === written) {
        root.overwriteScriptConfirmed = false
        root.editing = false
        scrollTimer.resetScroll()
      }
    }
    // Re-read the file we just wrote so the displayed text, truncation state,
    // and revision always reflect what is actually on disk (and so a missed
    // file-watch event cannot leave stale state behind).
    root.loadScript()
  }

  function failScriptWrite(message) {
    if (!root.scriptWritePending) return
    scriptWriteTimeout.stop()
    scriptWriter.stdinEnabled = true
    root.scriptWritePending = false
    root.pendingScriptText = ""
    root.pendingScriptForce = false
    root.pendingScriptExpectedToken = ""
    // Re-arm any overwrite confirmation: the editor text may have changed
    // while the failed write was in flight.
    root.overwriteScriptConfirmed = false
    root.scriptSaveError = String(message || "The script could not be saved.")
    console.warn("Teleprompter: " + root.scriptSaveError)
  }

  function handleScriptWriteConflict() {
    if (!root.scriptWritePending) return
    scriptWriteTimeout.stop()
    scriptWriter.stdinEnabled = true
    root.scriptWritePending = false
    root.pendingScriptText = ""
    root.pendingScriptForce = false
    root.pendingScriptExpectedToken = ""
    root.overwriteScriptConfirmed = false
    root.editorScriptRevision = -1
    root.editorDiskToken = ""
    root.scriptSaveError = "The script changed on disk before it could be saved. Press Save again to overwrite."
    console.warn("Teleprompter: " + root.scriptSaveError)
    root.loadScript()
  }

  function loadSettings() {
    if (root.settingsLoaded) return
    if (settingsProbe.running || settingsReader.running) return
    settingsLoadTimeout.restart()
    settingsProbe.running = true
  }

  function finishSettingsLoad(success) {
    if (root.settingsLoaded) return
    if (!success) root.hideInCapture = true
    root.mappedNamespace = root.hideInCapture ? "omarchy-teleprompter" : "omarchy-teleprompter-visible"
    root.settingsLoaded = true
    settingsLoadTimeout.stop()
    if (root.playWhenSettingsLoaded) {
      root.playWhenSettingsLoaded = false
      if (root.opened && !root.editing) {
        Qt.callLater(function() { root.startPlayback() })
      }
    }
  }

  function screenByName(name) {
    if (!name) return null
    for (let i = 0; i < Quickshell.screens.length; i++) {
      if (Quickshell.screens[i].name === name) return Quickshell.screens[i]
    }
    return null
  }

  function focusedScreenName() {
    const mon = Hyprland.focusedMonitor
    const name = mon ? String(mon.name || "") : ""
    if (screenByName(name)) return name
    return Quickshell.screens.length > 0 ? String(Quickshell.screens[0].name || "") : ""
  }

  function resolveScreen(preferredName) {
    const preferred = screenByName(preferredName)
    if (preferred) return preferred
    const focused = screenByName(focusedScreenName())
    if (focused) return focused
    return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
  }

  function snapshotCurrentMonitorLayout() {
    const name = root.activeScreenName
    if (!name) return
    const next = Object.assign({}, root.monitorLayouts)
    next[name] = {
      panelWidth: root.panelWidth,
      panelHeight: root.panelHeight,
      posAnchor: root.posAnchor,
      posRelX: Math.round(root.posRelX * 1000) / 1000,
      posRelY: Math.round(root.posRelY * 1000) / 1000
    }
    root.monitorLayouts = next
  }

  function restoreMonitorLayout(name) {
    if (!name || !root.monitorLayouts || !root.monitorLayouts[name]) return
    const entry = root.monitorLayouts[name]
    if (typeof entry.panelWidth === "number") root.panelWidth = Utils.clamp(Math.round(entry.panelWidth), root.minPanelWidth, root.maxPanelWidth)
    if (typeof entry.panelHeight === "number") root.panelHeight = Utils.clamp(Math.round(entry.panelHeight), root.minPanelHeight, root.maxPanelHeight)
    if (typeof entry.posAnchor === "string" && Utils.isPlacementAnchor(entry.posAnchor)) root.posAnchor = entry.posAnchor
    root.posRelX = (typeof entry.posRelX === "number" && entry.posRelX >= 0) ? Utils.clamp(entry.posRelX, 0, 1) : -1
    root.posRelY = (typeof entry.posRelY === "number" && entry.posRelY >= 0) ? Utils.clamp(entry.posRelY, 0, 1) : -1
    root.posX = -1
    root.posY = 12
  }

  function remapPanel() {
    if (!root.opened || root.remapping) return
    root.remapping = true
    root.layoutTransitionsReady = false
    Qt.callLater(function() {
      root.remapping = false
      Qt.callLater(function() {
        if (root.opened) root.layoutTransitionsReady = true
      })
    })
  }

  function selectMonitor(monitorName) {
    const target = String(monitorName || "").trim()
    snapshotCurrentMonitorLayout()
    if (target === "" || target === "auto") {
      root.pinnedMonitor = ""
      if (root.opened) {
        const focused = focusedScreenName()
        if (focused && focused !== root.sessionMonitorName) {
          root.sessionMonitorName = focused
          restoreMonitorLayout(focused)
          remapPanel()
        }
      }
      scheduleSaveSettings()
      return
    }
    if (!screenByName(target)) return
    const changed = root.activeScreenName !== target
    root.pinnedMonitor = target
    root.sessionMonitorName = target
    if (changed) {
      restoreMonitorLayout(target)
      if (root.opened) remapPanel()
    }
    scheduleSaveSettings()
  }

  function cycleMonitor() {
    if (Quickshell.screens.length <= 1) return
    const current = root.activeScreenName
    let idx = 0
    for (let i = 0; i < Quickshell.screens.length; i++) {
      if (Quickshell.screens[i].name === current) {
        idx = (i + 1) % Quickshell.screens.length
        break
      }
    }
    selectMonitor(Quickshell.screens[idx].name)
  }

  function scheduleSaveSettings() {
    if (root.settingsLoaded) {
      saveSettingsTimer.restart()
    }
  }

  function setSpeed(nextSpeed) {
    const clamped = Utils.clamp(Math.round(nextSpeed), root.minSpeed, root.maxSpeed)
    if (root.scrollSpeed !== clamped) {
      root.scrollSpeed = clamped
      scheduleSaveSettings()
    }
  }

  function setFontSize(nextSize) {
    const clamped = Utils.clamp(Math.round(nextSize), root.minFontSize, root.maxFontSize)
    if (root.fontSize !== clamped) {
      root.fontSize = clamped
      scheduleSaveSettings()
    }
  }

  function setBgOpacity(nextOpacity) {
    const clamped = Utils.clamp(Math.round(nextOpacity * 100) / 100, root.minOpacity, root.maxOpacity)
    if (Math.abs(root.bgOpacity - clamped) > 0.005) {
      root.bgOpacity = clamped
      scheduleSaveSettings()
    }
  }

  function cycleOpacity() {
    if (root.bgOpacity > 0.85) setBgOpacity(0.75)
    else if (root.bgOpacity > 0.65) setBgOpacity(0.58)
    else setBgOpacity(0.92)
  }

  function setHideInCapture(hide) {
    const next = Boolean(hide)
    if (root.hideInCapture === next) return
    const nextNs = next ? "omarchy-teleprompter" : "omarchy-teleprompter-visible"
    if (root.opened) {
      root.remapping = true
      root.layoutTransitionsReady = false
      root.hideInCapture = next
      root.mappedNamespace = nextNs
      scheduleSaveSettings()
      Qt.callLater(function() {
        root.remapping = false
        Qt.callLater(function() {
          if (root.opened) root.layoutTransitionsReady = true
        })
      })
    } else {
      root.hideInCapture = next
      root.mappedNamespace = nextNs
      scheduleSaveSettings()
    }
  }

  function applySizePreset(preset) {
    for (let i = 0; i < Utils.sizePresets.length; i++) {
      const entry = Utils.sizePresets[i]
      if (entry.id === preset || entry.alias === preset) {
        root.panelWidth = Utils.clamp(entry.w, root.minPanelWidth, root.maxPanelWidth)
        root.panelHeight = Utils.clamp(entry.h, root.minPanelHeight, root.maxPanelHeight)
        scheduleSaveSettings()
        return
      }
    }
  }

  function applyPlacement(anchor) {
    for (let i = 0; i < Utils.placementPresets.length; i++) {
      if (Utils.placementPresets[i].id === anchor) {
        root.posAnchor = anchor
        scheduleSaveSettings()
        return
      }
    }
  }

  function startPlayback() {
    if (root.editing) return
    const maxY = Math.max(0, scrollFlick.contentHeight - scrollFlick.height)
    if (maxY > 0 && scrollFlick.contentY >= maxY - 2) {
      scrollTimer.resetScroll()
    }
    if (root.countdownEnabled && root.countdownValue === 0 && !root.playing) {
      root.countdownValue = 3
      countdownTimer.restart()
    } else {
      root.countdownValue = 0
      countdownTimer.stop()
      root.playing = true
    }
  }

  function stopPlayback() {
    root.countdownValue = 0
    countdownTimer.stop()
    root.playing = false
  }

  function togglePlay() {
    if (!root.opened) {
      root.open("{}")
      if (root.settingsLoaded) startPlayback()
      else root.playWhenSettingsLoaded = true
      return
    }
    if (!root.settingsLoaded) {
      root.playWhenSettingsLoaded = !root.playWhenSettingsLoaded
      return
    }
    if (root.playing || root.countdownValue > 0) {
      stopPlayback()
    } else {
      startPlayback()
    }
  }

  function resetToTop() {
    stopPlayback()
    scrollTimer.resetScroll()
  }

  function open(payloadJson) {
    // Opening again must not throw away unsaved editor text (including a save
    // that is still in flight).
    if (root.opened && root.editing) return
    root.layoutTransitionsReady = false
    root.closeRecoveryAttempted = false
    Hyprland.refreshMonitors()
    root.sessionMonitorName = root.pinnedMonitor !== "" && screenByName(root.pinnedMonitor)
      ? root.pinnedMonitor
      : focusedScreenName()
    restoreMonitorLayout(root.activeScreenName)
    root.mappedNamespace = root.hideInCapture ? "omarchy-teleprompter" : "omarchy-teleprompter-visible"
    root.opened = true
    root.editing = false
    root.enterEditWhenLoaded = false
    root.playWhenSettingsLoaded = false
    root.overwriteScriptConfirmed = false
    root.scriptSaveError = ""
    root.loadScript()
    // Defer layout animations until after the initial frame so opening does not slide in from (0, 0).
    Qt.callLater(function() {
      if (root.opened) root.layoutTransitionsReady = true
    })
  }

  function close() {
    stopPlayback()
    root.layoutTransitionsReady = false
    root.editing = false
    root.settingsOpen = false
    root.enterEditWhenLoaded = false
    root.playWhenSettingsLoaded = false
    root.overwriteScriptConfirmed = false
    root.scriptSaveError = ""
    root.opened = false
  }

  function dismiss() {
    root.close()
    if (root.shell && typeof root.shell.hide === "function") {
      root.shell.hide((root.manifest && root.manifest.id) || "io.github.mebaww.teleprompter")
    }
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function enterEditMode() {
    if (!root.opened) {
      root.enterEditWhenLoaded = false
      return
    }
    if (root.scriptWritePending) return
    root.playWhenSettingsLoaded = false
    stopPlayback()
    root.settingsOpen = false
    if (root.scriptReadBusy) {
      // Do not populate the editor from a read that is still in flight.
      root.enterEditWhenLoaded = true
      return
    }
    root.editorScriptRevision = root.scriptLoaded ? root.scriptRevision : -1
    root.editorDiskToken = root.scriptLoaded ? root.scriptDiskToken : ""
    root.overwriteScriptConfirmed = false
    root.scriptSaveError = ""
    scriptEditorView.text = root.scriptText
    root.editing = true
    Qt.callLater(function() { scriptEditorView.focusEditor() })
  }

  function cancelEdit() {
    root.overwriteScriptConfirmed = false
    root.scriptSaveError = ""
    root.editing = false
  }

  function saveScript(newText) {
    if (!root.editing || root.scriptWritePending) return
    // A normal save requires a completed read of the current script. While a
    // read is in flight there is nothing safe to write; after a failed or
    // stale read the first Save arms an explicit overwrite confirmation.
    if (root.scriptReadBusy) return
    const readSynced = root.scriptLoaded
      && root.editorScriptRevision === root.scriptRevision
      && root.editorDiskToken !== ""
    if ((!readSynced || root.scriptTruncated) && !root.overwriteScriptConfirmed) {
      root.scriptSaveError = ""
      root.overwriteScriptConfirmed = true
      return
    }
    const text = String(newText || "")
    const bounded = Utils.utf8ByteLength(text) > root.maxScriptBytes
      ? Utils.truncateToUtf8Bytes(text, root.maxScriptBytes)
      : text
    // Empty scripts are valid; writing them clears the file instead of
    // silently keeping the old content.
    root.scriptSaveError = ""
    root.pendingScriptText = bounded
    root.pendingScriptForce = root.overwriteScriptConfirmed
    root.pendingScriptExpectedToken = root.editorDiskToken
    root.scriptWritePending = true
    root.overwriteScriptConfirmed = false
    scriptWriteTimeout.restart()
    // Re-enable stdin defensively in case an earlier exit handler did not run.
    scriptWriter.stdinEnabled = true
    // The editor only closes once scriptWriter reports the write succeeded.
    scriptWriter.running = true
  }

  // Keep the no_screen_share layer strictly sized to `card` so Hyprland does not
  // redact the entire display during screenshots or screen recordings.
  PanelWindow {
    id: panel
    visible: root.panelVisible
    screen: root.activeScreen

    onVisibleChanged: {
      if (visible) {
        Qt.callLater(function() {
          if (panel.visible) root.dragLayerReady = true
        })
      } else {
        root.dragLayerReady = false
      }
    }

    // Recover if the compositor closes this layer surface when its monitor disconnects.
    onClosed: {
      if (root.opened && !root.remapping && !root.closeRecoveryAttempted) {
        root.closeRecoveryAttempted = true
        root.sessionMonitorName = root.focusedScreenName()
        root.restoreMonitorLayout(root.activeScreenName)
        root.remapPanel()
      }
    }

    WlrLayershell.namespace: root.mappedNamespace
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.editing ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    anchors {
      top: true
      left: true
    }
    margins {
      top: root.cardY
      left: root.cardX
    }
    implicitWidth: root.cardW
    implicitHeight: root.cardH

    Rectangle {
      id: card
      anchors.fill: parent
      radius: 16
      color: Qt.rgba(root.bg.r, root.bg.g, root.bg.b, root.bgOpacity)
      border.width: 1
      border.color: Qt.rgba(root.borderCol.r, root.borderCol.g, root.borderCol.b, 0.6)
      clip: true

      RowLayout {
        id: controls
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 10
        spacing: 4
        height: 28

        Text {
          textFormat: Text.PlainText
          text: root.editing
            ? ("⠿ Edit (" + Utils.wordCount(scriptEditorView.text) + "w)")
            : "⠿ Teleprompter"
          color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.7)
          font.family: Commons.Style.font.family
          font.pixelSize: 12
          font.weight: Font.Medium
          Layout.alignment: Qt.AlignVCenter
        }

        Text {
          visible: !root.editing && card.width >= 570
          textFormat: Text.PlainText
          text: {
            const maxY = Math.max(0, scrollFlick.contentHeight - scrollFlick.height)
            const remPx = Math.max(0, maxY - scrollFlick.contentY)
            return "~" + Utils.formatDuration(remPx / Math.max(1, root.scrollSpeed))
          }
          color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.45)
          font.family: Commons.Style.font.family
          font.pixelSize: 11
          Layout.alignment: Qt.AlignVCenter
        }

        Item {
          id: headerDragSpacer
          Layout.fillWidth: true
          Layout.preferredHeight: 1
        }

        ControlButton {
          visible: !root.editing
          buttonWidth: 50
          label: root.countdownValue > 0 ? (root.countdownValue + "s…") : (root.playing ? "Pause" : "Scroll")
          active: root.playing || root.countdownValue > 0
          onClicked: root.togglePlay()
        }

        ControlButton {
          visible: !root.editing
          buttonWidth: 20
          fontSize: 13
          label: "-"
          onClicked: root.setSpeed(root.scrollSpeed - root.speedStep)
        }

        // Bound directly to root.scrollSpeed so drag, wheel, and +/- stay in sync.
        Item {
          id: speedSlider
          visible: !root.editing
          Layout.preferredWidth: 68
          Layout.preferredHeight: 24

          readonly property real ratio: Utils.clamp((root.scrollSpeed - root.minSpeed) / (root.maxSpeed - root.minSpeed), 0, 1)

          Rectangle {
            id: track
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            height: 4
            radius: 2
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.18)

            Rectangle {
              width: speedSlider.ratio * parent.width
              height: parent.height
              radius: 2
              color: root.accentCol
            }
          }

          Rectangle {
            id: handle
            width: 12
            height: 12
            radius: 6
            anchors.verticalCenter: parent.verticalCenter
            x: track.x + speedSlider.ratio * track.width - width / 2
            color: sliderArea.containsMouse || sliderArea.pressed ? root.accentCol : root.fg
            scale: sliderArea.pressed ? 1.15 : 1.0

            Behavior on scale {
              NumberAnimation { duration: Commons.Style.duration(100) }
            }
          }

          MouseArea {
            id: sliderArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            preventStealing: true

            function updateFromX(mouseX) {
              const localX = Utils.clamp(mouseX - track.x, 0, track.width)
              const frac = track.width > 0 ? (localX / track.width) : 0
              root.setSpeed(root.minSpeed + frac * (root.maxSpeed - root.minSpeed))
            }

            onPressed: function(mouse) { updateFromX(mouse.x) }
            onPositionChanged: function(mouse) {
              if (pressed) updateFromX(mouse.x)
            }
            onWheel: function(wheel) {
              const delta = wheel.angleDelta.y > 0 ? root.speedStep : -root.speedStep
              root.setSpeed(root.scrollSpeed + delta)
              wheel.accepted = true
            }
          }
        }

        ControlButton {
          visible: !root.editing
          buttonWidth: 20
          fontSize: 13
          label: "+"
          onClicked: root.setSpeed(root.scrollSpeed + root.speedStep)
        }

        Text {
          visible: !root.editing && card.width >= 570
          textFormat: Text.PlainText
          text: Math.round(root.scrollSpeed) + "px/s"
          color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.7)
          font.family: Commons.Style.font.family
          font.pixelSize: 11
          Layout.preferredWidth: 38
          Layout.alignment: Qt.AlignVCenter
        }

        ControlButton {
          visible: !root.editing
          buttonWidth: 32
          label: "Top"
          onClicked: root.resetToTop()
        }

        ControlButton {
          visible: !root.editing
          buttonWidth: 26
          fontSize: 12
          label: "⚙"
          active: root.settingsOpen
          onClicked: root.settingsOpen = !root.settingsOpen
        }

        ControlButton {
          visible: root.editing
          enabled: !root.scriptWritePending
          buttonWidth: 42
          label: "Clear"
          onClicked: scriptEditorView.clearEditor()
        }

        ControlButton {
          visible: root.editing
          enabled: !root.scriptWritePending
          buttonWidth: 48
          label: "Cancel"
          onClicked: root.cancelEdit()
        }

        ControlButton {
          enabled: !root.scriptWritePending
          buttonWidth: root.editing && (root.scriptWritePending || root.scriptSaveBlocked || root.scriptSaveNeedsConfirm) ? 68 : 38
          label: root.editing
            ? (root.scriptWritePending
                ? "Saving…"
                : (root.scriptSaveBlocked
                    ? "Loading…"
                    : (root.scriptSaveNeedsConfirm
                        ? (root.overwriteScriptConfirmed ? "Confirm" : "Save…")
                        : "Save")))
            : "Edit"
          active: root.editing
          onClicked: {
            if (root.editing) root.saveScript(scriptEditorView.text)
            else root.enterEditMode()
          }
        }

        ControlButton {
          buttonWidth: 22
          label: "✕"
          onClicked: root.dismiss()
        }
      }

      Rectangle {
        id: progressTrack
        visible: !root.editing
        anchors.top: controls.bottom
        anchors.topMargin: 4
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        height: 2
        radius: 1
        color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08)

        Rectangle {
          height: parent.height
          radius: 1
          color: root.accentCol
          width: {
            const maxY = Math.max(0, scrollFlick.contentHeight - scrollFlick.height)
            if (maxY <= 0) return 0
            return parent.width * Utils.clamp(scrollFlick.contentY / maxY, 0, 1)
          }
        }
      }

      SettingsDrawer {
        id: settingsDrawer
        visible: !root.editing && root.settingsOpen
        anchors.top: progressTrack.bottom
        anchors.topMargin: 6
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        fg: root.fg
        panelWidth: root.panelWidth
        panelHeight: root.panelHeight
        posAnchor: root.posAnchor
        fontSize: root.fontSize
        bgOpacity: root.bgOpacity
        countdownEnabled: root.countdownEnabled
        mirrored: root.mirrored
        showGuide: root.showGuide
        hideInCapture: root.hideInCapture
        pluginVersion: root.pluginVersion
        pinnedMonitor: root.pinnedMonitor
        activeScreenName: root.activeScreenName
        sizePresets: Utils.sizePresets
        placementPresets: Utils.placementPresets
        onSizePresetSelected: function(presetId) { root.applySizePreset(presetId) }
        onPlacementSelected: function(anchorId) { root.applyPlacement(anchorId) }
        onFontSizeDelta: function(delta) { root.setFontSize(root.fontSize + delta) }
        onCycleOpacityRequested: root.cycleOpacity()
        onToggleCountdownRequested: {
          root.countdownEnabled = !root.countdownEnabled
          root.scheduleSaveSettings()
        }
        onToggleMirroredRequested: {
          root.mirrored = !root.mirrored
          root.scheduleSaveSettings()
        }
        onToggleGuideRequested: {
          root.showGuide = !root.showGuide
          root.scheduleSaveSettings()
        }
        onTogglePrivateRequested: root.setHideInCapture(!root.hideInCapture)
        onMonitorSelected: function(monitorName) { root.selectMonitor(monitorName) }
      }

      Rectangle {
        id: readingGuide
        visible: !root.editing && root.showGuide
        anchors.top: root.settingsOpen ? settingsDrawer.bottom : progressTrack.bottom
        anchors.topMargin: 18
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 10
        anchors.rightMargin: 14
        height: Math.round(root.fontSize * 1.35) + 8
        radius: 8
        color: Qt.rgba(root.accentCol.r, root.accentCol.g, root.accentCol.b, root.playing ? 0.10 : 0.05)

        Rectangle {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: 3
          height: parent.height - 8
          radius: 1.5
          color: Qt.rgba(root.accentCol.r, root.accentCol.g, root.accentCol.b, root.playing ? 0.9 : 0.45)
        }
      }

      Flickable {
        id: scrollFlick
        visible: !root.editing
        anchors.top: root.settingsOpen ? settingsDrawer.bottom : progressTrack.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 12
        anchors.leftMargin: 22
        anchors.rightMargin: 18
        anchors.bottomMargin: 16
        anchors.topMargin: 6
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: promptText.height + height * 0.65

        onContentYChanged: {
          if (!scrollTimer.applyingTick) {
            scrollTimer.scrollPos = contentY
          }
        }

        TapHandler {
          onTapped: root.togglePlay()
        }

        WheelHandler {
          acceptedModifiers: Qt.ControlModifier
          onWheel: function(event) {
            root.setFontSize(root.fontSize + (event.angleDelta.y > 0 ? 2 : -2))
            event.accepted = true
          }
        }

        WheelHandler {
          acceptedModifiers: Qt.AltModifier
          onWheel: function(event) {
            root.setBgOpacity(root.bgOpacity + (event.angleDelta.y > 0 ? 0.05 : -0.05))
            event.accepted = true
          }
        }

        Text {
          id: promptText
          y: 14
          width: scrollFlick.width
          textFormat: Text.PlainText
          // Wrap inside long unbroken words too (URLs, identifiers).
          wrapMode: Text.Wrap
          text: root.scriptText
          color: root.fg
          font.family: Commons.Style.font.family
          font.pixelSize: root.fontSize
          font.weight: Font.Medium
          lineHeight: 1.35
          transform: Scale {
            xScale: root.mirrored ? -1 : 1
            origin.x: promptText.width / 2
          }
        }
      }

      Rectangle {
        id: countdownOverlay
        visible: !root.editing && root.countdownValue > 0
        anchors.centerIn: scrollFlick
        width: 64
        height: 64
        radius: 32
        color: Qt.rgba(root.bg.r, root.bg.g, root.bg.b, 0.92)
        border.width: 2
        border.color: root.accentCol

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: String(root.countdownValue)
          color: root.accentCol
          font.family: Commons.Style.font.family
          font.pixelSize: 28
          font.bold: true
        }
      }

      ScriptEditorView {
        id: scriptEditorView
        visible: root.editing
        anchors.top: controls.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        fg: root.fg
        borderCol: root.borderCol
        maxScriptBytes: root.maxScriptBytes
        scriptSaveError: root.scriptSaveError
        scriptSaveBlocked: root.scriptSaveBlocked
        scriptSaveNeedsConfirm: root.scriptSaveNeedsConfirm
        scriptLoaded: root.scriptLoaded
        editorScriptRevision: root.editorScriptRevision
        scriptRevision: root.scriptRevision
        overwriteScriptConfirmed: root.overwriteScriptConfirmed
        scriptWritePending: root.scriptWritePending
        onCancelRequested: root.cancelEdit()
        onSaveRequested: function(text) { root.saveScript(text) }
        onOverwriteConfirmInvalidated: root.overwriteScriptConfirmed = false
      }

      // Visual grip only; pointer handling lives in dragWindow.
      Item {
        id: resizeHandle
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: 18
        height: 18
        opacity: (root.editing || root.settingsOpen)
          ? 0
          : ((dragWindow.mode === "resize" || dragWindow.hoveredResize) ? 0.9 : 0.35)

        Rectangle {
          width: 9
          height: 1.5
          radius: 0.75
          color: root.fg
          rotation: -45
          anchors.centerIn: parent
          anchors.horizontalCenterOffset: 2
          anchors.verticalCenterOffset: 2
        }

        Rectangle {
          width: 5
          height: 1.5
          radius: 0.75
          color: root.fg
          rotation: -45
          anchors.centerIn: parent
          anchors.horizontalCenterOffset: 4
          anchors.verticalCenterOffset: 4
        }
      }

      Timer {
        id: scrollTimer
        interval: 16
        repeat: true
        running: root.opened && root.playing && !root.editing

        property real scrollPos: 0
        property double lastTickMs: 0
        property bool applyingTick: false

        function resetScroll() {
          scrollPos = 0
          applyingTick = true
          scrollFlick.contentY = 0
          applyingTick = false
        }

        onRunningChanged: {
          if (running) {
            scrollPos = scrollFlick.contentY
            lastTickMs = Date.now()
          }
        }

        onTriggered: {
          const now = Date.now()
          const dtSec = Utils.clamp((now - lastTickMs) / 1000.0, 0.001, 0.1)
          lastTickMs = now

          const maxY = Math.max(0, scrollFlick.contentHeight - scrollFlick.height)
          if (scrollPos < maxY) {
            scrollPos = Math.min(maxY, scrollPos + root.scrollSpeed * dtSec)
            applyingTick = true
            scrollFlick.contentY = scrollPos
            applyingTick = false
          } else {
            root.playing = false
          }
        }
      }
    }
  }

  DragStage {
    id: dragWindow
    panelVisible: root.panelVisible
    dragLayerReady: root.dragLayerReady
    activeScreen: root.activeScreen
    editing: root.editing
    settingsOpen: root.settingsOpen
    cardX: root.cardX
    cardY: root.cardY
    cardW: root.cardW
    cardH: root.cardH
    dragStripWidth: controls.x + headerDragSpacer.x + headerDragSpacer.width
    posAnchor: root.posAnchor
    posRelX: root.posRelX
    posRelY: root.posRelY
    edgePad: root.edgePad
    minPanelWidth: root.minPanelWidth
    maxPanelWidth: root.maxPanelWidth
    minPanelHeight: root.minPanelHeight
    maxPanelHeight: root.maxPanelHeight
    onDragStarted: function(x, y, relX, relY) {
      root.posX = x
      root.posY = y
      root.posRelX = relX
      root.posRelY = relY
      root.posAnchor = "custom"
    }
    onDragMoved: function(x, y, relX, relY) {
      root.posX = x
      root.posY = y
      root.posRelX = relX
      root.posRelY = relY
    }
    onResized: function(w, h) {
      root.panelWidth = w
      root.panelHeight = h
    }
    onInteractionEnded: root.scheduleSaveSettings()
  }
}
