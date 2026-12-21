import Quickshell
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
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
  property var theme: Theme
  property string font: "JetBrainsMono Nerd Font"
  property bool barVisible: true

  // ---- network picker ----
  property bool netMenuOpen: false
  property var wifiNetworks: []
  property bool wifiRadioOn: true

  // ---- bar style -----------------------------------------------------
  // "strip" : a translucent band flush with the screen edge
  // "pill"  : a floating bar with rounded corners
  //
  // The shape is the only choice: the colors come from the theme, and the
  // translucency is a constant, not a setting. The bar has to stay readable
  // over any wallpaper, and a wallpaper has no say in how strong the scrim
  // under it is.
  property string style: "strip"
  readonly property bool strip: style === "strip"

  readonly property real scrimAlpha: 0.78
  readonly property real borderAlpha: 0.35

  // The text on the bar carries its own contrast: the bar is a scrim over
  // an arbitrary wallpaper, so the shadow behind it is the bar's own color.
  readonly property color textShadow: Qt.rgba(root.theme.bgBase.r, root.theme.bgBase.g,
                                               root.theme.bgBase.b, 0.6)

  readonly property var styleNames: ["strip", "pill"]

  function setStyle(newStyle) {
    // "43pr" was the old name of the strip style
    let s = newStyle;
    if (s === "43pr") s = "strip";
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

  function toggleWifiRadio() {
    const next = !root.wifiRadioOn;
    wifiRadioProc.command = ["sh", "-c",
      "nmcli radio wifi " + (next ? "on" : "off") + " >/dev/null 2>&1"];
    wifiRadioProc.running = true;
    root.wifiRadioOn = next;
  }

  function refreshWifiNetworks() {
    wifiListProc.running = true;
  }

  function connectToNetwork(ssid) {
    wifiConnectProc.command = ["sh", "-c",
      "nmcli device wifi connect \"$1\" >/dev/null 2>&1", "sh", ssid];
    wifiConnectProc.running = true;
    root.netMenuOpen = false;
  }

  Process {
    id: wifiRadioProc
    running: false
  }

  Process {
    id: wifiConnectProc
    running: false
  }

  Process {
    id: wifiListProc
    running: false
    command: ["sh", "-c",
      "nmcli -t -f SSID,SIGNAL,SECURITY device wifi list --rescan yes 2>/dev/null | head -30"]
    stdout: SplitParser {
      onRead: data => {
        const line = data.trim();
        if (line === "") return;
        // nmcli -t output: SSID:SIGNAL:SECURITY (SSID may contain ':')
        const m = line.match(/^(.*):(\d+):(.*)$/);
        if (!m) return;
        const ssid = m[1];
        if (ssid === "") return;
        const entry = { ssid: ssid, signal: parseInt(m[2]), security: m[3] };
        const list = root.wifiNetworks.slice();
        const idx = list.findIndex(n => n.ssid === ssid);
        if (idx >= 0) list[idx] = entry;
        else list.push(entry);
        root.wifiNetworks = list;
      }
    }
  }

  Process {
    id: wifiRadioStateProc
    running: true
    command: ["sh", "-c", "nmcli radio wifi 2>/dev/null"]
    stdout: StdioCollector {
      onStreamFinished: root.wifiRadioOn = text.trim() !== "disabled"
    }
  }

  // Network picker popup (right click on the network icon)
  PanelWindow {
    id: netMenu
    visible: root.netMenuOpen
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    anchors {
      top: true
      right: true
    }
    margins.top: 38
    margins.right: 10

    implicitWidth: 264
    implicitHeight: netMenuColumn.implicitHeight + 16

    Rectangle {
      anchors.fill: parent
      radius: 10
      color: root.theme.bgBase
      border.color: root.theme.bgBorder
      border.width: 1

      Column {
        id: netMenuColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 8
        spacing: 2

        Text {
          text: "WI-FI NETWORKS"
          color: root.theme.textMuted
          font.pixelSize: 10
          font.family: root.font
          font.bold: true
          font.letterSpacing: 1.2
          leftPadding: 6
        }

        Rectangle {
          width: parent.width
          height: 1
          color: root.theme.bgBorder
        }

        Repeater {
          model: root.wifiNetworks

          Rectangle {
            required property var modelData
            width: netMenuColumn.width
            height: 30
            radius: 6
            color: netHover.containsMouse ? root.theme.bgHover : "transparent"

            Row {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.leftMargin: 6
              anchors.right: parent.right
              anchors.rightMargin: 6
              spacing: 8

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "󰖩"
                color: root.theme.accentGreen
                font.pixelSize: 14
                font.family: root.font
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, netMenuColumn.width - 80)
                text: modelData.ssid
                color: root.theme.textPrimary
                font.pixelSize: 12
                font.family: root.font
                elide: Text.ElideRight
              }

              Item { Layout.fillWidth: true }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.signal + "%"
                color: root.theme.textMuted
                font.pixelSize: 11
                font.family: root.font
              }
            }

            MouseArea {
              id: netHover
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.connectToNetwork(modelData.ssid)
            }
          }
        }

        Text {
          text: "no networks found"
          color: root.theme.textMuted
          font.pixelSize: 12
          font.family: root.font
          visible: root.wifiNetworks.length === 0
          leftPadding: 6
        }

        Rectangle {
          width: parent.width
          height: 1
          color: root.theme.bgBorder
        }

        Rectangle {
            width: netMenuColumn.width
            height: 30
            radius: 6
            color: radioHover.containsMouse ? root.theme.bgHover : "transparent"

            Row {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 6
                spacing: 8

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.wifiRadioOn ? "󰖪" : "󰖪"
                    color: root.wifiRadioOn ? root.theme.accentGreen : root.theme.textMuted
                    font.pixelSize: 14
                    font.family: root.font
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.wifiRadioOn ? "turn Wi-Fi off" : "turn Wi-Fi on"
                    color: root.theme.textPrimary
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
    function networkMenu(): void { root.netMenuOpen = !root.netMenuOpen; }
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
      // survives any background. The pill floats with rounded corners and
      // is opaque. Both take their colors from the theme.
      Rectangle {
        id: barSurface
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: root.strip ? 0 : 4
        anchors.leftMargin: root.strip ? 0 : 8
        anchors.rightMargin: root.strip ? 0 : 8
        height: parent.height - (root.strip ? 0 : 4)
        radius: root.strip ? 0 : 12
        color: root.strip
          ? Qt.rgba(root.theme.bgBase.r, root.theme.bgBase.g, root.theme.bgBase.b,
                    root.scrimAlpha)
          : root.theme.bgSurface
        border.color: root.strip ? "transparent" : root.theme.bgBorder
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
        color: Qt.rgba(root.theme.bgBorder.r, root.theme.bgBorder.g, root.theme.bgBorder.b,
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

                width: modelData.focused ? 32 : 24
                height: 24
                radius: 12
                color: modelData.focused ? root.theme.accentPrimary :
                       modelData.urgent && urgentBlink ? root.theme.accentRed : root.theme.bgSurface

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
                  color: wsPill.modelData.focused ? root.theme.bgBase : root.theme.textPrimary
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
            radius: 12
            color: root.theme.bgSurface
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
                color: root.theme.accentPrimary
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
                color: root.theme.textPrimary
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
            color: root.theme.textMuted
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
              color: root.theme.textPrimary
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
              color: root.theme.textMuted
              font.pixelSize: 11
              font.family: root.font
              style: Text.Raised
              styleColor: root.textShadow
            }

            Text {
              Accessible.role: Accessible.StaticText
              Accessible.name: "Date: " + text
              text: Time.richDate
              color: root.theme.textSecondary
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
            radius: 12
            color: root.theme.bgSurface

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
                  if (!sink || !sink.audio || sink.audio.muted) return root.theme.textMuted;
                  return root.theme.accentPrimary;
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
                color: root.theme.textPrimary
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
            radius: 12
            color: root.theme.bgSurface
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
                color: root.theme.accentOrange
                font.pixelSize: 16
                font.family: root.font
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Math.round(root.brightnessValue * 100) + "%"
                color: root.theme.textPrimary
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
              if (SystemInfo.batteryCharging) return root.theme.accentGreen;
              if (SystemInfo.batteryLevelRaw > 20) return root.theme.batteryGood;
              if (SystemInfo.batteryLevelRaw > 10) return root.theme.batteryWarning;
              return root.theme.batteryCritical;
            }

            spacing: 4

            // CPU
            Rectangle {
              height: 24
              width: cpuContent.width + 12
              radius: 12
              color: root.theme.bgSurface
              Accessible.role: Accessible.StaticText
              Accessible.name: "CPU: " + SystemInfo.cpuUsage

              Row {
                id: cpuContent
                anchors.centerIn: parent
                spacing: 6

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: "󰻠"
                  color: root.theme.accentOrange
                  font.pixelSize: 16
                  font.family: root.font
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: SystemInfo.cpuUsage
                  color: root.theme.textPrimary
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
              radius: 12
              color: root.netMenuOpen ? root.theme.bgHover : root.theme.bgSurface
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
                  color: SystemInfo.networkType === "disconnected" ? root.theme.textMuted : root.theme.accentGreen
                  font.pixelSize: 16
                  font.family: root.font
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: SystemInfo.networkInfo
                  color: root.theme.textPrimary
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
                    root.netMenuOpen = !root.netMenuOpen;
                    if (root.netMenuOpen) root.refreshWifiNetworks();
                  }
                }
              }
            }

            // Battery (hidden on machines without one)
            Rectangle {
              height: 24
              width: battContent.width + 12
              radius: 12
              color: root.theme.bgSurface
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
                  color: root.theme.textPrimary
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
            //   color: root.theme.bgSurface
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
            //       color: root.theme.accentRed
            //       font.pixelSize: 16
            //       font.family: root.font
            //     }
            //     Text {
            //       anchors.verticalCenter: parent.verticalCenter
            //       text: SystemInfo.temperature
            //       color: root.theme.textPrimary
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
            radius: 12
            color: root.theme.bgSurface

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
