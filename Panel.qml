import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import "Model.js" as Model

Panel {
  id: root
  moduleName: "azterisk.display-manager"
  ipcTarget: "azterisk.display-manager"
  manageIpc: false

  property int brightnessPercent: 0
  property int pendingBrightnessPercent: 0
  property bool brightnessSetQueued: false
  property bool brightnessAvailable: false
  property string internalMonitor: ""
  property string externalMonitor: ""
  property string focusedMonitor: ""
  property bool internalEnabled: false
  property bool mirrorEnabled: false
  property string monitorScale: ""
  property var displays: []
  property int enabledDisplayCount: 0
  property real wheelAccumulator: 0

  // Active Monitors, Geometry & Mode State
  property var monitorsList: []
  property string selectedMonitor: ""
  property string primaryMonitor: ""
  property string secondaryMonitor: ""
  property int primaryWidth: 1920
  property int primaryHeight: 1080
  property real primaryScale: 1.0
  property int primaryTransform: 0
  property int secondaryWidth: 1920
  property int secondaryHeight: 1080
  property real secondaryScale: 1.25
  property int secondaryTransform: 0

  // Live Hyprland relative coordinates of secondary display
  property int currentX: 169
  property int currentY: 1080
  property bool isDragging: false
  property bool hasUserPosition: false

  // Maps for per-monitor configurations
  property var scalesMap: ({})
  property var transformsMap: ({})
  property var mirrorMap: ({})
  property var modesMap: ({})
  property var refreshRatesMap: ({})
  property bool autoWorkspaces: true

  // Canvas visual scaling ratio (pixels in canvas per workspace pixel)
  readonly property real canvasRatio: 0.050

  readonly property var scalePresets: ["1", "1.25", "1.5", "1.6", "2", "3", "4"]
  readonly property var scaleValues: {
    for (var i = 0; i < displays.length; i++) {
      var display = displays[i]
      if (display && display.focused)
        return Model.availableScales(scalePresets, display.width, display.height)
    }
    return scalePresets
  }

  readonly property var rotationPresets: [
    { value: 0, label: "0°", desc: "Standard" },
    { value: 1, label: "90°", desc: "Portrait" },
    { value: 2, label: "180°", desc: "Inverted" },
    { value: 3, label: "270°", desc: "Flipped" }
  ]

  readonly property var textSizeStops: [9, 10, 11, 12, 14, 16, 20]
  property int textSizePreviewIndex: -1
  property bool reflowingText: false

  function markReflowing() {
    root.reflowingText = true
    reflowSettle.restart()
  }

  // Effective dimensions in Hyprland workspace taking rotation and scale into account
  readonly property int primaryEffW: (primaryTransform === 1 || primaryTransform === 3 || primaryTransform === 5 || primaryTransform === 7)
    ? Math.round(primaryHeight / primaryScale)
    : Math.round(primaryWidth / primaryScale)
  readonly property int primaryEffH: (primaryTransform === 1 || primaryTransform === 3 || primaryTransform === 5 || primaryTransform === 7)
    ? Math.round(primaryWidth / primaryScale)
    : Math.round(primaryHeight / primaryScale)

  readonly property int secondaryEffW: (secondaryTransform === 1 || secondaryTransform === 3 || secondaryTransform === 5 || secondaryTransform === 7)
    ? Math.round(secondaryHeight / secondaryScale)
    : Math.round(secondaryWidth / secondaryScale)
  readonly property int secondaryEffH: (secondaryTransform === 1 || secondaryTransform === 3 || secondaryTransform === 5 || secondaryTransform === 7)
    ? Math.round(secondaryWidth / secondaryScale)
    : Math.round(secondaryHeight / secondaryScale)

  function isMonitorMirrored(monName) {
    if (!monName) return false
    var target = mirrorMap[monName]
    return target && target !== "none" && target !== "" && target !== "null"
  }

  function getMonitorMirrorTarget(monName) {
    return (mirrorMap && mirrorMap[monName]) ? mirrorMap[monName] : "none"
  }

  function otherMonitors(currentMonName) {
    var list = []
    for (var i = 0; i < monitorsList.length; i++) {
      if (monitorsList[i].name !== currentMonName) {
        list.push(monitorsList[i])
      }
    }
    return list
  }

  function firstOtherMonitor(currentMonName) {
    var list = otherMonitors(currentMonName)
    return list.length > 0 ? list[0].name : ""
  }

  function getMonitorObj(name) {
    for (var i = 0; i < monitorsList.length; i++) {
      if (monitorsList[i].name === name) return monitorsList[i]
    }
    return null
  }

  function getMonitorScale(monName) {
    if (scalesMap && scalesMap[monName] !== undefined) return scalesMap[monName]
    if (monName === primaryMonitor) return primaryScale
    if (monName === secondaryMonitor) return secondaryScale
    for (var i = 0; i < displays.length; i++) {
      if (displays[i].name === monName) return displays[i].scale || 1.0
    }
    return 1.0
  }

  function setScaleForTarget(monName, scaleVal) {
    var s = parseFloat(scaleVal)
    if (!isFinite(s) || s <= 0) return

    var copy = Object.assign({}, scalesMap)
    copy[monName] = s
    scalesMap = copy

    if (monName === primaryMonitor) {
      primaryScale = s
    } else if (monName === secondaryMonitor) {
      secondaryScale = s
    }

    applyLiveMonitor(monName)
  }

  function getMonitorTransform(monName) {
    if (transformsMap && transformsMap[monName] !== undefined) return transformsMap[monName]
    if (monName === primaryMonitor) return primaryTransform
    if (monName === secondaryMonitor) return secondaryTransform
    for (var i = 0; i < displays.length; i++) {
      if (displays[i].name === monName && displays[i].transform !== undefined) return displays[i].transform
    }
    return 0
  }

  function setTransformForTarget(monName, transformVal) {
    var t = Model.normalizeTransform(transformVal)

    var copy = Object.assign({}, transformsMap)
    copy[monName] = t
    transformsMap = copy

    if (monName === primaryMonitor) {
      primaryTransform = t
    } else if (monName === secondaryMonitor) {
      secondaryTransform = t
    }

    applyLiveMonitor(monName)
  }

  function setMonitorMirror(monName, targetName) {
    if (!monName) return
    var copy = Object.assign({}, mirrorMap)
    copy[monName] = targetName || "none"
    mirrorMap = copy

    applyLiveMonitor(monName)
  }

  function setMonitorMode(monName, modeStr) {
    if (!monName || !modeStr) return
    var copy = Object.assign({}, modesMap)
    copy[monName] = modeStr
    modesMap = copy

    applyLiveMonitor(monName)
  }

  // `hyprctl keyword` is rejected under Hyprland's Lua config ("non-legacy
  // parsers"), so live changes go through the hl.monitor eval API.
  function luaStr(v) {
    return '"' + String(v).replace(/[\\"]/g, "\\$&") + '"'
  }

  function hyprMonitorCmd(fields) {
    var parts = []
    for (var k in fields) {
      var v = fields[k]
      parts.push(k + " = " + (typeof v === "string" ? luaStr(v) : String(v)))
    }
    return ["hyprctl", "eval", "hl.monitor({ " + parts.join(", ") + " })"]
  }

  function applyLiveMonitor(monName) {
    if (!monName) return
    var isMirror = isMonitorMirrored(monName)
    if (isMirror) {
      var mirrorTarget = getMonitorMirrorTarget(monName)
      actionProc.command = hyprMonitorCmd({ output: monName, mode: "preferred", position: "auto", scale: 1, mirror: mirrorTarget })
    } else {
      var m = getMonitorObj(monName)
      var modeStr = modesMap[monName] || (m && m.width && m.height ? (m.width + "x" + m.height + "@" + Math.round(m.refreshRate || 60)) : "preferred")
      var scale = getMonitorScale(monName)
      var transform = getMonitorTransform(monName)
      var posX = (monName === primaryMonitor) ? 0 : currentX
      var posY = (monName === primaryMonitor) ? 0 : currentY
      actionProc.command = hyprMonitorCmd({ output: monName, mode: modeStr, position: posX + "x" + posY, scale: Number(scale) || 1, transform: Number(transform) || 0 })
    }
    if (!actionProc.running) actionProc.running = true
  }

  function setPrimaryMonitor(monName) {
    if (!monName || monName === root.primaryMonitor) return

    var oldPrimary = root.primaryMonitor
    var newPrimary = monName

    root.primaryMonitor = newPrimary
    if (root.secondaryMonitor === newPrimary) {
      root.secondaryMonitor = oldPrimary
    }

    // Update geometry dimensions for Primary and Secondary
    for (var i = 0; i < root.monitorsList.length; i++) {
      var m = root.monitorsList[i]
      var isT = (m.transform === 1 || m.transform === 3)
      var nw = (isT && m.width < m.height) ? m.height : m.width
      var nh = (isT && m.width < m.height) ? m.width : m.height

      if (m.name === root.primaryMonitor) {
        root.primaryWidth = nw
        root.primaryHeight = nh
        root.primaryScale = root.getMonitorScale(m.name)
        root.primaryTransform = root.getMonitorTransform(m.name)
      } else if (m.name === root.secondaryMonitor) {
        root.secondaryWidth = nw
        root.secondaryHeight = nh
        root.secondaryScale = root.getMonitorScale(m.name)
        root.secondaryTransform = root.getMonitorTransform(m.name)
      }
    }

    // Apply live in Hyprland
    if (root.primaryMonitor && root.secondaryMonitor) {
      var pMode = modesMap[root.primaryMonitor] || "preferred"
      var sMode = modesMap[root.secondaryMonitor] || "preferred"
      actionProc.command = hyprMonitorCmd({ output: root.primaryMonitor, mode: pMode, position: "0x0", scale: Number(root.primaryScale) || 1, transform: Number(root.primaryTransform) || 0 })
      if (!actionProc.running) actionProc.running = true
    }

    savePositioningToConfig()
  }

  function swapMonitorRoles() {
    if (!root.secondaryMonitor || !root.primaryMonitor) return
    setPrimaryMonitor(root.secondaryMonitor)
  }

  function applyPositioning(newX, newY, notify) {
    hasUserPosition = true
    var fixed = Model.resolveOverlap(newX, newY, primaryEffW, primaryEffH, secondaryEffW, secondaryEffH)
    currentX = fixed.x
    currentY = fixed.y

    if (secondaryMonitor) {
      applyLiveMonitor(secondaryMonitor)
    }
  }

  function savePositioningToConfig() {
    var monitorConfigs = []
    var extendedNames = []

    for (var i = 0; i < monitorsList.length; i++) {
      var m = monitorsList[i]
      var name = m.name
      var isMirror = root.isMonitorMirrored(name)
      var mScale = root.getMonitorScale(name)
      var mTransform = root.getMonitorTransform(name)

      if (isMirror) {
        monitorConfigs.push({
          output: name,
          mode: "preferred",
          position: "auto",
          scale: 1,
          transform: mTransform,
          mirror: root.getMonitorMirrorTarget(name)
        })
      } else {
        extendedNames.push(name)
        var posX = (name === root.primaryMonitor) ? 0 : (name === root.secondaryMonitor ? root.currentX : (m.x !== undefined ? m.x : "auto"))
        var posY = (name === root.primaryMonitor) ? 0 : (name === root.secondaryMonitor ? root.currentY : (m.y !== undefined ? m.y : "auto"))
        var posStr = (posX === "auto" || posY === "auto") ? "auto" : (posX + "x" + posY)
        var modeStr = modesMap[name] || (m.width && m.height ? (m.width + "x" + m.height + "@" + Math.round(m.refreshRate || 60)) : "preferred")
        monitorConfigs.push({
          output: name,
          mode: modeStr,
          position: posStr,
          scale: mScale,
          transform: mTransform,
          mirror: null
        })
      }
    }

    // Always ensure primaryMonitor is first in extendedNames so it receives Workspace 1 (and 3, 5, 7, 9)
    if (root.primaryMonitor && extendedNames.indexOf(root.primaryMonitor) !== -1) {
      extendedNames.splice(extendedNames.indexOf(root.primaryMonitor), 1)
      extendedNames.unshift(root.primaryMonitor)
    }

    // Sort monitorConfigs so primaryMonitor is written first as Display 1, followed by other extended displays, then mirrors
    monitorConfigs.sort(function(a, b) {
      if (a.output === root.primaryMonitor) return -1
      if (b.output === root.primaryMonitor) return 1
      if (a.mirror && !b.mirror) return 1
      if (!a.mirror && b.mirror) return -1
      return 0
    })

    var workspaces = root.autoWorkspaces ? Model.generateWorkspaceAssignments(extendedNames, 10) : []

    var payload = {
      monitors: monitorConfigs,
      workspaces: workspaces,
      manageWorkspaces: root.autoWorkspaces,
      notify: true
    }

    var scriptPath = Quickshell.env("HOME") + "/.config/omarchy/plugins/azterisk.display-manager/scripts/omarchy-display-apply"
    actionProc.command = ["python3", scriptPath, "-j", JSON.stringify(payload)]
    if (!actionProc.running) actionProc.running = true
  }

  function snapToPreset(preset) {
    var x = 0
    var y = 0
    var centerX = Math.round((primaryEffW - secondaryEffW) / 2)
    var centerY = Math.round((primaryEffH - secondaryEffH) / 2)

    if (preset === "bottom-center") {
      x = centerX
      y = primaryEffH
    } else if (preset === "bottom-left") {
      x = 0
      y = primaryEffH
    } else if (preset === "bottom-current") {
      x = 169
      y = primaryEffH
    } else if (preset === "top-center") {
      x = centerX
      y = -secondaryEffH
    } else if (preset === "left-center") {
      x = -secondaryEffW
      y = centerY
    } else if (preset === "right-center") {
      x = primaryEffW
      y = centerY
    } else if (preset === "left-top") {
      x = -secondaryEffW
      y = 0
    } else if (preset === "right-top") {
      x = primaryEffW
      y = 0
    }

    applyPositioning(x, y, true)
  }

  function setBrightness(value) {
    var percent = Model.clampBrightness(value)
    root.brightnessPercent = percent
    root.pendingBrightnessPercent = percent

    if (setBrightnessProc.running) {
      root.brightnessSetQueued = true
      return
    }

    root.brightnessSetQueued = false
    setBrightnessProc.command = ["omarchy-brightness-display", "--no-osd", "--monitor", root.focusedMonitor, percent + "%"]
    setBrightnessProc.running = true
  }

  function showBrightnessOsd(percent) {
    if (!bar || !bar.shell) return
    bar.shell.summon("omarchy.osd", JSON.stringify({
      icon: "brightness",
      value: percent
    }))
  }

  function setTextSize(px) {
    textScaleProc.command = ["omarchy-display-text-size", String(px)]
    if (!textScaleProc.running) textScaleProc.running = true
  }

  function toggleDisplay(name, enabled) {
    if (!name) return
    if (enabled && root.enabledDisplayCount <= 1) return

    actionProc.command = hyprMonitorCmd({ output: name, disabled: enabled ? true : false })
    if (!actionProc.running) actionProc.running = true
  }

  function nearestTextStop(px) {
    var best = 0
    var bestDist = 1e9
    for (var i = 0; i < textSizeStops.length; i++) {
      var d = Math.abs(textSizeStops[i] - px)
      if (d < bestDist) { bestDist = d; best = i }
    }
    return best
  }

  function currentTextIndex() {
    return textSizePreviewIndex >= 0 ? textSizePreviewIndex : nearestTextStop(Style.font.baseSize)
  }

  function effectiveScale(scale) {
    for (var i = 0; i < displays.length; i++) {
      var display = displays[i]
      if (display && display.focused)
        return Model.cleanScale(scale, display.width, display.height)
    }
    return Model.normalizeScale(scale)
  }

  function activeScaleIndex() {
    for (var i = 0; i < displays.length; i++) {
      var display = displays[i]
      if (display && display.focused)
        return Model.matchingScaleIndex(scaleValues, monitorScale, display.width, display.height)
    }
    return -1
  }

  function refresh() {
    stateProc.command = ["omarchy-monitor-state"]
    if (!stateProc.running) stateProc.running = true
    hyprMonitorsProc.command = ["hyprctl", "monitors", "all", "-j"]
    if (!hyprMonitorsProc.running) hyprMonitorsProc.running = true
  }

  Component.onCompleted: {
    refresh()
  }

  onOpenedChanged: {
    if (opened) refresh()
  }

  IpcHandler {
    target: "azterisk.display-manager"
    function open() { root.open() }
    function close() { root.close() }
    function toggle() { root.toggle() }
  }

  Process {
    id: hyprMonitorsProc
    command: ["hyprctl", "monitors", "all", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var mons = JSON.parse(text || "[]")
          root.monitorsList = mons

          var updatedScales = Object.assign({}, root.scalesMap)
          var updatedTransforms = Object.assign({}, root.transformsMap)
          var updatedMirrors = Object.assign({}, root.mirrorMap)
          var updatedModes = Object.assign({}, root.modesMap)
          var updatedRates = Object.assign({}, root.refreshRatesMap)

          var primaryFound = false
          for (var i = 0; i < mons.length; i++) {
            var m = mons[i]
            var name = m.name

            if (updatedScales[name] === undefined && m.scale) {
              updatedScales[name] = m.scale
            }
            if (updatedTransforms[name] === undefined && m.transform !== undefined) {
              updatedTransforms[name] = m.transform
            }
            if (updatedMirrors[name] === undefined) {
              updatedMirrors[name] = (m.mirrorOf && m.mirrorOf !== "none") ? m.mirrorOf : "none"
            }
            if (updatedModes[name] === undefined && m.width && m.height) {
              updatedModes[name] = m.width + "x" + m.height + "@" + Math.round(m.refreshRate || 60)
            }
            if (Array.isArray(m.availableModes)) {
              updatedRates[name] = Model.getRefreshRatesForRes(m.availableModes, m.width, m.height)
            }

            var isT = (m.transform === 1 || m.transform === 3)
            var nativeW = (isT && m.width < m.height) ? m.height : m.width
            var nativeH = (isT && m.width < m.height) ? m.width : m.height

            // Detect primary: monitor with x=0, y=0 (and not mirrored)
            if (!primaryFound && m.x === 0 && m.y === 0 && (!m.mirrorOf || m.mirrorOf === "none")) {
              root.primaryMonitor = name
              root.primaryWidth = nativeW
              root.primaryHeight = nativeH
              if (!root.hasUserPosition) {
                root.primaryScale = m.scale || 1.0
                root.primaryTransform = m.transform || 0
              }
              primaryFound = true
            } else if (name !== root.primaryMonitor && (!root.secondaryMonitor || root.secondaryMonitor === name)) {
              root.secondaryMonitor = name
              root.secondaryWidth = nativeW
              root.secondaryHeight = nativeH
              if (!root.hasUserPosition) {
                root.secondaryScale = m.scale || 1.25
                root.secondaryTransform = m.transform || 0
                root.currentX = m.x
                root.currentY = m.y
              }
            }
          }

          if (!primaryFound && mons.length > 0) {
            root.primaryMonitor = mons[0].name
          }

          if (!root.selectedMonitor) {
            root.selectedMonitor = root.focusedMonitor || (mons.length > 0 ? mons[0].name : "")
          }

          root.scalesMap = updatedScales
          root.transformsMap = updatedTransforms
          root.mirrorMap = updatedMirrors
          root.modesMap = updatedModes
          root.refreshRatesMap = updatedRates
        } catch (e) {
          console.warn("DisplayManager error parsing monitors:", e)
        }
      }
    }
  }

  Process {
    id: stateProc
    command: ["omarchy-monitor-state"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").split("\n")
        var brightness = String(lines[0] || "").trim()
        root.brightnessAvailable = brightness !== "unavailable" && brightness !== ""
        root.brightnessPercent = root.brightnessAvailable ? Math.max(0, Math.min(100, parseInt(brightness, 10))) : 0
        root.internalMonitor = String(lines[1] || "").trim()
        root.externalMonitor = String(lines[2] || "").trim()
        root.internalEnabled = String(lines[3] || "").trim() !== ""
        root.mirrorEnabled = String(lines[4] || "").trim() === root.externalMonitor && root.externalMonitor !== ""
        root.focusedMonitor = String(lines[5] || "").trim()
        if (root.focusedMonitor && !root.selectedMonitor) root.selectedMonitor = root.focusedMonitor
        root.monitorScale = Model.normalizeScale(String(lines[6] || "").trim())
        var parsed = Model.parseDisplays(String(lines[7] || "[]").trim())
        root.displays = parsed.displays
        root.enabledDisplayCount = parsed.enabledDisplayCount
      }
    }
  }

  Process {
    id: setBrightnessProc
    stdout: StdioCollector { waitForEnd: true }
  }

  Process {
    id: actionProc
    stdout: StdioCollector { waitForEnd: true }
    onRunningChanged: if (!running) root.refresh()
  }

  Process {
    id: textScaleProc
    stdout: StdioCollector { waitForEnd: true }
  }

  Timer {
    id: reflowSettle
    interval: 300
    repeat: false
    onTriggered: root.reflowingText = false
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Quickshell.screens.length > 1 ? "󰍺" : "󰍹"
    onPressed: function(b) { root.toggle() }
    onWheelMoved: function(delta) {
      if (!root.brightnessAvailable) return
      var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
      root.wheelAccumulator = wheel.remainder
      if (wheel.steps === 0) return
      root.setBrightness(root.brightnessPercent + wheel.steps * 5)
      root.showBrightnessOsd(root.brightnessPercent)
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(panelColumn.implicitHeight, Style.space(760))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()

      ScrollView {
        id: scrollArea
        anchors.fill: parent
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.vertical.policy: panelColumn.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff

        Column {
          id: panelColumn
          width: scrollArea.availableWidth
          spacing: Style.space(14)

          // ---------- Hero Section ----------
          Item {
            width: parent.width
            implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight)

            Text {
              id: heroIcon
              text: root.displays.length > 1 ? "󰍺" : "󰍹"
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.display
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }

            Column {
              id: heroLabels
              anchors.left: heroIcon.right
              anchors.leftMargin: Style.space(14)
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              Text {
                text: "Display Manager"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
                elide: Text.ElideRight
                width: parent.width
              }

              Text {
                text: "SCREEN POSITIONING & DUAL-MODE CONTROLS"
                color: Color.accent
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1.1
                elide: Text.ElideRight
                width: parent.width
              }
            }
          }

          // ==================== INTERACTIVE DRAG & DROP CANVAS ====================
          PanelSeparator { foreground: root.bar.foreground }

          Item {
            width: parent.width
            implicitHeight: canvasHeader.implicitHeight

            PanelSectionHeader {
              id: canvasHeader
              text: "REARRANGE DISPLAYS"
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              text: root.isMonitorMirrored(root.secondaryMonitor)
                ? "󰍺 Mirror mode active"
                : "Click & drag [2] freely"
              color: Color.accent
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          // Visual Interactive Workspace Canvas
          Rectangle {
            id: canvasArea
            width: parent.width
            height: Style.space(170)
            color: Qt.darker(root.bar.foreground, 8.5)
            radius: Style.space(8)
            border.color: Qt.darker(root.bar.foreground, 3.0)
            border.width: 1
            clip: true

            // Grid background pattern
            Grid {
              anchors.fill: parent
              columns: 14
              spacing: Style.space(24)
              opacity: 0.12
              Repeater {
                model: 70
                Rectangle {
                  width: 2; height: 2; color: root.bar.foreground; radius: 1
                }
              }
            }

            Item {
              id: stage
              anchors.fill: parent

              // Reference Origin for Primary Display
              readonly property real originX: (stage.width - pBox.width) / 2
              readonly property real originY: (stage.height - (pBox.height + sBox.height + 8)) / 2

              // Primary Display Box [1]
              Rectangle {
                id: pBox
                width: root.primaryEffW * root.canvasRatio
                height: root.primaryEffH * root.canvasRatio
                x: stage.originX
                y: stage.originY
                color: Color.accent
                radius: 4
                border.color: Qt.lighter(Color.accent, 1.3)
                border.width: 2

                Column {
                  anchors.centerIn: parent
                  spacing: 1

                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "1"
                    color: "#11111b"
                    font.bold: true
                    font.pixelSize: Style.font.title
                  }

                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.primaryMonitor || "Display 1"
                    color: "#11111b"
                    font.bold: true
                    font.pixelSize: 10
                  }

                  Text {
                    visible: root.primaryTransform !== 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Model.rotationDegrees(root.primaryTransform) + "°"
                    color: "#11111b"
                    font.bold: true
                    font.pixelSize: 8
                    opacity: 0.85
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: { root.selectedMonitor = root.primaryMonitor }
                }
              }

              // Secondary Display Box [2] (Interactive Draggable Item / Mirror Overlay)
              Rectangle {
                id: sBox
                visible: root.displays.length > 1
                width: root.secondaryEffW * root.canvasRatio
                height: root.secondaryEffH * root.canvasRatio
                color: root.isMonitorMirrored(root.secondaryMonitor)
                  ? "#f9e2af"
                  : (sMouse.drag.active ? "#89dceb" : "#a6e3a1")
                radius: 4
                border.color: sMouse.drag.active ? "#ffffff" : Qt.darker(color, 1.3)
                border.width: sMouse.drag.active ? 2 : 1
                z: sMouse.drag.active ? 10 : 1
                opacity: root.isMonitorMirrored(root.secondaryMonitor) ? 0.92 : 1.0

                // Position binding: snaps to primary origin when mirrored
                x: sMouse.drag.active
                  ? x
                  : (root.isMonitorMirrored(root.secondaryMonitor) ? stage.originX + 12 : stage.originX + (root.currentX * root.canvasRatio))
                y: sMouse.drag.active
                  ? y
                  : (root.isMonitorMirrored(root.secondaryMonitor) ? stage.originY + 12 : stage.originY + (root.currentY * root.canvasRatio))

                Column {
                  anchors.centerIn: parent
                  spacing: 1

                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.isMonitorMirrored(root.secondaryMonitor) ? "󰍺 2" : "2"
                    color: "#11111b"
                    font.bold: true
                    font.pixelSize: Style.font.subtitle
                  }

                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.secondaryMonitor || "Display 2"
                    color: "#11111b"
                    font.bold: true
                    font.pixelSize: 9
                  }

                  Text {
                    visible: root.isMonitorMirrored(root.secondaryMonitor)
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Mirror of " + root.getMonitorMirrorTarget(root.secondaryMonitor)
                    color: "#11111b"
                    font.bold: true
                    font.pixelSize: 8
                  }

                  Text {
                    visible: !root.isMonitorMirrored(root.secondaryMonitor) && root.secondaryTransform !== 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Model.rotationDegrees(root.secondaryTransform) + "°"
                    color: "#11111b"
                    font.bold: true
                    font.pixelSize: 8
                    opacity: 0.85
                  }
                }

                MouseArea {
                  id: sMouse
                  anchors.fill: parent
                  enabled: !root.isMonitorMirrored(root.secondaryMonitor)
                  cursorShape: enabled ? Qt.SizeAllCursor : Qt.ArrowCursor
                  drag.target: sBox
                  drag.axis: Drag.XAndYAxis
                  drag.minimumX: stage.originX - ((root.secondaryEffW + 400) * root.canvasRatio)
                  drag.maximumX: stage.originX + ((root.primaryEffW + 400) * root.canvasRatio)
                  drag.minimumY: stage.originY - ((root.secondaryEffH + 400) * root.canvasRatio)
                  drag.maximumY: stage.originY + ((root.primaryEffH + 400) * root.canvasRatio)

                  onPressed: {
                    root.isDragging = true
                    root.selectedMonitor = root.secondaryMonitor
                  }

                  onPositionChanged: {
                    if (drag.active) {
                      var rawHyprX = (sBox.x - stage.originX) / root.canvasRatio
                      var rawHyprY = (sBox.y - stage.originY) / root.canvasRatio
                      var snapped = Model.applySmartSnapping(
                        rawHyprX,
                        rawHyprY,
                        root.primaryEffW,
                        root.primaryEffH,
                        root.secondaryEffW,
                        root.secondaryEffH
                      )
                      root.currentX = snapped.x
                      root.currentY = snapped.y
                    }
                  }

                  onReleased: {
                    root.isDragging = false
                    root.applyPositioning(root.currentX, root.currentY, false)
                  }
                }
              }
            }
          }

          // Active Position & Offset Info
          Rectangle {
            width: parent.width
            height: Style.space(32)
            color: Qt.darker(root.bar.foreground, 7.5)
            radius: 4

            Item {
              anchors.fill: parent
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)

              Text {
                text: root.isMonitorMirrored(root.secondaryMonitor)
                  ? "Mode: Duplicate / Mirroring"
                  : "Position Coordinates:"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                text: root.isMonitorMirrored(root.secondaryMonitor)
                  ? (root.secondaryMonitor + " mirrors " + root.getMonitorMirrorTarget(root.secondaryMonitor))
                  : ("X: " + root.currentX + " px  ·  Y: " + root.currentY + " px")
                color: Color.accent
                font.family: root.bar.fontFamily
                font.bold: true
                font.pixelSize: Style.font.caption
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
              }
            }
          }

          // Quick Snap Presets (visible for extended secondary monitor)
          Row {
            width: parent.width
            spacing: Style.space(6)
            visible: root.displays.length > 1 && !root.isMonitorMirrored(root.secondaryMonitor)

            Button {
              text: "Snap Center"
              width: (parent.width - Style.space(12)) / 3
              fontSize: Style.font.caption
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              bordered: true
              onClicked: root.snapToPreset("bottom-center")
            }

            Button {
              text: "Snap Left (0px)"
              width: (parent.width - Style.space(12)) / 3
              fontSize: Style.font.caption
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              bordered: true
              onClicked: root.snapToPreset("bottom-left")
            }

            Button {
              text: "Bottom Align"
              width: (parent.width - Style.space(12)) / 3
              fontSize: Style.font.caption
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              bordered: true
              onClicked: root.snapToPreset("bottom-current")
            }
          }

          // Side attachment presets (left/right of the primary display)
          Row {
            width: parent.width
            spacing: Style.space(6)
            visible: root.displays.length > 1 && !root.isMonitorMirrored(root.secondaryMonitor)

            Button {
              text: "Attach Left"
              width: (parent.width - Style.space(6)) / 2
              fontSize: Style.font.caption
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              bordered: true
              onClicked: root.snapToPreset("left-top")
            }

            Button {
              text: "Attach Right"
              width: (parent.width - Style.space(6)) / 2
              fontSize: Style.font.caption
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              bordered: true
              onClicked: root.snapToPreset("right-top")
            }
          }

          // ==================== MONITOR SETTINGS TABS ====================
          PanelSeparator { foreground: root.bar.foreground }

          Column {
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              text: "DISPLAY SETTINGS & MODES"
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
            }

            // Monitor Selector Tabs
            Row {
              width: parent.width
              spacing: Style.space(6)
              visible: root.displays.length > 1

              Repeater {
                model: root.displays
                Button {
                  required property var modelData
                  required property int index
                  readonly property bool isPri: modelData.name === root.primaryMonitor
                  readonly property bool isMir: root.isMonitorMirrored(modelData.name)
                  text: (isPri ? "★ [1] " : "☆ [2] ") + modelData.name + (isMir ? " (Mirror)" : "")
                  width: (parent.width - (root.displays.length - 1) * Style.space(6)) / root.displays.length
                  fontSize: Style.font.caption
                  foreground: root.bar.foreground
                  fontFamily: root.bar.fontFamily
                  active: root.selectedMonitor === modelData.name
                  bordered: true
                  onClicked: { root.selectedMonitor = modelData.name }
                }
              }
            }

            // Display Role & Primary Designation Controls
            Row {
              width: parent.width
              spacing: Style.space(6)
              visible: root.displays.length > 1 && !root.isMonitorMirrored(root.selectedMonitor)

              Button {
                text: root.selectedMonitor === root.primaryMonitor
                  ? "★ Display 1 (WS 1, 3, 5...)"
                  : "☆ Set as Display 1 (WS 1, 3, 5...)"
                width: (parent.width - Style.space(6)) / 2
                fontSize: Style.font.caption
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                active: root.selectedMonitor === root.primaryMonitor
                bordered: true
                enabled: root.selectedMonitor !== root.primaryMonitor
                onClicked: { root.setPrimaryMonitor(root.selectedMonitor) }
              }

              Button {
                text: "⇄ Swap Display 1 ⇄ 2"
                width: (parent.width - Style.space(6)) / 2
                fontSize: Style.font.caption
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                bordered: true
                onClicked: { root.swapMonitorRoles() }
              }
            }

            // Mode Selector: Extend vs Duplicate (Mirror)
            Row {
              width: parent.width
              spacing: Style.space(6)
              visible: root.displays.length > 1

              Button {
                text: "󰍹 Extend Desktop"
                width: (parent.width - Style.space(6)) / 2
                fontSize: Style.font.caption
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                active: !root.isMonitorMirrored(root.selectedMonitor)
                bordered: true
                onClicked: root.setMonitorMirror(root.selectedMonitor, "none")
              }

              Button {
                text: "󰍺 Duplicate (Mirror)"
                width: (parent.width - Style.space(6)) / 2
                fontSize: Style.font.caption
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                active: root.isMonitorMirrored(root.selectedMonitor)
                bordered: true
                onClicked: {
                  var target = root.firstOtherMonitor(root.selectedMonitor)
                  if (target) root.setMonitorMirror(root.selectedMonitor, target)
                }
              }
            }

            // Mirror Source Selector (when Mirror mode is active)
            Column {
              visible: root.isMonitorMirrored(root.selectedMonitor)
              width: parent.width
              spacing: Style.space(6)

              Text {
                text: "Duplicate which display on " + root.selectedMonitor + ":"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
              }

              Row {
                width: parent.width
                spacing: Style.space(6)

                Repeater {
                  model: root.otherMonitors(root.selectedMonitor)
                  Button {
                    required property var modelData
                    text: "󰍺 Mirror " + modelData.name
                    width: (parent.width - (root.otherMonitors(root.selectedMonitor).length - 1) * Style.space(6)) / Math.max(1, root.otherMonitors(root.selectedMonitor).length)
                    fontSize: Style.font.caption
                    foreground: root.bar.foreground
                    fontFamily: root.bar.fontFamily
                    active: root.getMonitorMirrorTarget(root.selectedMonitor) === modelData.name
                    bordered: true
                    onClicked: root.setMonitorMirror(root.selectedMonitor, modelData.name)
                  }
                }
              }
            }

            // Refresh Rates (when Extended mode is active)
            Column {
              visible: !root.isMonitorMirrored(root.selectedMonitor) && root.refreshRatesMap[root.selectedMonitor] && root.refreshRatesMap[root.selectedMonitor].length > 1
              width: parent.width
              spacing: Style.space(4)

              Text {
                text: "REFRESH RATE (" + root.selectedMonitor + "):"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
              }

              Row {
                width: parent.width
                spacing: Style.space(6)

                Repeater {
                  model: root.refreshRatesMap[root.selectedMonitor] || []
                  Button {
                    required property var modelData
                    text: modelData.label
                    width: (parent.width - (root.refreshRatesMap[root.selectedMonitor].length - 1) * Style.space(6)) / root.refreshRatesMap[root.selectedMonitor].length
                    fontSize: Style.font.caption
                    foreground: root.bar.foreground
                    fontFamily: root.bar.fontFamily
                    active: root.modesMap[root.selectedMonitor] === modelData.mode
                    bordered: true
                    onClicked: root.setMonitorMode(root.selectedMonitor, modelData.mode)
                  }
                }
              }
            }

            // Display Scale
            Column {
              width: parent.width
              spacing: Style.space(4)

              Text {
                text: "DISPLAY SCALE (" + root.selectedMonitor + "):"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
              }

              Grid {
                id: scaleRow
                width: parent.width
                columns: root.scalePresets.length
                spacing: Style.spacing.xs

                readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

                Repeater {
                  model: root.scalePresets
                  Button {
                    required property string modelData

                    text: modelData + "x"
                    fontSize: Style.font.caption
                    foreground: root.bar.foreground
                    fontFamily: root.bar.fontFamily
                    horizontalPadding: Style.spacing.sm
                    verticalPadding: Style.spacing.controlPaddingY
                    bordered: true
                    width: scaleRow.cellWidth
                    active: Math.abs(root.getMonitorScale(root.selectedMonitor) - parseFloat(modelData)) < 0.05
                    onClicked: root.setScaleForTarget(root.selectedMonitor, modelData)
                  }
                }
              }
            }

            // Display Rotation
            Column {
              width: parent.width
              spacing: Style.space(4)

              Text {
                text: "DISPLAY ROTATION (" + root.selectedMonitor + "):"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
              }

              Grid {
                id: rotationRow
                width: parent.width
                columns: root.rotationPresets.length
                spacing: Style.spacing.xs

                readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

                Repeater {
                  model: root.rotationPresets
                  Button {
                    required property var modelData

                    text: modelData.label
                    fontSize: Style.font.caption
                    foreground: root.bar.foreground
                    fontFamily: root.bar.fontFamily
                    horizontalPadding: Style.spacing.sm
                    verticalPadding: Style.spacing.controlPaddingY
                    bordered: true
                    width: rotationRow.cellWidth
                    active: root.getMonitorTransform(root.selectedMonitor) === modelData.value
                    onClicked: root.setTransformForTarget(root.selectedMonitor, modelData.value)
                  }
                }
              }
            }
          }

          // Workspaces Auto-bind Toggle
          Row {
            width: parent.width
            spacing: Style.space(8)

            Button {
              width: parent.width
              text: root.autoWorkspaces ? "󰄬 Auto-bind Workspaces across Extended Displays" : "󰄱 Auto-bind Workspaces"
              fontSize: Style.font.caption
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              active: root.autoWorkspaces
              bordered: true
              onClicked: { root.autoWorkspaces = !root.autoWorkspaces }
            }
          }

          // Save Layout Action (Non-destructive to monitors.lua)
          Button {
            text: "💾 Save Layout to monitors.lua"
            width: parent.width
            fontSize: Style.font.caption
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            active: true
            bordered: true
            onClicked: root.savePositioningToConfig()
          }

          // ---------- Brightness ----------
          PanelSeparator {
            visible: root.brightnessAvailable
            foreground: root.bar.foreground
          }

          Column {
            visible: root.brightnessAvailable
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              text: "BRIGHTNESS"
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
            }

            PanelSlider {
              width: parent.width
              bar: root.bar
              minimum: 1
              maximum: 100
              step: 1
              integer: true
              value: root.brightnessPercent
              onReleased: function(v) { root.setBrightness(Math.round(v)) }
            }
          }

          // ---------- Text Size ----------
          PanelSeparator { foreground: root.bar.foreground }

          Column {
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              text: "TEXT SIZE"
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
            }

            PanelSlider {
              width: parent.width
              bar: root.bar
              minimum: 0
              maximum: root.textSizeStops.length - 1
              step: 1
              integer: true
              tickCount: root.textSizeStops.length
              value: root.currentTextIndex()
              onReleased: function(v) { root.setTextSize(root.textSizeStops[Math.round(v)]) }
            }
          }

          // ---------- Displays List ----------
          PanelSeparator {
            visible: root.displays.length > 1
            foreground: root.bar.foreground
          }

          Column {
            width: parent.width
            spacing: Style.space(10)
            visible: root.displays.length > 1

            PanelSectionHeader {
              text: "CONNECTED MONITORS"
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
            }

            Repeater {
              model: root.displays
              CursorSurface {
                id: monitorRow
                required property var modelData
                width: panelColumn.width
                implicitHeight: Style.space(34)
                foreground: root.bar.foreground
                fill: Style.hoverFillFor(root.bar.foreground, Color.accent)
                currentFill: Style.selectedFillFor(root.bar.foreground, Color.accent)
                current: modelData && modelData.focused

                Row {
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(6)
                  anchors.rightMargin: Style.space(6)
                  spacing: Style.space(8)

                  Text {
                    text: root.isMonitorMirrored(monitorRow.modelData.name) ? "󰍺" : "󰍹"
                    color: root.bar.foreground
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.title
                    width: Style.space(22)
                    horizontalAlignment: Text.AlignHCenter
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Text {
                    text: monitorRow.modelData.name + (root.isMonitorMirrored(monitorRow.modelData.name) ? " (Mirroring " + root.getMonitorMirrorTarget(monitorRow.modelData.name) + ")" : "") + (monitorRow.modelData.focused ? " · focused" : "")
                    color: root.bar.foreground
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.body
                    elide: Text.ElideRight
                    width: parent.width - Style.space(60)
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Text {
                    text: monitorRow.modelData.enabled ? "󰄬" : ""
                    color: root.bar.foreground
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.subtitle
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.toggleDisplay(monitorRow.modelData.name, monitorRow.modelData.enabled)
                }
              }
            }
          }

          Item {
            width: parent.width
            height: Style.space(6)
          }
        }
      }
    }
  }
}
