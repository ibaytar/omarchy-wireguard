import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "ibaytar.wireguard"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string iconRefresh: "\u{F0450}"
  readonly property string iconCopy: "\u{F018F}"
  readonly property string importCommand: "nmcli connection import type wireguard file ~/wg0.conf"

  property bool popupOpen: false
  property bool refreshing: false
  property bool loaded: false
  property var profiles: []
  property var deviceIps: ({})
  property string busyUuid: ""
  property string busyAction: ""
  property string lastError: ""
  property string lastActiveUuid: ""
  property bool copiedHint: false

  property string _listOut: ""
  property string _listErr: ""
  property string _devOut: ""
  property string _actionErr: ""
  property string _profilesSig: "[]"
  property var _disconnectQueue: []

  readonly property int activeCount: {
    var count = 0
    for (var i = 0; i < profiles.length; i++) {
      if (profiles[i].isActive) count++
    }
    return count
  }
  readonly property bool anyActive: activeCount > 0
  readonly property string firstActiveName: {
    for (var i = 0; i < profiles.length; i++) {
      if (profiles[i].isActive) return String(profiles[i].name || "")
    }
    return ""
  }

  readonly property color popupText: Commons.Color.popups.text
  readonly property color popupDim: Util.alpha(Commons.Color.popups.text, 0.62)
  readonly property color popupFaint: Util.alpha(Commons.Color.popups.text, 0.35)
  readonly property color popupAccent: Commons.Color.accent
  readonly property color popupError: Commons.Color.urgent

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function close() {
    popupOpen = false
  }

  function sanitizeTooltip(value) {
    return String(value || "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/[\r\n\t]+/g, " ")
      .slice(0, 120)
  }

  function isValidUuid(value) {
    return /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/.test(String(value || ""))
  }

  function splitNmcliTerseLine(line) {
    var fields = []
    var current = ""
    var escaped = false
    for (var i = 0; i < line.length; i++) {
      var ch = line.charAt(i)
      if (escaped) {
        current += ch
        escaped = false
      } else if (ch === "\\") {
        escaped = true
      } else if (ch === ":") {
        fields.push(current)
        current = ""
      } else {
        current += ch
      }
    }
    if (escaped) current += "\\"
    fields.push(current)
    return fields
  }

  function parseDeviceIps(raw) {
    var map = {}
    var blocks = String(raw || "").split(/\r?\n\s*\r?\n/)
    for (var i = 0; i < blocks.length; i++) {
      var lines = blocks[i].split(/\r?\n/)
      var dev = ""
      var ip = ""
      for (var j = 0; j < lines.length; j++) {
        var line = lines[j].trim()
        if (!line) continue
        var sep = line.indexOf(":")
        if (sep < 0) continue
        var key = line.slice(0, sep)
        var val = line.slice(sep + 1)
        if (key === "GENERAL.DEVICE") {
          dev = val.replace(/\\:/g, ":").replace(/\\\\/g, "\\")
        } else if (key.indexOf("IP4.ADDRESS") === 0 && ip === "") {
          ip = val.replace(/\\:/g, ":").replace(/\\\\/g, "\\").slice(0, 64)
        }
      }
      if (dev !== "" && ip !== "") map[dev] = ip
    }
    deviceIps = map
  }

  function parseProfiles(raw) {
    var next = []
    var lines = String(raw || "").split(/\r?\n/)
    var maxItems = 64
    for (var i = 0; i < lines.length && next.length < maxItems; i++) {
      var line = lines[i]
      if (!line) continue
      var cols = splitNmcliTerseLine(line)
      if (cols.length < 5) continue
      var type = cols[2]
      if (type !== "wireguard") continue
      var name = String(cols[0] || "").slice(0, 128)
      var uuid = String(cols[1] || "")
      if (!isValidUuid(uuid)) continue
      var device = String(cols[3] || "").slice(0, 64)
      var connState = String(cols[4] || "")
      var isActive = connState === "activated"
      if (isActive) lastActiveUuid = uuid
      next.push({
        name: name,
        uuid: uuid,
        device: device,
        connState: connState,
        isActive: isActive,
        ip: (isActive && device && deviceIps[device]) ? String(deviceIps[device]) : ""
      })
    }

    // Keep profile order stable when toggling on/off.
    next.sort(function(a, b) {
      var byName = a.name.toLowerCase().localeCompare(b.name.toLowerCase())
      if (byName !== 0) return byName
      return a.uuid.localeCompare(b.uuid)
    })

    var sig = JSON.stringify(next)
    if (sig !== _profilesSig) {
      _profilesSig = sig
      profiles = next
    }
    loaded = true
  }

  function refresh() {
    if (refreshing || listProcess.running || devProcess.running) return
    refreshing = true
    _listOut = ""
    _listErr = ""
    _devOut = ""
    devProcess.command = ["nmcli", "-t", "-f", "GENERAL.DEVICE,IP4.ADDRESS", "device", "show"]
    devProcess.running = true
  }

  function runToggle(uuid, connect) {
    if (!isValidUuid(uuid) || actionProcess.running) return
    lastError = ""
    busyUuid = uuid
    busyAction = connect ? "up" : "down"
    _actionErr = ""
    actionProcess.command = ["nmcli", "connection", connect ? "up" : "down", "uuid", uuid]
    actionProcess.running = true
  }

  function quickToggle() {
    if (actionProcess.running) return
    if (profiles.length === 0) {
      popupOpen = true
      return
    }
    var i
    if (anyActive) {
      for (i = 0; i < profiles.length; i++) {
        if (profiles[i].isActive) {
          runToggle(profiles[i].uuid, false)
          return
        }
      }
    }
    if (lastActiveUuid !== "") {
      for (i = 0; i < profiles.length; i++) {
        if (profiles[i].uuid === lastActiveUuid) {
          runToggle(profiles[i].uuid, true)
          return
        }
      }
    }
    runToggle(profiles[0].uuid, true)
  }

  function disconnectAll() {
    if (actionProcess.running) return
    var queue = []
    for (var i = 0; i < profiles.length; i++) {
      if (profiles[i].isActive && isValidUuid(profiles[i].uuid)) {
        queue.push(profiles[i].uuid)
      }
    }
    if (queue.length === 0) return
    var first = queue.shift()
    _disconnectQueue = queue
    runToggle(first, false)
  }

  function copyImportCommand() {
    if (copyProcess.running) return
    copyProcess.command = ["wl-copy", "--", root.importCommand]
    copyProcess.running = true
  }

  onPopupOpenChanged: {
    if (popupOpen) {
      copiedHint = false
      refresh()
    }
  }

  Component.onCompleted: {
    refresh()
  }

  Timer {
    id: pollTimer
    interval: root.popupOpen ? 5000 : 15000
    repeat: true
    running: true
    onTriggered: {
      if (!actionProcess.running) root.refresh()
    }
  }

  Timer {
    id: copiedResetTimer
    interval: 1800
    repeat: false
    onTriggered: root.copiedHint = false
  }

  Process {
    id: devProcess
    running: false
    command: []
    stdout: StdioCollector { id: devStdout; waitForEnd: true; onStreamFinished: root._devOut = text }
    onExited: function(exitCode) {
      if (exitCode === 0) root.parseDeviceIps(devStdout.text || root._devOut || "")
      listProcess.command = ["nmcli", "-t", "-f", "NAME,UUID,TYPE,DEVICE,STATE", "connection", "show"]
      listProcess.running = true
    }
  }

  Process {
    id: listProcess
    running: false
    command: []
    stdout: StdioCollector { id: listStdout; waitForEnd: true; onStreamFinished: root._listOut = text }
    stderr: StdioCollector { id: listStderr; waitForEnd: true; onStreamFinished: root._listErr = text }
    onExited: function(exitCode) {
      root.refreshing = false
      if (exitCode === 0) {
        root.parseProfiles(listStdout.text || root._listOut || "")
      } else {
        root.loaded = true
        var err = String(listStderr.text || root._listErr || "").trim()
        root.lastError = err !== "" ? err.slice(0, 200) : strings.t("error.nmcliFailed")
      }
    }
  }

  Process {
    id: actionProcess
    running: false
    command: []
    stderr: StdioCollector { id: actionStderr; waitForEnd: true; onStreamFinished: root._actionErr = text }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        var err = String(actionStderr.text || root._actionErr || "").trim()
        root.lastError = err !== "" ? err.slice(0, 220) : strings.t("error.toggleFailed")
      } else {
        root.lastError = ""
      }
      root.busyUuid = ""
      root.busyAction = ""
      if (exitCode === 0 && root._disconnectQueue.length > 0) {
        var remaining = root._disconnectQueue.slice()
        var nextUuid = remaining.shift()
        root._disconnectQueue = remaining
        root.runToggle(nextUuid, false)
        return
      }
      root._disconnectQueue = []
      root.refresh()
    }
  }

  Process {
    id: copyProcess
    running: false
    command: []
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root.copiedHint = true
        copiedResetTimer.restart()
      }
    }
  }

  component PlainText: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    color: root.popupText
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    tooltipText: root.anyActive
      ? strings.t("tooltip.connected").arg(root.sanitizeTooltip(root.firstActiveName))
      : (root.profiles.length > 0 ? strings.t("tooltip.disconnected") : strings.t("tooltip.empty"))
    iconComponent: Component {
      Item {
        WireGuardIcon {
          x: (parent.width - width) / 2
          y: (parent.height - height) / 2
          iconSize: button.iconSize + 3
          color: {
            var base = root.bar ? root.bar.barForeground : Commons.Color.foreground
            return root.anyActive ? base : Qt.darker(base, 1.7)
          }
        }
      }
    }
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.quickToggle()
      } else if (mouseButton === Qt.MiddleButton) {
        root.refresh()
      } else {
        root.popupOpen = !root.popupOpen
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(310))
    contentHeight: popup.fittedContentHeight(cardColumn.implicitHeight)

    Column {
      id: cardColumn
      width: parent.width
      spacing: Style.space(10)

      // Header
      Item {
        width: parent.width
        height: Math.max(headerLeft.implicitHeight, refreshBtn.implicitHeight)

        Row {
          id: headerLeft
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          WireGuardIcon {
            iconSize: Style.font.iconLarge + 2
            color: root.anyActive ? root.popupText : root.popupDim
            anchors.verticalCenter: parent.verticalCenter
          }

          Column {
            spacing: Style.space(1)
            anchors.verticalCenter: parent.verticalCenter

            PlainText {
              text: strings.t("title")
              font.pixelSize: Style.font.subtitle
              font.bold: true
              color: root.popupText
            }

            PlainText {
              text: root.busyAction === "up"
                ? strings.t("status.connecting")
                : root.busyAction === "down"
                  ? strings.t("status.disconnecting")
                  : root.anyActive
                    ? strings.tn("status.activeCount", root.activeCount).arg(Commons.I18n.formatNumber(root.activeCount))
                    : (root.profiles.length > 0 ? strings.t("status.disconnected") : strings.t("status.empty"))
              font.pixelSize: Style.font.caption
              color: root.anyActive ? root.popupAccent : root.popupDim
            }
          }
        }

        Button {
          id: refreshBtn
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          iconText: root.iconRefresh
          iconSize: Style.font.iconSmall
          iconSpinning: root.refreshing
          horizontalPadding: Style.space(6)
          verticalPadding: Style.space(4)
          tooltipText: strings.t("tooltip.refresh")
          onClicked: root.refresh()
        }
      }

      PanelSeparator {
        width: parent.width
      }

      // Error notice
      BorderSurface {
        visible: root.lastError !== ""
        width: parent.width
        radius: Style.cornerRadius
        color: Util.alpha(root.popupError, 0.12)
        borderSpec: Border.flat(Util.alpha(root.popupError, 0.35), 1)
        padding: Style.space(8)

        PlainText {
          width: parent.width - Style.space(16)
          wrapMode: Text.Wrap
          text: root.lastError
          font.pixelSize: Style.font.caption
          color: root.popupError
        }
      }

      // Empty state
      Column {
        visible: root.profiles.length === 0
        width: parent.width
        spacing: Style.space(8)

        PlainText {
          width: parent.width
          text: strings.t("empty.heading")
          font.pixelSize: Style.font.body
          font.bold: true
          color: root.popupText
        }

        PlainText {
          width: parent.width
          wrapMode: Text.Wrap
          text: strings.t("empty.body")
          font.pixelSize: Style.font.bodySmall
          color: root.popupDim
        }

        BorderSurface {
          width: parent.width
          radius: Style.cornerRadius
          color: Util.alpha(root.popupText, 0.06)
          borderSpec: Border.flat(Util.alpha(root.popupText, 0.12), 1)
          padding: Style.space(8)

          PlainText {
            width: parent.width - Style.space(16)
            wrapMode: Text.WrapAnywhere
            text: root.importCommand
            font.pixelSize: Style.font.caption
            color: root.popupText
          }
        }

        Button {
          text: root.copiedHint ? strings.t("empty.copied") : strings.t("empty.copy")
          iconText: root.iconCopy
          iconSize: Style.font.iconSmall
          bordered: true
          onClicked: root.copyImportCommand()
        }
      }

      // Profile list
      Flickable {
        visible: root.profiles.length > 0
        width: parent.width
        height: Math.min(profileList.implicitHeight, Style.space(260))
        contentWidth: width
        contentHeight: profileList.implicitHeight
        clip: true
        interactive: contentHeight > height

        Column {
          id: profileList
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: root.profiles

            delegate: BorderSurface {
              required property var modelData
              readonly property bool rowBusy: root.busyUuid === modelData.uuid
              readonly property bool rowActive: modelData.isActive

              width: profileList.width
              height: rowInner.implicitHeight + Style.space(14)
              radius: Style.cornerRadius
              color: rowActive
                ? Util.alpha(root.popupAccent, 0.11)
                : (rowMouse.containsMouse ? Util.alpha(root.popupText, 0.06) : Util.alpha(root.popupText, 0.03))
              borderSpec: Border.flat(
                rowActive ? Util.alpha(root.popupAccent, 0.4) : Util.alpha(root.popupText, 0.1),
                1
              )

              Behavior on color {
                ColorAnimation { duration: Style.duration(140) }
              }

              MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: root.busyUuid === "" ? Qt.PointingHandCursor : Qt.BusyCursor
                onClicked: root.runToggle(modelData.uuid, !modelData.isActive)
              }

              Item {
                id: rowInner
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                implicitHeight: Math.max(rowMeta.implicitHeight, rowSwitch.implicitHeight)

                Rectangle {
                  id: statusDot
                  width: Style.space(7)
                  height: width
                  radius: width / 2
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  color: rowActive ? root.popupAccent : root.popupFaint
                }

                Column {
                  id: rowMeta
                  anchors.left: statusDot.right
                  anchors.leftMargin: Style.space(9)
                  anchors.right: rowSwitch.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)

                  PlainText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: modelData.name
                    font.pixelSize: Style.font.body
                    font.bold: rowActive
                    color: root.popupText
                  }

                  PlainText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: rowBusy
                      ? (root.busyAction === "up" ? strings.t("row.connecting") : strings.t("row.disconnecting"))
                      : rowActive
                        ? (modelData.ip !== "" ? (modelData.device + " · " + modelData.ip) : (modelData.device || strings.t("row.active")))
                        : strings.t("row.inactive")
                    font.pixelSize: Style.font.caption
                    color: rowActive ? root.popupAccent : root.popupDim
                  }
                }

                ToggleSwitch {
                  id: rowSwitch
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  checked: rowActive
                  busy: rowBusy
                  interactive: false
                  foreground: root.popupText
                  accent: root.popupAccent
                }
              }
            }
          }
        }
      }

      // Footer action when multiple tunnels are active
      Item {
        visible: root.activeCount > 1
        width: parent.width
        height: disconnectAllBtn.implicitHeight

        Button {
          id: disconnectAllBtn
          anchors.right: parent.right
          text: strings.t("action.disconnectAll")
          fontSize: Style.font.bodySmall
          bordered: true
          onClicked: root.disconnectAll()
        }
      }
    }
  }
}
