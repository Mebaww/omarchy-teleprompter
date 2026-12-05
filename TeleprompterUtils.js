.pragma library

var sizePresets = [
  { id: "S", alias: "compact", w: 520, h: 155 },
  { id: "M", alias: "medium",  w: 660, h: 200 },
  { id: "L", alias: "large",   w: 860, h: 275 },
  { id: "W", alias: "wide",    w: 1000, h: 190 }
]

var placementPresets = [
  { id: "top-left",      label: "↖" },
  { id: "top-center",    label: "↑" },
  { id: "top-right",     label: "↗" },
  { id: "center",        label: "◎" },
  { id: "bottom-left",   label: "↙" },
  { id: "bottom-center", label: "↓" },
  { id: "bottom-right",  label: "↘" }
]

function clamp(value, minVal, maxVal) {
  return Math.max(minVal, Math.min(maxVal, value))
}

function isPlainObject(value) {
  return typeof value === "object" && value !== null && !Array.isArray(value)
}

function hasOwn(obj, key) {
  return Object.prototype.hasOwnProperty.call(obj, key)
}

function isPlacementAnchor(value) {
  if (value === "custom") return true
  for (let i = 0; i < placementPresets.length; i++) {
    if (placementPresets[i].id === value) return true
  }
  return false
}

function utf8ByteLength(value) {
  const s = String(value || "")
  let bytes = 0
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i)
    if (c < 0x80) {
      bytes += 1
    } else if (c < 0x800) {
      bytes += 2
    } else if (c >= 0xD800 && c <= 0xDBFF) {
      bytes += 4
      i += 1
    } else {
      bytes += 3
    }
  }
  return bytes
}

function truncateToUtf8Bytes(value, maxBytes) {
  const s = String(value || "")
  let bytes = 0
  let i = 0
  while (i < s.length) {
    const c = s.charCodeAt(i)
    let charBytes = 3
    let step = 1
    if (c < 0x80) {
      charBytes = 1
    } else if (c < 0x800) {
      charBytes = 2
    } else if (c >= 0xD800 && c <= 0xDBFF && i + 1 < s.length) {
      const next = s.charCodeAt(i + 1)
      if (next >= 0xDC00 && next <= 0xDFFF) {
        charBytes = 4
        step = 2
      }
    }
    if (bytes + charBytes > maxBytes) break
    bytes += charBytes
    i += step
  }
  return s.slice(0, i)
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

function settingsAreValid(data) {
  if (!isPlainObject(data)) return false
  const numberFields = [
    "scrollSpeed", "fontSize", "bgOpacity", "panelWidth", "panelHeight",
    "posRelX", "posRelY", "posX", "posY", "settingsVersion"
  ]
  for (let i = 0; i < numberFields.length; i++) {
    const key = numberFields[i]
    if (hasOwn(data, key) && (typeof data[key] !== "number" || !isFinite(data[key]))) return false
  }
  const stringFields = ["posAnchor", "pinnedMonitor"]
  for (let i = 0; i < stringFields.length; i++) {
    const key = stringFields[i]
    if (hasOwn(data, key) && typeof data[key] !== "string") return false
  }
  const boolFields = ["mirrored", "countdownEnabled", "showGuide", "hideInCapture"]
  for (let i = 0; i < boolFields.length; i++) {
    const key = boolFields[i]
    if (hasOwn(data, key) && typeof data[key] !== "boolean") return false
  }
  if (hasOwn(data, "monitorLayouts")) {
    if (!isPlainObject(data.monitorLayouts)) return false
    const names = Object.keys(data.monitorLayouts)
    for (let i = 0; i < names.length; i++) {
      if (!isPlainObject(data.monitorLayouts[names[i]])) return false
    }
  }
  return true
}
