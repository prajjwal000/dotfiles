pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
  id: root

  property string cpuUsage: "0%"
  property string memoryUsage: "0%"
  property string networkInfo: "Disconnected"
  property string networkType: "disconnected"
  property bool batteryPresent: false
  property int batteryLevelRaw: 0
  property string batteryLevel: "--"
  property string batteryIcon: "󰂎"
  property bool batteryCharging: false
  property string temperature: "N/A"

  // CPU Usage
  Process {
    id: cpuProc
    command: ["sh", "-c", "top -bn1 | grep 'Cpu(s)' | sed 's/.*, *\\([0-9.]*\\)%* id.*/\\1/' | awk '{print 100 - $1\"%\"}'"]
    running: true

    stdout: StdioCollector {
      onStreamFinished: {
        root.cpuUsage = text.trim()
      }
    }
  }

  // Memory Usage
  Process {
    id: memProc
    command: ["sh", "-c", "free | grep Mem | awk '{printf \"%.1f%%\", ($3/$2) * 100.0}'"]
    running: true

    stdout: StdioCollector {
      onStreamFinished: {
        root.memoryUsage = text.trim()
      }
    }
  }

  // Network Info (ethernet takes priority over wifi).
  // The SSID is everything after the first colon, so SSIDs that contain
  // spaces or colons survive.
  Process {
    id: netProc
    command: ["sh", "-c", "eth=$(nmcli -t -f type,state dev 2>/dev/null | grep '^ethernet:connected' | head -1); if [ -n \"$eth\" ]; then echo 'ethernet:Ethernet'; else wifi=$(nmcli -t -f active,ssid dev wifi 2>/dev/null | grep -m1 '^yes:' | sed 's/^yes://'); if [ -n \"$wifi\" ]; then printf 'wifi:%s' \"$wifi\"; else echo 'disconnected:'; fi; fi"]
    running: true

    stdout: StdioCollector {
      onStreamFinished: {
        const result = text.trim()
        const colonIdx = result.indexOf(':')
        const type = colonIdx >= 0 ? result.substring(0, colonIdx) : "disconnected"
        const info = colonIdx >= 0 ? result.substring(colonIdx + 1) : ""
        root.networkType = type
        root.networkInfo = info || "Disconnected"
      }
    }
  }

  // Battery. A machine without one reports "absent", so the bar hides the
  // pill instead of showing a bogus 0%.
  Process {
    id: batteryProc
    command: ["sh", "-c", "f=$(ls /sys/class/power_supply/BAT*/capacity 2>/dev/null | head -1); if [ -z \"$f\" ]; then echo 'absent'; else printf '%s|%s' \"$(cat \"$f\")\" \"$(cat \"${f%capacity}status\" 2>/dev/null || echo Discharging)\"; fi"]
    running: true

    stdout: StdioCollector {
      onStreamFinished: {
        const out = text.trim()
        if (out === "absent" || out === "") {
          root.batteryPresent = false
          root.batteryLevelRaw = 0
          root.batteryLevel = "--"
          root.batteryCharging = false
          return
        }

        const parts = out.split("|")
        const level = parseInt(parts[0]) || 0
        const status = (parts[1] || "Discharging").trim()

        root.batteryPresent = true
        root.batteryLevelRaw = level
        root.batteryLevel = level + "%"
        root.batteryCharging = status === "Charging"

        if (root.batteryCharging) root.batteryIcon = ""
        else if (level >= 90) root.batteryIcon = "󰁹"
        else if (level >= 80) root.batteryIcon = "󰂂"
        else if (level >= 70) root.batteryIcon = "󰂁"
        else if (level >= 60) root.batteryIcon = "󰂀"
        else if (level >= 50) root.batteryIcon = "󰁿"
        else if (level >= 40) root.batteryIcon = "󰁾"
        else if (level >= 30) root.batteryIcon = "󰁽"
        else if (level >= 20) root.batteryIcon = "󰁼"
        else if (level >= 10) root.batteryIcon = "󰁻"
        else root.batteryIcon = "󰁺"
      }
    }
  }

  // Temperature
  Process {
    id: tempProc
    command: ["sh", "-c", "sensors 2>/dev/null | grep -E 'Package id 0|Tctl' | head -1 | awk '{print $2}' | sed 's/+//' || echo 'N/A'"]
    running: true

    stdout: StdioCollector {
      onStreamFinished: {
        root.temperature = text.trim() || "N/A"
      }
    }
  }

  // Update timer
  Timer {
    interval: 2000
    running: true
    repeat: true
    onTriggered: {
      cpuProc.running = true
      memProc.running = true
      netProc.running = true
      batteryProc.running = true
      tempProc.running = true
    }
  }
}
