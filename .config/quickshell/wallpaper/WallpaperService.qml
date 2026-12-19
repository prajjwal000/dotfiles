pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
  id: root

  property list<string> wallpapers: []
  property string currentWallpaper: ""
  property string backend: "awww"

  readonly property string videoExts: ".mp4 .mkv .webm .mov"

  function isVideo(path) {
    const p = (path || "").toLowerCase();
    return videoExts.split(" ").some(ext => p.endsWith(ext));
  }

  // Scan wallpaper directories
  Process {
    id: scanner
    command: ["sh", "-c",
      "find ~/Pictures/Wallpapers -maxdepth 3 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.webm' -o -iname '*.mov' \\) 2>/dev/null | sort -u | head -200"
    ]
    running: false
    stdout: SplitParser {
      onRead: data => {
        const path = data.trim();
        if (path !== "") {
          root.wallpapers = [...root.wallpapers, path];
        }
      }
    }
  }

  // Load saved wallpaper path
  FileView {
    id: configFile
    path: Quickshell.env("HOME") + "/.config/quickshell/wallpaper.conf"
    onTextChanged: {
      const saved = configFile.text().trim();
      if (saved !== "") root.currentWallpaper = saved;
    }
  }

  Component.onCompleted: {
    scanner.running = true;
  }

  function rescan() {
    wallpapers = [];
    scanner.running = true;
  }

  function setWallpaper(path) {
    currentWallpaper = path;

    if (root.isVideo(path)) {
      // live wallpaper: mpvpaper loops the video, awww is stopped first
      setProcess.command = ["sh", "-c",
        "pkill -x mpvpaper >/dev/null 2>&1; "
        + "setsid -f mpvpaper -o \"no-audio loop hwdec=auto\" '*' \"$1\"",
        "sh", path];
    } else {
      setProcess.command = ["awww", "img", path,
        "--transition-type", "grow", "--transition-pos", "center",
        "--transition-duration", "1"];
    }
    setProcess.running = true;

    // Save to config
    saveProcess.command = ["sh", "-c", 'printf "%s" "$1" > "$HOME/.config/quickshell/wallpaper.conf"', "sh", path];
    saveProcess.running = true;

    // The theme engine watches wallpaper.conf, so it picks the new wallpaper
    // up on its own (no cross-module import needed).
  }

  Process {
    id: setProcess
    command: []
    running: false
  }

  Process {
    id: saveProcess
    command: []
    running: false
  }
}
