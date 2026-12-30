import Quickshell
import QtQuick
import QtQuick.Layouts
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.SystemTray
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import "../theme-switcher"

Scope {
  id: root
  property string font: "JetBrainsMono Nerd Font"
  property bool barVisible: true

  // ---- network picker ----
  property bool netMenuOpen: false
  property var wifiNetworks: []
  property bool wifiRadioOn: true
  property bool wifiScanning: false
  property bool wifiListPending: false
  property real lastWifiScanTime: 0
  property var savedWifiProfiles: []

  property string netError: ""
  property bool wifiConnecting: false
  property bool passwordPromptOpen: false
  property bool connectWithPassword: false
  property string pendingSsid: ""
  property string pendingPassword: ""
  property string passwordText: ""
  property string connectStderr: ""
  property string connectStdout: ""

  // ---- bar style -----------------------------------------------------
  // "strip" : a translucent band flush with the screen edge
  // "pill"  : a square-cornered bar flush with the top and sides
  //
  // The shape is the only choice: the colors come from the theme, and the
  // translucency is a constant, not a setting. The bar has to stay readable
  // over any wallpaper, and a wallpaper has no say in how strong the scrim
  // under it is.
  property string style: "strip"
  readonly property bool strip: style === "strip"
  readonly property int controlRadius: strip ? 12 : 0

  readonly property real scrimAlpha: 0.78
  readonly property real borderAlpha: 0.35

  // The text on the bar carries its own contrast: the bar is a scrim over
  // an arbitrary wallpaper, so the shadow behind it is the bar's own color.
  readonly property color textShadow: Qt.rgba(Theme.bgBase.r, Theme.bgBase.g,
                                               Theme.bgBase.b, 0.6)

  readonly property var styleNames: ["strip", "pill"]

  function setStyle(newStyle) {
    let s = newStyle;
    root.style = root.styleNames.indexOf(s) >= 0 ? s : "strip";
    // Written through a process: a FileView write that lands while the view
    // is still loading gets dropped, and the bar style may not go missing.
    barStateWriter.command = ["sh", "-c",
      "mkdir -p \"$(dirname \"$1\")\" && printf '%s' \"$2\" > \"$1\"",
      "sh", root.barStatePath, JSON.stringify(root.barConfig())];
    barStateWriter.running = true;
  }

  readonly property string barStatePath: (Quickshell.env("QS_CONFIG_DIR") || Quickshell.shellDir) + "/bar.conf"

  Process {
    id: barStateWriter
    running: false
  }

  function barConfig() {
    return { "style": root.style };
  }

  FileView {
    id: barStateFile
    path: root.barStatePath
    blockLoading: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
  }

  readonly property var barState: {
    const t = barStateFile.text();
    if (!t || t.trim() === "") return {};
    try {
      return JSON.parse(t);
    } catch (e) {
      return {};
    }
  }

  onBarStateChanged: {
    const s = root.barState;
    if (!s) return;
    if (s.style) {
      // "43pr" was the old name of the strip style
      const name = s.style === "43pr" ? "strip" : s.style;
      if (root.styleNames.indexOf(name) >= 0) root.style = name;
    }
  }

  function isSecured(security) {
    return !!security && security !== "--" && security.trim() !== "";
  }

  function unescapeNmcli(value) {
    return value.replace(/\\([:\\])/g, "$1");
  }

  function applyWifiList(raw) {
    const bySsid = {};
    for (const line of raw.split("\n")) {
      if (line.trim() === "") continue;
      // nmcli -t output: SSID:SIGNAL:SECURITY (SSID may contain escaped ':')
      const m = line.match(/^(.*):(\d+):(.*)$/);
      if (!m) continue;
      const ssid = root.unescapeNmcli(m[1]);
      if (ssid === "") continue;
      const signal = parseInt(m[2], 10);
      const security = m[3].trim() || "--";
      const existing = bySsid[ssid];
      if (!existing || signal > existing.signal)
        bySsid[ssid] = { ssid: ssid, signal: signal, security: security };
    }
    const list = [];
    for (const key in bySsid) list.push(bySsid[key]);
    list.sort((a, b) => b.signal - a.signal || a.ssid.localeCompare(b.ssid));
    root.wifiNetworks = list;
  }

  function applySavedConnections(raw) {
    const names = [];
    for (const line of raw.split("\n")) {
      if (line.trim() === "") continue;
      const idx = line.lastIndexOf(":");
      if (idx < 0) continue;
      const type = line.slice(idx + 1);
      if (type !== "802-11-wireless" && type !== "wifi") continue;
      const name = root.unescapeNmcli(line.slice(0, idx));
      if (name !== "" && names.indexOf(name) < 0) names.push(name);
    }
    root.savedWifiProfiles = names;
  }

  function refreshWifiNetworks() {
    if (wifiListProc.running) {
      root.wifiListPending = true;
      return;
    }
    wifiListProc.running = true;
  }

  function startWifiScan(force) {
    if (!root.wifiRadioOn || wifiScanProc.running) return;
    const now = Date.now();
    if (!force && now - root.lastWifiScanTime < 5000) return;
    root.lastWifiScanTime = now;
    root.wifiScanning = true;
    wifiScanProc.running = true;
  }

  function toggleWifiRadio() {
    const next = !root.wifiRadioOn;
    root.wifiRadioOn = next;
    if (!next) {
      root.wifiScanning = false;
      root.wifiNetworks = [];
      root.cancelPasswordPrompt();
    }
    wifiRadioProc.command = ["sh", "-c",
      "nmcli radio wifi " + (next ? "on" : "off") + " >/dev/null 2>&1"];
    wifiRadioProc.running = true;
  }

  function openNetworkMenu() {
    root.netMenuOpen = true;
    root.refreshWifiNetworks();
    root.startWifiScan(false);
  }

  function toggleNetworkMenu() {
    if (root.netMenuOpen) {
      root.netMenuOpen = false;
    } else {
      root.openNetworkMenu();
    }
  }

  function openPasswordPrompt(ssid, message) {
    root.pendingSsid = ssid;
    root.passwordText = "";
    root.netError = message || "";
    root.passwordPromptOpen = true;
  }

  function cancelPasswordPrompt() {
    root.passwordPromptOpen = false;
    root.passwordText = "";
    root.netError = "";
    root.pendingSsid = "";
  }

  function selectNetwork(network) {
    if (root.wifiConnecting) return;
    root.netError = "";
    if (!root.isSecured(network.security)) {
      root.connectToNetwork(network.ssid, "");
    } else if (root.savedWifiProfiles.indexOf(network.ssid) >= 0) {
      root.connectToNetwork(network.ssid, "");
    } else {
      root.openPasswordPrompt(network.ssid, "");
    }
  }

  function submitPassword() {
    if (root.passwordText.length === 0 || root.wifiConnecting) return;
    root.connectToNetwork(root.pendingSsid, root.passwordText);
  }

  function connectToNetwork(ssid, password) {
    if (root.wifiConnecting) return;
    const usePassword = password !== "";
    root.connectWithPassword = usePassword;
    root.pendingSsid = ssid;
    root.pendingPassword = password;
    root.netError = "";
    root.connectStderr = "";
    root.connectStdout = "";
    const cmd = ["nmcli", "-w", "20"];
    if (usePassword) cmd.push("--ask");
    cmd.push("device", "wifi", "connect", ssid);
    wifiConnectProc.stdinEnabled = usePassword;
    wifiConnectProc.command = cmd;
    root.wifiConnecting = true;
    wifiConnectProc.running = true;
  }

  function connectionErrorText(raw) {
    if (!raw) return "Connection failed";
    const lines = raw.split("\n").map(line => line.trim()).filter(line => line !== "");
    if (lines.length === 0) return "Connection failed";
    return lines[lines.length - 1].replace(/^Error:\s*/i, "");
  }

  onNetMenuOpenChanged: {
    if (!root.netMenuOpen) {
      root.cancelPasswordPrompt();
      root.netError = "";
    }
  }

  onPasswordPromptOpenChanged: {
    if (root.passwordPromptOpen)
      Qt.callLater(() => passwordInput.forceActiveFocus());
  }

  Process {
    id: wifiRadioProc
    running: false
    onRunningChanged: {
      if (!running && root.wifiRadioOn) radioRefreshTimer.restart();
    }
  }

  Timer {
    id: radioRefreshTimer
    interval: 800
    repeat: false
    onTriggered: {
      root.refreshWifiNetworks();
      root.startWifiScan(true);
    }
  }

  Process {
    id: wifiConnectProc
    running: false
    stdinEnabled: false
    onStarted: {
      if (root.pendingPassword !== "") {
        wifiConnectProc.write(root.pendingPassword + "\n");
        root.pendingPassword = "";
      }
    }
    stdout: StdioCollector {
      onStreamFinished: root.connectStdout = text
    }
    stderr: StdioCollector {
      onStreamFinished: root.connectStderr = text
    }
    onExited: (exitCode, exitStatus) => {
      const wasPassword = root.connectWithPassword;
      const failedSsid = root.pendingSsid;
      root.wifiConnecting = false;
      root.pendingPassword = "";
      if (exitCode === 0) {
        root.passwordPromptOpen = false;
        root.passwordText = "";
        root.netError = "";
        root.pendingSsid = "";
        root.netMenuOpen = false;
        savedConnectionsProc.running = true;
        root.refreshWifiNetworks();
        root.startWifiScan(false);
      } else {
        const message = root.connectionErrorText(root.connectStderr);
        const needsSecret = /secret|password|psk|authentication/i.test(root.connectStderr);
        const entry = root.wifiNetworks.find(n => n.ssid === failedSsid);
        if (!wasPassword && needsSecret && entry && root.isSecured(entry.security) && root.netMenuOpen) {
          root.openPasswordPrompt(failedSsid, "Enter the password to connect.");
        } else {
          root.netError = message;
        }
      }
    }
  }

  Process {
    id: wifiListProc
    running: true
    command: ["nmcli", "-t", "-f", "SSID,SIGNAL,SECURITY", "device", "wifi", "list", "--rescan", "no"]
    stdout: StdioCollector {
      onStreamFinished: root.applyWifiList(text)
    }
    onRunningChanged: {
      if (!running && root.wifiListPending) {
        root.wifiListPending = false;
        root.refreshWifiNetworks();
      }
    }
  }

  Process {
    id: wifiScanProc
    running: false
    // This runs in the background; the menu shows the cached list while it works.
    command: ["nmcli", "-t", "-f", "SSID,SIGNAL,SECURITY", "device", "wifi", "list", "--rescan", "yes"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (text.trim() !== "") root.applyWifiList(text);
      }
    }
    onRunningChanged: {
      if (!running && root.wifiScanning) {
        root.wifiScanning = false;
        wifiRefreshTimer.restart();
      }
    }
  }

  Timer {
    id: wifiRefreshTimer
    interval: 450
    repeat: false
    onTriggered: root.refreshWifiNetworks()
  }

  Process {
    id: savedConnectionsProc
    running: true
    command: ["nmcli", "-t", "-f", "NAME,TYPE", "connection", "show"]
    stdout: StdioCollector {
      onStreamFinished: root.applySavedConnections(text)
    }
  }

  Process {
    id: wifiRadioStateProc
    running: true
    command: ["sh", "-c", "nmcli radio wifi 2>/dev/null"]
    stdout: StdioCollector {
      onStreamFinished: {
        const on = text.trim() !== "disabled";
        root.wifiRadioOn = on;
        if (on) root.startWifiScan(false);
      }
    }
  }

  // Network picker popup (right click on the network icon)
  PanelWindow {
    id: netMenu
    visible: root.netMenuOpen
    focusable: root.netMenuOpen
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.netMenuOpen
      ? WlrKeyboardFocus.OnDemand
      : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    anchors {
      top: true
      right: true
    }
    margins.top: root.strip ? 38 : 42
    margins.right: 10

    implicitWidth: 264
    implicitHeight: netMenuColumn.implicitHeight + 16

    Rectangle {
      anchors.fill: parent
      radius: 10
      color: Theme.bgBase
      border.color: Theme.bgBorder
      border.width: 1

      Column {
        id: netMenuColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 8
        spacing: 2

        Item {
          width: parent.width
          height: 14

          Text {
            anchors.left: parent.left
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            text: root.passwordPromptOpen ? "CONNECT TO WI-FI" : "WI-FI NETWORKS"
            color: Theme.textMuted
            font.pixelSize: 10
            font.family: root.font
            font.bold: true
            font.letterSpacing: 1.2
          }

          Text {
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            visible: root.wifiScanning && !root.passwordPromptOpen
            text: "scanning…"
            color: Theme.textMuted
            font.pixelSize: 10
            font.family: root.font
          }
        }

        Rectangle {
          width: parent.width
          height: 1
          color: Theme.bgBorder
        }

        Repeater {
          model: root.wifiNetworks

          Rectangle {
            required property var modelData
            visible: !root.passwordPromptOpen
            width: netMenuColumn.width
            height: 30
            radius: 6
            opacity: root.wifiConnecting ? 0.5 : 1
            color: netHover.containsMouse ? Theme.bgHover : "transparent"

            RowLayout {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.leftMargin: 6
              anchors.right: parent.right
              anchors.rightMargin: 6
              spacing: 8

              Text {
                text: "󰖩"
                color: Theme.accentGreen
                font.pixelSize: 14
                font.family: root.font
              }

              Text {
                Layout.fillWidth: true
                text: modelData.ssid
                color: Theme.textPrimary
                font.pixelSize: 12
                font.family: root.font
                elide: Text.ElideRight
              }

              Text {
                visible: root.isSecured(modelData.security)
                text: "󰌾"
                color: Theme.textMuted
                font.pixelSize: 11
                font.family: root.font
              }

              Text {
                text: modelData.signal + "%"
                color: Theme.textMuted
                font.pixelSize: 11
                font.family: root.font
              }
            }

            MouseArea {
              id: netHover
              anchors.fill: parent
              hoverEnabled: true
              enabled: !root.wifiConnecting
              cursorShape: Qt.PointingHandCursor
              onClicked: root.selectNetwork(modelData)
            }
          }
        }

        Text {
          text: !root.wifiRadioOn ? "Wi-Fi is off"
              : root.wifiScanning ? "scanning for networks…"
              : "no networks found"
          color: Theme.textMuted
          font.pixelSize: 12
          font.family: root.font
          visible: !root.passwordPromptOpen && root.wifiNetworks.length === 0
          wrapMode: Text.Wrap
          width: parent.width
          leftPadding: 6
          rightPadding: 6
        }

        Text {
          text: root.netError
          color: Theme.accentRed
          font.pixelSize: 11
          font.family: root.font
          visible: !root.passwordPromptOpen && root.netError !== ""
          wrapMode: Text.Wrap
          width: parent.width
          leftPadding: 6
          rightPadding: 6
        }

        Column {
          id: passwordPanel
          visible: root.passwordPromptOpen
          width: netMenuColumn.width
          spacing: 6

          Text {
            width: parent.width
            leftPadding: 6
            rightPadding: 6
            text: root.pendingSsid
            color: Theme.textPrimary
            font.pixelSize: 12
            font.family: root.font
            font.bold: true
            elide: Text.ElideRight
          }

          Rectangle {
            width: parent.width
            height: 30
            radius: 6
            color: Theme.bgSurface
            border.width: 1
            border.color: passwordInput.activeFocus
              ? Theme.accentPrimary
              : Theme.bgBorder

            Text {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.leftMargin: 8
              text: "password"
              visible: root.passwordText.length === 0
              color: Theme.textMuted
              font.pixelSize: 12
              font.family: root.font
            }

            TextInput {
              id: passwordInput
              anchors.fill: parent
              anchors.leftMargin: 8
              anchors.rightMargin: 8
              verticalAlignment: TextInput.AlignVCenter
              color: Theme.textPrimary
              font.pixelSize: 12
              font.family: root.font
              echoMode: TextInput.Password
              passwordCharacter: "•"
              selectByMouse: true
              enabled: !root.wifiConnecting
              focus: root.passwordPromptOpen
              text: root.passwordText
              onTextEdited: root.passwordText = text
              onAccepted: root.submitPassword()
              Keys.onEscapePressed: root.cancelPasswordPrompt()
            }
          }

          Text {
            width: parent.width
            leftPadding: 6
            rightPadding: 6
            text: root.netError
            visible: root.netError !== ""
            color: Theme.accentRed
            font.pixelSize: 11
            font.family: root.font
            wrapMode: Text.Wrap
          }

          Row {
            width: parent.width
            spacing: 6

            Rectangle {
              width: (passwordPanel.width - 6) / 2
              height: 28
              radius: 6
              color: Theme.accentPrimary
              opacity: (root.passwordText.length > 0 && !root.wifiConnecting) ? 1 : 0.5

              Text {
                anchors.centerIn: parent
                text: root.wifiConnecting ? "connecting…" : "connect"
                color: Theme.bgBase
                font.pixelSize: 12
                font.family: root.font
                font.bold: true
              }

              MouseArea {
                anchors.fill: parent
                enabled: root.passwordText.length > 0 && !root.wifiConnecting
                cursorShape: Qt.PointingHandCursor
                onClicked: root.submitPassword()
              }
            }

            Rectangle {
              width: (passwordPanel.width - 6) / 2
              height: 28
              radius: 6
              color: cancelHover.containsMouse ? Theme.bgHover : Theme.bgSurface
              border.width: 1
              border.color: Theme.bgBorder
              opacity: root.wifiConnecting ? 0.5 : 1

              Text {
                anchors.centerIn: parent
                text: "cancel"
                color: Theme.textPrimary
                font.pixelSize: 12
                font.family: root.font
              }

              MouseArea {
                id: cancelHover
                anchors.fill: parent
                hoverEnabled: true
                enabled: !root.wifiConnecting
                cursorShape: Qt.PointingHandCursor
                onClicked: root.cancelPasswordPrompt()
              }
            }
          }
        }

        Rectangle {
          visible: !root.passwordPromptOpen
          width: parent.width
          height: 1
          color: Theme.bgBorder
        }

        Rectangle {
            visible: !root.passwordPromptOpen
            width: netMenuColumn.width
            height: 30
            radius: 6
            color: radioHover.containsMouse ? Theme.bgHover : "transparent"

            Row {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 6
                spacing: 8

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.wifiRadioOn ? "󰖪" : "󰖪"
                    color: root.wifiRadioOn ? Theme.accentGreen : Theme.textMuted
                    font.pixelSize: 14
                    font.family: root.font
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.wifiRadioOn ? "turn Wi-Fi off" : "turn Wi-Fi on"
                    color: Theme.textPrimary
                    font.pixelSize: 12
                    font.family: root.font
                }
            }

            MouseArea {
                id: radioHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleWifiRadio()
            }
        }
      }
    }

    Shortcut {
      sequence: "Escape"
      enabled: root.netMenuOpen && !root.passwordPromptOpen
      onActivated: root.netMenuOpen = false
    }
  }

  HyprlandFocusGrab {
    id: netMenuFocusGrab
    windows: [netMenu]
    active: root.netMenuOpen
    onCleared: root.netMenuOpen = false
  }

  // MPRIS active player
  property var activePlayer: {
    const players = Mpris.players.values;
    if (!players || players.length === 0) return null;
    for (const p of players) {
      if (p.playbackState === MprisPlaybackState.Playing) return p;
    }
    return players[0];
  }

  IpcHandler {
    target: "bar"
    function toggle(): void { root.barVisible = !root.barVisible; }
    function setStyle(value: string): void { root.setStyle(value); }
    function toggleStyle(): void { root.setStyle(root.strip ? "pill" : "strip"); }
    // which style is active
    function style(): string { return root.style; }
    function networkMenu(): void { root.toggleNetworkMenu(); }
  }

  PwObjectTracker {
    objects: [Pipewire.defaultAudioSink]
  }

  // Brightness state
  property real brightnessValue: 0
  property real brightnessMax: 1

  FileView {
    id: brightnessFile
    path: ""
    watchChanges: true
    onFileChanged: brightnessReadProc.running = true
  }

  Process {
    id: brightnessReadProc
    command: ["brightnessctl", "get"]
    running: false
    stdout: StdioCollector {
      onStreamFinished: {
        const val = parseInt(text.trim());
        if (!isNaN(val) && root.brightnessMax > 0)
          root.brightnessValue = val / root.brightnessMax;
      }
    }
  }

  Process {
    id: brightnessSetProc
    running: false
  }

  Process {
    id: backlightDiscovery
    command: ["sh", "-c", "p=$(ls -d /sys/class/backlight/*/brightness 2>/dev/null | head -1); [ -n \"$p\" ] && echo \"$p\" && cat \"${p%brightness}max_brightness\""]
    running: true
    stdout: StdioCollector {
      onStreamFinished: {
        const lines = text.trim().split("\n");
        if (lines.length >= 2) {
          const max = parseInt(lines[1]);
          if (!isNaN(max) && max > 0) root.brightnessMax = max;
          brightnessFile.path = lines[0];
          brightnessReadProc.running = true;
        }
      }
    }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      required property var modelData
      screen: modelData
      visible: root.barVisible

      anchors {
        top: true
        left: true
        right: true
      }

      implicitHeight: root.strip ? 32 : 40
      color: "transparent"

      // The bar surface.
      //
      // The strip is flush with the screen edge and translucent: it is a
      // scrim over the wallpaper, and it carries a hairline so its edge
      // survives any background. The pill is an opaque square bar flush with
      // the top and sides. Both take their colors from the theme.
      Rectangle {
        id: barSurface
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: parent.height
        radius: 0
        color: root.strip
          ? Qt.rgba(Theme.bgBase.r, Theme.bgBase.g, Theme.bgBase.b,
                    root.scrimAlpha)
          : Theme.bgSurface
        border.color: root.strip ? "transparent" : Theme.bgBorder
        border.width: root.strip ? 0 : 1

        Behavior on color { ColorAnimation { duration: 150 } }
      }

      // The hairline under the strip.
      Rectangle {
        visible: root.strip
        anchors.bottom: barSurface.bottom
        anchors.left: barSurface.left
        anchors.right: barSurface.right
        height: 1
        color: Qt.rgba(Theme.bgBorder.r, Theme.bgBorder.g, Theme.bgBorder.b,
                      root.borderAlpha)
      }

      Item {
        id: barRow
        anchors.top: barSurface.top
        anchors.bottom: barSurface.bottom
        anchors.left: barSurface.left
        anchors.right: barSurface.right
        anchors.leftMargin: 10
        anchors.rightMargin: 10

        // Left section: Workspaces + Now Playing.
        // It is clipped and capped at 30% of the bar so it can never grow
        // into the clock.
        Item {
          id: leftArea
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          height: parent.height
          width: Math.min(leftSection.implicitWidth, parent.width * 0.30)
          clip: true

          Row {
            id: leftSection
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

          // Workspaces
          Row {
            spacing: 4

            Repeater {
              model: Hyprland.workspaces

              Rectangle {
                id: wsPill
                required property var modelData
                property bool urgentBlink: false

                Accessible.role: Accessible.Button
                Accessible.name: "Workspace " + modelData.id + (modelData.focused ? ", active" : "") + (modelData.urgent ? ", urgent" : "")

                width: modelData.focused && root.strip ? 32 : 24
                height: 24
                radius: root.controlRadius
                color: modelData.focused ? Theme.accentPrimary :
                       modelData.urgent && urgentBlink ? Theme.accentRed : Theme.bgSurface

                Behavior on color {
                  ColorAnimation { duration: 150 }
                }

                SequentialAnimation {
                  loops: Animation.Infinite
                  running: wsPill.modelData.urgent && !wsPill.modelData.focused

                  PropertyAction { target: wsPill; property: "urgentBlink"; value: true }
                  PauseAnimation { duration: 500 }
                  PropertyAction { target: wsPill; property: "urgentBlink"; value: false }
                  PauseAnimation { duration: 500 }

                  onStopped: wsPill.urgentBlink = false
                }

                Text {
                  anchors.centerIn: parent
                  text: wsPill.modelData.id
                  color: wsPill.modelData.focused ? Theme.bgBase : Theme.textPrimary
                  font.pixelSize: 12
                  font.family: root.font
                  font.bold: wsPill.modelData.focused
                }

                MouseArea {
                  anchors.fill: parent
                  onClicked: wsPill.modelData.activate()
                }

                Behavior on width {
                  NumberAnimation { duration: 150 }
                }
              }
            }
          }

          // Now Playing
          Rectangle {
            height: 24
            width: nowPlayingContent.width + 16
            radius: root.controlRadius
            color: Theme.bgSurface
            visible: root.activePlayer !== null

            Accessible.role: Accessible.Button
            Accessible.name: {
              if (!root.activePlayer) return "No media";
              const artist = root.activePlayer.trackArtist || "";
              const title = root.activePlayer.trackTitle || "";
              return "Now playing: " + (artist ? artist + " - " : "") + title;
            }

            Row {
              id: nowPlayingContent
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.leftMargin: 8
              spacing: 6

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.activePlayer && root.activePlayer.isPlaying ? "󰐊" : "󰏤"
                color: Theme.accentPrimary
                font.pixelSize: 16
                font.family: root.font
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: {
                  if (!root.activePlayer) return "";
                  const artist = root.activePlayer.trackArtist || "";
                  const title = root.activePlayer.trackTitle || "";
                  return artist ? artist + " - " + title : title;
                }
                color: Theme.textPrimary
                font.pixelSize: 12
                font.family: root.font
                elide: Text.ElideRight
                width: Math.min(implicitWidth, 200)
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.activePlayer.togglePlaying()
            }
          }

          // Active window title (the clock owns the center of the bar)
          Text {
            id: windowTitle
            anchors.verticalCenter: parent.verticalCenter
            text: Hyprland.activeToplevel ? Hyprland.activeToplevel.title : ""
            color: Theme.textMuted
            font.pixelSize: 12
            font.family: root.font
            elide: Text.ElideRight
            visible: text !== ""
            width: Math.min(implicitWidth, 220)
          }
          }
        }

        // Center section: 43PR-style clock (bold HH:MM, small seconds, day+date).
        // It is anchored to the centre of the bar itself, so it stays visible
        // no matter how wide the side sections get.
        Item {
          id: centerSection
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.verticalCenter: parent.verticalCenter
          height: parent.height
          width: clockRow.implicitWidth

          Row {
            id: clockRow
            anchors.centerIn: parent
            spacing: 8

            Text {
              Accessible.role: Accessible.StaticText
              Accessible.name: "Clock: " + Time.richDate
              text: Time.richTime
              textFormat: Text.RichText
              color: Theme.textPrimary
              font.pixelSize: 15
              font.family: root.font
              anchors.verticalCenter: parent.verticalCenter
              // the bar is translucent, so the text carries its own contrast
              style: Text.Raised
              styleColor: root.textShadow
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: "•"
              color: Theme.textMuted
              font.pixelSize: 11
              font.family: root.font
              style: Text.Raised
              styleColor: root.textShadow
            }

            Text {
              Accessible.role: Accessible.StaticText
              Accessible.name: "Date: " + text
              text: Time.richDate
              color: Theme.textSecondary
              font.pixelSize: 12
              font.family: root.font
              anchors.verticalCenter: parent.verticalCenter
              style: Text.Raised
              styleColor: root.textShadow
            }
          }
        }

        // Right section: Time + System Info + System Tray.
        // Clipped and capped at 40% of the bar for the same reason.
        Item {
          id: rightArea
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          height: parent.height
          width: Math.min(rightSection.implicitWidth, parent.width * 0.40)
          clip: true

          Row {
            id: rightSection
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

          // Volume
          Rectangle {
            height: 24
            width: volContent.width + 12
            radius: root.controlRadius
            color: Theme.bgSurface

            Accessible.role: Accessible.StaticText
            Accessible.name: {
              const sink = Pipewire.defaultAudioSink;
              if (!sink || !sink.audio) return "Volume";
              if (sink.audio.muted) return "Volume: muted";
              return "Volume: " + Math.round(sink.audio.volume * 100) + "%";
            }

            Row {
              id: volContent
              anchors.centerIn: parent
              spacing: 6

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: {
                  const sink = Pipewire.defaultAudioSink;
                  if (!sink || !sink.audio || sink.audio.muted || sink.audio.volume <= 0) return "󰖁";
                  if (sink.audio.volume < 0.33) return "󰕿";
                  if (sink.audio.volume < 0.66) return "󰖀";
                  return "󰕾";
                }
                color: {
                  const sink = Pipewire.defaultAudioSink;
                  if (!sink || !sink.audio || sink.audio.muted) return Theme.textMuted;
                  return Theme.accentPrimary;
                }
                font.pixelSize: 16
                font.family: root.font
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: {
                  const sink = Pipewire.defaultAudioSink;
                  if (!sink || !sink.audio) return "–";
                  if (sink.audio.muted) return "Mute";
                  return Math.round(sink.audio.volume * 100) + "%";
                }
                color: Theme.textPrimary
                font.pixelSize: 12
                font.family: root.font
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              acceptedButtons: Qt.LeftButton
              onClicked: {
                const sink = Pipewire.defaultAudioSink;
                if (sink && sink.audio) sink.audio.muted = !sink.audio.muted;
              }
              onWheel: (wheel) => {
                const sink = Pipewire.defaultAudioSink;
                if (!sink || !sink.audio) return;
                const delta = wheel.angleDelta.y > 0 ? 0.05 : -0.05;
                sink.audio.volume = Math.max(0, Math.min(1.5, sink.audio.volume + delta));
              }
            }
          }

          // Brightness
          Rectangle {
            height: 24
            width: brightContent.width + 12
            radius: root.controlRadius
            color: Theme.bgSurface
            visible: brightnessFile.path !== ""

            Accessible.role: Accessible.StaticText
            Accessible.name: "Brightness: " + Math.round(root.brightnessValue * 100) + "%"

            Row {
              id: brightContent
              anchors.centerIn: parent
              spacing: 6

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "󰃠"
                color: Theme.accentOrange
                font.pixelSize: 16
                font.family: root.font
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Math.round(root.brightnessValue * 100) + "%"
                color: Theme.textPrimary
                font.pixelSize: 12
                font.family: root.font
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onWheel: (wheel) => {
                brightnessSetProc.command = wheel.angleDelta.y > 0
                  ? ["brightnessctl", "set", "5%+"]
                  : ["brightnessctl", "set", "5%-"];
                brightnessSetProc.running = true;
              }
            }
          }

          // System Info
          Row {
            id: sysInfo

            readonly property color batteryColor: {
              if (SystemInfo.batteryCharging) return Theme.accentGreen;
              if (SystemInfo.batteryLevelRaw > 20) return Theme.batteryGood;
              if (SystemInfo.batteryLevelRaw > 10) return Theme.batteryWarning;
              return Theme.batteryCritical;
            }

            spacing: 4

            // CPU
            Rectangle {
              height: 24
              width: cpuContent.width + 12
              radius: root.controlRadius
              color: Theme.bgSurface
              Accessible.role: Accessible.StaticText
              Accessible.name: "CPU: " + SystemInfo.cpuUsage

              Row {
                id: cpuContent
                anchors.centerIn: parent
                spacing: 6

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: "󰻠"
                  color: Theme.accentOrange
                  font.pixelSize: 16
                  font.family: root.font
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: SystemInfo.cpuUsage
                  color: Theme.textPrimary
                  font.pixelSize: 12
                  font.family: root.font
                }
              }
            }

            // Network
            Rectangle {
              id: netButton
              height: 24
              width: netContent.width + 12
              radius: root.controlRadius
              color: root.netMenuOpen ? Theme.bgHover : Theme.bgSurface
              Accessible.role: Accessible.StaticText
              Accessible.name: {
                if (SystemInfo.networkType === "ethernet") return "Network: Ethernet"
                if (SystemInfo.networkType === "wifi") return "Network: WiFi " + SystemInfo.networkInfo
                return "Network: Disconnected"
              }

              Row {
                id: netContent
                anchors.centerIn: parent
                spacing: 6

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: {
                    if (SystemInfo.networkType === "ethernet") return "󰈀"
                    if (SystemInfo.networkType === "wifi") return "󰖩"
                    return "󰖪"
                  }
                  color: SystemInfo.networkType === "disconnected" ? Theme.textMuted : Theme.accentGreen
                  font.pixelSize: 16
                  font.family: root.font
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: SystemInfo.networkInfo
                  color: Theme.textPrimary
                  font.pixelSize: 12
                  font.family: root.font
                }
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton

                // left click: toggle the wifi radio
                onClicked: mouse => {
                  if (mouse.button === Qt.LeftButton) {
                    root.toggleWifiRadio();
                  } else if (mouse.button === Qt.RightButton) {
                    root.toggleNetworkMenu();
                  }
                }
              }
            }

            // Battery (hidden on machines without one)
            Rectangle {
              height: 24
              width: battContent.width + 12
              radius: root.controlRadius
              color: Theme.bgSurface
              visible: SystemInfo.batteryPresent
              Accessible.role: Accessible.StaticText
              Accessible.name: "Battery: " + SystemInfo.batteryLevel

              Row {
                id: battContent
                anchors.centerIn: parent
                spacing: 6

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: SystemInfo.batteryIcon
                  color: sysInfo.batteryColor
                  font.pixelSize: 16
                  font.family: root.font
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: SystemInfo.batteryLevel
                  color: Theme.textPrimary
                  font.pixelSize: 12
                  font.family: root.font
                }
              }
            }

            // Temperature
            // Rectangle {
            //   height: 24
            //   width: tempContent.width + 12
            //   radius: 12
            //   color: Theme.bgSurface
            //   Accessible.role: Accessible.StaticText
            //   Accessible.name: "Temperature: " + SystemInfo.temperature
            //
            //   Row {
            //     id: tempContent
            //     anchors.centerIn: parent
            //     spacing: 6
            //
            //     Text {
            //       anchors.verticalCenter: parent.verticalCenter
            //       text: "󰔏"
            //       color: Theme.accentRed
            //       font.pixelSize: 16
            //       font.family: root.font
            //     }
            //     Text {
            //       anchors.verticalCenter: parent.verticalCenter
            //       text: SystemInfo.temperature
            //       color: Theme.textPrimary
            //       font.pixelSize: 12
            //       font.family: root.font
            //     }
            //   }
            // }
          }

          // System Tray
          // There's an issue that some tray not display correctly.
          // https://github.com/quickshell-mirror/quickshell/issues/26
          // https://github.com/quickshell-mirror/quickshell/pull/777
          Rectangle {
            implicitHeight: 24
            implicitWidth: trayIcons.implicitWidth + 4
            radius: root.controlRadius
            color: Theme.bgSurface

            RowLayout {
              id: trayIcons
              anchors.centerIn: parent
              spacing: 2

              Repeater {
                model: SystemTray.items

                MouseArea {
                  id: trayDelegate
                  required property SystemTrayItem modelData

                  Accessible.role: Accessible.Button
                  Accessible.name: modelData.tooltipTitle || modelData.title || "System tray item"

                  Layout.preferredWidth: 24
                  Layout.preferredHeight: 24

                  acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

                  onClicked: (mouse) => {
                    if (mouse.button === Qt.LeftButton) {
                      modelData.activate()
                    } else if (mouse.button === Qt.RightButton) {
                      if (modelData.hasMenu) {
                        menuAnchor.open()
                      }
                    } else if (mouse.button === Qt.MiddleButton) {
                      modelData.secondaryActivate()
                    }
                  }

                  IconImage {
                    anchors.centerIn: parent
                    source: trayDelegate.modelData.icon
                    implicitSize: 16
                  }

                  QsMenuAnchor {
                    id: menuAnchor
                    menu: trayDelegate.modelData.menu

                    anchor.window: trayDelegate.QsWindow.window
                    anchor.adjustment: PopupAdjustment.Flip
                    anchor.onAnchoring: {
                      const window = trayDelegate.QsWindow.window;
                      const widgetRect = window.contentItem.mapFromItem(
                        trayDelegate, 0, trayDelegate.height,
                        trayDelegate.width, trayDelegate.height);
                      menuAnchor.anchor.rect = widgetRect;
                    }
                  }
                }
              }
            }
          }
        }
        }
      }

    }
  }
}
