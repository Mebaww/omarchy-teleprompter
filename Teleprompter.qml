pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons as Commons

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
  readonly property int stageW: dragStage.width > 0 ? dragStage.width : (activeScreen ? activeScreen.width : 1366)
  readonly property int stageH: dragStage.height > 0 ? dragStage.height : (activeScreen ? activeScreen.height : 768)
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
    if (stageInput.mode === "drag" && root.posX >= 0) return root.clamp(root.posX, 0, maxX)
    if (root.posRelX >= 0) return root.clamp(Math.round(root.posRelX * maxX), 0, maxX)
    return root.posX >= 0 ? root.clamp(root.posX, 0, maxX) : Math.round(maxX / 2)
  }
  property int cardY: {
    const maxY = Math.max(0, stageH - cardH)
    if (root.posAnchor === "top-left" || root.posAnchor === "top-center" || root.posAnchor === "top-right") return Math.min(maxY, topPad)
    if (root.posAnchor === "bottom-left" || root.posAnchor === "bottom-center" || root.posAnchor === "bottom-right") return Math.max(0, maxY - edgePad)
    if (root.posAnchor === "center") return Math.round(maxY / 2)
    if (stageInput.mode === "drag" || root.posRelY < 0) return root.clamp(root.posY, 0, maxY)
    return root.clamp(Math.round(root.posRelY * maxY), 0, maxY)
  }

  Behavior on cardX {
    enabled: root.layoutTransitionsReady && stageInput.mode === ""
    NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Commons.Style.easeOut }
  }
  Behavior on cardY {
    enabled: root.layoutTransitionsReady && stageInput.mode === ""
    NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Commons.Style.easeOut }
  }
  Behavior on cardW {
    enabled: root.layoutTransitionsReady && stageInput.mode !== "resize"
    NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Commons.Style.easeOut }
  }
  Behavior on cardH {
    enabled: root.layoutTransitionsReady && stageInput.mode !== "resize"
    NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Commons.Style.easeOut }
  }

  readonly property var sizePresets: [
    { id: "S", alias: "compact", w: 520, h: 155 },
    { id: "M", alias: "medium",  w: 660, h: 200 },
    { id: "L", alias: "large",   w: 860, h: 275 },
    { id: "W", alias: "wide",    w: 1000, h: 190 }
  ]

  readonly property var placementPresets: [
    { id: "top-left",      label: "↖" },
    { id: "top-center",    label: "↑" },
    { id: "top-right",     label: "↗" },
    { id: "center",        label: "◎" },
    { id: "bottom-left",   label: "↙" },
    { id: "bottom-center", label: "↓" },
    { id: "bottom-right",  label: "↘" }
  ]

  property string scriptPath: Quickshell.env("HOME") + "/.local/state/omarchy/teleprompter.txt"
  property string settingsPath: Quickshell.env("HOME") + "/.local/state/omarchy/teleprompter-settings.json"
  // Bound file reads so a giant state file cannot exhaust the shell's memory or
  // stall text layout. Scripts over this size are truncated when read.
  readonly property int maxScriptBytes: 131072
  readonly property int maxSettingsBytes: 65536
  property bool scriptReadPending: false
  property bool scriptTruncated: false
  property bool overwriteScriptConfirmed: false
  property string scriptText: "I was doing research\nwith like ten tabs open the other day.\n\nI wanted to close everything,\nbut I couldn't\nbecause I needed all of them again later.\n\nSo I added session saving to Recall —\nmy smart bookmark tool\nthat syncs across every device.\n\nOne click saves the whole browser session.\n\nI can close everything,\nkeep my browser clean,\nand jump right back in where I left off.\n\nAnd the best part?\nI can pull up that exact same session\non any of my devices."

  readonly property color bg: Commons.Color.menu.background
  readonly property color fg: Commons.Color.menu.text
  readonly property color borderCol: Commons.Color.menu.border
  readonly property color accentCol: Commons.Color.accent !== undefined ? Commons.Color.accent : "#89b4fa"

  component ControlButton: Rectangle {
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
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: btn.clicked()
    }
  }

  // Watches and writes the script, but never loads it into memory directly.
  // Content is read through a bounded `head` process below.
  FileView {
    id: scriptFile
    path: root.scriptPath
    watchChanges: true
    preload: false
    onFileChanged: root.loadScript()
  }

  Process {
    id: scriptReader
    command: ["head", "-c", String(root.maxScriptBytes + 1), "--", root.scriptPath]
    stdout: StdioCollector { id: scriptReaderOut; waitForEnd: true }

    onExited: function(exitCode) {
      if (exitCode === 0) {
        const content = String(scriptReaderOut.text || "")
        const bytes = scriptReaderOut.data ? scriptReaderOut.data.byteLength : 0
        root.scriptTruncated = bytes > root.maxScriptBytes
        root.overwriteScriptConfirmed = false
        if (content.length > 0) {
          root.scriptText = content.length > root.maxScriptBytes
            ? content.slice(0, root.maxScriptBytes)
            : content
        }
        if (root.scriptTruncated) {
          console.warn("Teleprompter: script file exceeded " + root.maxScriptBytes + " bytes and was truncated")
        }
      }
      if (root.scriptReadPending) {
        root.scriptReadPending = false
        Qt.callLater(function() { root.loadScript() })
      }
    }
  }

  // Writer only; reading goes through the bounded processes below.
  FileView {
    id: settingsFile
    path: root.settingsPath
    preload: false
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

    onRunningChanged: {
      if (!running && !root.settingsLoaded && !settingsReader.running) {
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
      // Only parse a complete, size-limited file; never a truncated one.
      if (exitCode === 0 && bytes > 0 && bytes <= root.maxSettingsBytes) {
        const raw = String(settingsReaderOut.text || "")
        if (raw && raw.trim().length > 0) {
          try {
            const data = JSON.parse(raw)
            if (typeof data.scrollSpeed === "number") root.scrollSpeed = root.clamp(Math.round(data.scrollSpeed), root.minSpeed, root.maxSpeed)
            if (typeof data.fontSize === "number") root.fontSize = root.clamp(Math.round(data.fontSize), root.minFontSize, root.maxFontSize)
            if (typeof data.bgOpacity === "number") root.bgOpacity = root.clamp(data.bgOpacity, root.minOpacity, root.maxOpacity)
            if (typeof data.panelWidth === "number") root.panelWidth = root.clamp(Math.round(data.panelWidth), root.minPanelWidth, root.maxPanelWidth)
            if (typeof data.panelHeight === "number") root.panelHeight = root.clamp(Math.round(data.panelHeight), root.minPanelHeight, root.maxPanelHeight)
            if (typeof data.posAnchor === "string") root.posAnchor = data.posAnchor
            if (typeof data.posRelX === "number" && data.posRelX >= 0) root.posRelX = root.clamp(data.posRelX, 0, 1)
            if (typeof data.posRelY === "number" && data.posRelY >= 0) root.posRelY = root.clamp(data.posRelY, 0, 1)
            if (typeof data.posX === "number" && data.posX >= 0) root.posX = Math.round(data.posX)
            if (typeof data.posY === "number" && data.posY >= 0) root.posY = Math.round(data.posY)
            if (typeof data.pinnedMonitor === "string") root.pinnedMonitor = data.pinnedMonitor
            if (typeof data.monitorLayouts === "object" && data.monitorLayouts !== null) root.monitorLayouts = data.monitorLayouts
            if (typeof data.mirrored === "boolean") root.mirrored = data.mirrored
            if (typeof data.countdownEnabled === "boolean") root.countdownEnabled = data.countdownEnabled
            if (typeof data.showGuide === "boolean") root.showGuide = data.showGuide
            // Honor an explicitly saved Private preference even when the file
            // predates the current schema. Files that never stored the setting
            // fall back to the documented default (Private off).
            const hasSavedPrivate = typeof data.hideInCapture === "boolean"
            if (hasSavedPrivate) root.hideInCapture = data.hideInCapture
            else root.hideInCapture = false
            parsed = true
          } catch (e) {}
        }
      } else if (bytes > root.maxSettingsBytes) {
        console.warn("Teleprompter: settings file exceeded " + root.maxSettingsBytes + " bytes and was ignored")
      }
      if (parsed) {
        root.finishSettingsLoad(true)
      } else {
        console.warn("Teleprompter: settings could not be read safely; keeping Private enabled")
        root.finishSettingsLoad(false)
      }
    }

    // Fallback for a process that fails to start (never emits exited).
    onRunningChanged: {
      if (!running && !root.settingsLoaded) {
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

  Timer {
    id: saveSettingsTimer
    interval: 300
    repeat: false
    onTriggered: {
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
    function setPrivate(enabled: string): void { root.setHideInCapture(enabled === "true") }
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

  function clamp(value, minVal, maxVal) {
    return Math.max(minVal, Math.min(maxVal, value))
  }

  function loadScript() {
    if (scriptReader.running) {
      root.scriptReadPending = true
      return
    }
    scriptReader.running = true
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
    if (typeof entry.panelWidth === "number") root.panelWidth = clamp(Math.round(entry.panelWidth), root.minPanelWidth, root.maxPanelWidth)
    if (typeof entry.panelHeight === "number") root.panelHeight = clamp(Math.round(entry.panelHeight), root.minPanelHeight, root.maxPanelHeight)
    if (typeof entry.posAnchor === "string") root.posAnchor = entry.posAnchor
    if (typeof entry.posRelX === "number" && entry.posRelX >= 0) root.posRelX = clamp(entry.posRelX, 0, 1)
    if (typeof entry.posRelY === "number" && entry.posRelY >= 0) root.posRelY = clamp(entry.posRelY, 0, 1)
    root.posX = -1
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
    const clamped = clamp(Math.round(nextSpeed), root.minSpeed, root.maxSpeed)
    if (root.scrollSpeed !== clamped) {
      root.scrollSpeed = clamped
      scheduleSaveSettings()
    }
  }

  function setFontSize(nextSize) {
    const clamped = clamp(Math.round(nextSize), root.minFontSize, root.maxFontSize)
    if (root.fontSize !== clamped) {
      root.fontSize = clamped
      scheduleSaveSettings()
    }
  }

  function setBgOpacity(nextOpacity) {
    const clamped = clamp(Math.round(nextOpacity * 100) / 100, root.minOpacity, root.maxOpacity)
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
    for (let i = 0; i < root.sizePresets.length; i++) {
      const entry = root.sizePresets[i]
      if (entry.id === preset || entry.alias === preset) {
        root.panelWidth = clamp(entry.w, root.minPanelWidth, root.maxPanelWidth)
        root.panelHeight = clamp(entry.h, root.minPanelHeight, root.maxPanelHeight)
        scheduleSaveSettings()
        return
      }
    }
  }

  function applyPlacement(anchor) {
    for (let i = 0; i < root.placementPresets.length; i++) {
      if (root.placementPresets[i].id === anchor) {
        root.posAnchor = anchor
        scheduleSaveSettings()
        return
      }
    }
  }

  function formatDuration(seconds) {
    const s = Math.max(0, Math.round(seconds))
    const m = Math.floor(s / 60)
    const rem = s % 60
    return m > 0 ? (m + "m " + (rem < 10 ? "0" : "") + rem + "s") : (rem + "s")
  }

  function wordCount(text) {
    const s = String(text || "")
    let count = 0
    let inWord = false
    for (let i = 0; i < s.length; i++) {
      const c = s.charCodeAt(i)
      const isSpace = c === 32 || c === 9 || c === 10 || c === 13 || c === 11 || c === 12 || c === 0x00A0
      if (isSpace) {
        inWord = false
      } else if (!inWord) {
        count += 1
        inWord = true
      }
    }
    return count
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
      startPlayback()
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
    stopPlayback()
    root.settingsOpen = false
    root.overwriteScriptConfirmed = false
    scriptEditor.text = root.scriptText
    root.editing = true
    Qt.callLater(function() { scriptEditor.forceActiveFocus() })
  }

  function cancelEdit() {
    root.overwriteScriptConfirmed = false
    root.editing = false
  }

  function saveScript(newText) {
    // Never silently replace an oversized original with the truncated prefix
    // that was loaded into the editor. The first Save arms confirmation.
    if (root.scriptTruncated && !root.overwriteScriptConfirmed) {
      root.overwriteScriptConfirmed = true
      return
    }
    const text = String(newText || "")
    const bounded = text.length > root.maxScriptBytes ? text.slice(0, root.maxScriptBytes) : text
    if (bounded.trim().length > 0) {
      root.scriptText = bounded
      scriptFile.setText(bounded)
      // Only clear the boundary state when the file was actually replaced.
      root.scriptTruncated = false
    }
    root.overwriteScriptConfirmed = false
    root.editing = false
    scrollTimer.resetScroll()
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
            ? ("⠿ Edit (" + root.wordCount(scriptEditor.text) + "w)")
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
            return "~" + root.formatDuration(remPx / Math.max(1, root.scrollSpeed))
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

          readonly property real ratio: root.clamp((root.scrollSpeed - root.minSpeed) / (root.maxSpeed - root.minSpeed), 0, 1)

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
              const localX = root.clamp(mouseX - track.x, 0, track.width)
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
          buttonWidth: 42
          label: "Clear"
          onClicked: {
            scriptEditor.text = ""
            scriptEditor.forceActiveFocus()
          }
        }

        ControlButton {
          visible: root.editing
          buttonWidth: 48
          label: "Cancel"
          onClicked: root.cancelEdit()
        }

        ControlButton {
          buttonWidth: root.editing && root.scriptTruncated ? 52 : 38
          label: root.editing
            ? (root.scriptTruncated
                ? (root.overwriteScriptConfirmed ? "Confirm" : "Save…")
                : "Save")
            : "Edit"
          active: root.editing
          onClicked: {
            if (root.editing) root.saveScript(scriptEditor.text)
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
            return parent.width * root.clamp(scrollFlick.contentY / maxY, 0, 1)
          }
        }
      }

      ColumnLayout {
        id: settingsDrawer
        visible: !root.editing && root.settingsOpen
        anchors.top: progressTrack.bottom
        anchors.topMargin: 6
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 4

        RowLayout {
          Layout.fillWidth: true
          spacing: 4

          Text {
            textFormat: Text.PlainText
            text: "Size"
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.55)
            font.family: Commons.Style.font.family
            font.pixelSize: 10
            Layout.preferredWidth: 26
          }

          Repeater {
            model: root.sizePresets
            delegate: ControlButton {
              id: sizeBtn
              required property var modelData
              buttonWidth: 24
              label: sizeBtn.modelData.id
              active: root.panelWidth === sizeBtn.modelData.w && root.panelHeight === sizeBtn.modelData.h
              onClicked: root.applySizePreset(sizeBtn.modelData.id)
            }
          }

          Item { Layout.preferredWidth: 6 }

          Text {
            textFormat: Text.PlainText
            text: "Place"
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.55)
            font.family: Commons.Style.font.family
            font.pixelSize: 10
            Layout.preferredWidth: 28
          }

          Repeater {
            model: root.placementPresets
            delegate: ControlButton {
              id: placeBtn
              required property var modelData
              buttonWidth: 24
              label: placeBtn.modelData.label
              active: root.posAnchor === placeBtn.modelData.id
              onClicked: root.applyPlacement(placeBtn.modelData.id)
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
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.55)
            font.family: Commons.Style.font.family
            font.pixelSize: 10
            Layout.preferredWidth: 26
          }

          ControlButton { buttonWidth: 26; label: "A-"; onClicked: root.setFontSize(root.fontSize - 2) }
          Text {
            textFormat: Text.PlainText
            text: root.fontSize + "px"
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.75)
            font.family: Commons.Style.font.family
            font.pixelSize: 10
            horizontalAlignment: Text.AlignHCenter
            Layout.preferredWidth: 28
          }
          ControlButton { buttonWidth: 26; label: "A+"; onClicked: root.setFontSize(root.fontSize + 2) }

          Item { Layout.preferredWidth: 6 }

          Text {
            textFormat: Text.PlainText
            text: "Bg"
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.55)
            font.family: Commons.Style.font.family
            font.pixelSize: 10
          }
          ControlButton { buttonWidth: 36; label: Math.round(root.bgOpacity * 100) + "%"; onClicked: root.cycleOpacity() }

          Item { Layout.preferredWidth: 6 }

          ControlButton {
            buttonWidth: 34
            label: "3s"
            active: root.countdownEnabled
            onClicked: {
              root.countdownEnabled = !root.countdownEnabled
              root.scheduleSaveSettings()
            }
          }

          ControlButton {
            buttonWidth: 44
            label: "Mirror"
            active: root.mirrored
            onClicked: {
              root.mirrored = !root.mirrored
              root.scheduleSaveSettings()
            }
          }

          ControlButton {
            buttonWidth: 40
            label: "Guide"
            active: root.showGuide
            onClicked: {
              root.showGuide = !root.showGuide
              root.scheduleSaveSettings()
            }
          }

          ControlButton {
            buttonWidth: 46
            label: "Private"
            active: root.hideInCapture
            onClicked: root.setHideInCapture(!root.hideInCapture)
          }

          Item { Layout.fillWidth: true }

          Text {
            textFormat: Text.PlainText
            text: "v" + root.pluginVersion
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.4)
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
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.55)
            font.family: Commons.Style.font.family
            font.pixelSize: 10
            Layout.preferredWidth: 26
          }

          ControlButton {
            buttonWidth: 36
            label: "Auto"
            active: root.pinnedMonitor === ""
            onClicked: root.selectMonitor("auto")
          }

          Repeater {
            model: Quickshell.screens
            delegate: ControlButton {
              id: screenBtn
              required property var modelData
              readonly property string screenName: String(screenBtn.modelData.name || "")
              buttonWidth: Math.max(42, screenName.length * 7 + 14)
              label: screenName
              active: root.pinnedMonitor === screenName || (root.pinnedMonitor === "" && root.activeScreenName === screenName)
              onClicked: root.selectMonitor(screenName)
            }
          }

          Item { Layout.fillWidth: true }
        }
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
          wrapMode: Text.WordWrap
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

      Rectangle {
        id: editorWarning
        visible: root.editing && root.scriptTruncated
        anchors.top: controls.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: 6
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        height: visible ? 40 : 0
        radius: 6
        color: Qt.rgba(0.95, 0.65, 0.2, 0.18)
        border.width: 1
        border.color: Qt.rgba(0.95, 0.65, 0.2, 0.45)

        Text {
          anchors.fill: parent
          anchors.margins: 7
          verticalAlignment: Text.AlignVCenter
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: root.overwriteScriptConfirmed
            ? "Press Save again to overwrite the original file and discard its unseen remainder."
            : "This file is larger than " + Math.round(root.maxScriptBytes / 1024)
              + " KiB. Only the first part is shown; saving replaces the original."
          color: root.fg
          font.family: Commons.Style.font.family
          font.pixelSize: 10
        }
      }

      ScrollView {
        visible: root.editing
        anchors.top: editorWarning.visible ? editorWarning.bottom : controls.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 12
        anchors.bottomMargin: 16
        anchors.topMargin: 6
        clip: true

        TextArea {
          id: scriptEditor
          color: root.fg
          font.family: Commons.Style.font.family
          font.pixelSize: 14
          wrapMode: TextEdit.Wrap
          padding: 10
          selectByMouse: true
          onTextChanged: {
            if (text.length > root.maxScriptBytes) {
              const capped = text.slice(0, root.maxScriptBytes)
              const pos = Math.min(cursorPosition, capped.length)
              text = capped
              cursorPosition = pos
            }
            // Any edit re-arms the oversized-script confirmation so it always
            // reflects the exact text the user is about to write.
            if (root.overwriteScriptConfirmed) root.overwriteScriptConfirmed = false
          }
          background: Rectangle {
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.06)
            border.width: 1
            border.color: Qt.rgba(root.borderCol.r, root.borderCol.g, root.borderCol.b, 0.35)
            radius: 8
          }
          Keys.onEscapePressed: root.cancelEdit()
          Keys.onPressed: function(event) {
            if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_S || event.key === Qt.Key_Return)) {
              event.accepted = true
              // Key repeat must not double-fire Save and bypass the oversized
              // script confirmation.
              if (event.isAutoRepeat) return
              root.saveScript(scriptEditor.text)
            }
          }
        }
      }

      // Visual grip only; pointer handling lives in dragWindow.
      Item {
        id: resizeHandle
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: 18
        height: 18
        opacity: (stageInput.mode === "resize" || stageInput.hoveredResize) ? 0.9 : 0.35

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
          const dtSec = root.clamp((now - lastTickMs) / 1000.0, 0.001, 0.1)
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

  // Stationary, fully transparent helper layer without no_screen_share that catches
  // only the header drag strip and resize corner so moving `panel` never causes pointer oscillation.
  PanelWindow {
    id: dragWindow
    visible: root.panelVisible && root.dragLayerReady
    screen: root.activeScreen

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
      item: root.panelVisible ? dragZoneProxy : null
      Region { item: root.panelVisible ? resizeZoneProxy : null }
    }

    Item {
      id: dragStage
      anchors.fill: parent

      Item {
        id: dragZoneProxy
        x: root.cardX
        y: root.cardY
        width: Math.max(100, controls.x + headerDragSpacer.x + headerDragSpacer.width)
        height: 42
      }

      Item {
        id: resizeZoneProxy
        x: root.cardX + root.cardW - 20
        y: root.cardY + root.cardH - 20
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
          if (inResizeZone(mouse.x, mouse.y)) {
            mode = "resize"
            startCursor = Qt.point(mouse.x, mouse.y)
            startCardSize = Qt.size(root.cardW, root.cardH)
          } else if (inDragZone(mouse.x, mouse.y)) {
            mode = "drag"
            startCursor = Qt.point(mouse.x, mouse.y)
            startCardPos = Qt.point(root.cardX, root.cardY)
            root.posX = root.cardX
            root.posY = root.cardY
            const maxX = Math.max(1, dragStage.width - root.cardW)
            const maxY = Math.max(1, dragStage.height - root.cardH)
            root.posRelX = root.clamp(root.cardX / maxX, 0, 1)
            root.posRelY = root.clamp(root.cardY / maxY, 0, 1)
            root.posAnchor = "custom"
          } else {
            mode = ""
            mouse.accepted = false
          }
        }

        onPositionChanged: function(mouse) {
          if (!pressed || mode === "") return
          if (mode === "drag") {
            const maxX = Math.max(0, dragStage.width - root.cardW)
            const maxY = Math.max(0, dragStage.height - root.cardH)
            const nextX = root.clamp(Math.round(startCardPos.x + (mouse.x - startCursor.x)), 0, maxX)
            const nextY = root.clamp(Math.round(startCardPos.y + (mouse.y - startCursor.y)), 0, maxY)
            root.posX = nextX
            root.posY = nextY
            root.posRelX = maxX > 0 ? (nextX / maxX) : 0.5
            root.posRelY = maxY > 0 ? (nextY / maxY) : 0
          } else if (mode === "resize") {
            const screenMaxW = Math.max(240, dragStage.width - root.cardX)
            const screenMaxH = Math.max(110, dragStage.height - root.cardY)
            root.panelWidth = root.clamp(Math.round(startCardSize.width + (mouse.x - startCursor.x)), Math.min(root.minPanelWidth, screenMaxW), Math.min(root.maxPanelWidth, screenMaxW))
            root.panelHeight = root.clamp(Math.round(startCardSize.height + (mouse.y - startCursor.y)), Math.min(root.minPanelHeight, screenMaxH), Math.min(root.maxPanelHeight, screenMaxH))
          }
        }

        onReleased: {
          if (mode !== "") root.scheduleSaveSettings()
          mode = ""
        }
        onCanceled: {
          if (mode !== "") root.scheduleSaveSettings()
          mode = ""
        }
      }
    }
  }
}
