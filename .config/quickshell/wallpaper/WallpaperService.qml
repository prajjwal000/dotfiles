pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

/*
 * Wallpaper discovery and application.
 *
 * This service owns the wallpaper: the chosen path in <config dir>/wallpaper.conf,
 * applying it, and restoring it at startup. The theme engine watches
 * wallpaper.conf, so a wallpaper change regenerates the palette without the two
 * modules having to know about each other.
 *
 * Wallpapers are grouped by the sub folders of ~/Pictures/Wallpapers; the
 * empty category is the root folder itself.
 */

Singleton {
  id: root

  property list<string> wallpapers: []
  property list<string> categories: []
  property string category: ""
  property string currentWallpaper: ""

  // Emitted when a wallpaper is applied, so the theme engine can follow it.
  signal wallpaperChosen(string path)

  // The wallpaper picker can be opened from anywhere (the theme picker uses
  // it to pick the wallpaper the palette is generated from).
  signal openPicker()

  readonly property string home: Quickshell.env("HOME")

  // The shell's own directory (works both from ~/.config/quickshell and from
  // a staging copy somewhere else).
  readonly property string configDir: Quickshell.env("QS_CONFIG_DIR") || Quickshell.shellDir
  readonly property string wallpaperConf: configDir + "/wallpaper.conf"

  readonly property string wallpaperRoot: home + "/Pictures/Wallpapers"

  // Thumbnails. The wallpapers are 4K (up to 25 MB), and PNG has to be
  // decompressed completely before it can be scaled, so the picker would
  // show empty tiles for a moment. The thumbnails are small JPEGs that
  // ffmpeg generates once; the picker loads those instead.
  readonly property string thumbRoot: (Quickshell.env("XDG_CACHE_HOME") || home + "/.cache") + "/quickshell/thumbs"
  property int thumbsReady: 0
  // the thumbnails that exist on disk
  property list<string> thumbs: []

  readonly property string videoExts: ".mp4 .mkv .webm .mov"

  function isVideo(path) {
    const p = (path || "").toLowerCase();
    return videoExts.split(" ").some(ext => p.endsWith(ext));
  }

  // The thumbnail of a wallpaper, or "" when it has not been made yet.
  function thumbFor(path) {
    if (!path) return "";
    const rel = path.startsWith(root.wallpaperRoot + "/")
      ? path.substring(root.wallpaperRoot.length + 1) : path.replace(/^\//, "");
    const t = root.thumbRoot + "/" + rel + ".jpg";
    return root.thumbs.indexOf(t) >= 0 ? t : "";
  }

  function dirFor(category) {
    return root.category === "" ? root.wallpaperRoot : root.wallpaperRoot + "/" + root.category;
  }

  // ------------------------------------------------------------------
  // Scanning
  // ------------------------------------------------------------------

  // the sub folders
  Process {
    id: dirScanner
    command: ["sh", "-c",
      "find \"" + root.wallpaperRoot + "\" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sed 's|.*/||' | sort"
    ]
    running: false
    stdout: SplitParser {
      onRead: data => {
        const name = data.trim();
        if (name === "" || root.categories.includes(name)) return;
        root.categories = [...root.categories, name];
      }
    }
    onExited: {
      // "" (the root folder) always comes first
      if (!root.categories.includes("")) {
        root.categories = ["", ...root.categories];
      }
    }
  }

  // the files of the selected category
  Process {
    id: scanner
    command: ["sh", "-c",
      "find \"" + root.dirFor(root.category) + "\" -maxdepth 1 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.gif' -o -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.webm' -o -iname '*.mov' \\) 2>/dev/null | sort -u | head -300"
    ]
    running: false
    stdout: SplitParser {
      onRead: data => {
        const path = data.trim();
        if (path !== "") scanned.push(path);
      }
    }
    onExited: {
      // assign once, so the picker model is not rebuilt on every line
      root.wallpapers = scanned;
      scanned = [];
    }
  }

  property var scanned: []

  // Read the saved wallpaper and restore it on startup. The file is created
  // here too, so a watcher can be attached to it from the start.
  Process {
    id: loadConf
    command: ["sh", "-c",
      "mkdir -p \"$(dirname \"$1\")\" && touch \"$1\" && cat \"$1\"",
      "sh", root.wallpaperConf]
    running: false
    stdout: StdioCollector {
      onStreamFinished: {
        const saved = text.trim();
        if (saved !== "") {
          root.currentWallpaper = saved;
          root.applyWallpaper(saved, false);
        }
      }
    }
  }

  // Lists the thumbnails that exist, so the picker knows which wallpapers it
  // can load small.
  Timer {
    id: thumbRescan
    interval: 400
    onTriggered: thumbScanner.running = true
  }

  Process {
    id: thumbScanner
    command: ["sh", "-c",
      "find \"" + root.thumbRoot + "\" -type f -iname '*.jpg' 2>/dev/null | sort"]
    running: false
    stdout: SplitParser {
      onRead: data => {
        const p = data.trim();
        if (p !== "" && !root.thumbs.includes(p)) {
          root.thumbs = [...root.thumbs, p];
        }
      }
    }
    onExited: {
      root.thumbsReady++;
    }
  }

  Component.onCompleted: {
    loadConf.running = true;
    dirScanner.running = true;
    scanner.running = true;
    thumbMaker.running = true;
    thumbScanner.running = true;
  }

  // Builds the missing thumbnails. ffmpeg scales every wallpaper to 500px
  // wide, which is all the picker needs. It only runs when something is
  // missing, so the second start is instant.
  Process {
    id: thumbMaker
    running: false
    command: ["sh", "-c",
      "root=\"$1\"; out=\"$2\"; mkdir -p \"$out\"; "
      + "find \"$root\" -maxdepth 2 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' "
      + "-o -iname '*.webp' -o -iname '*.gif' -o -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.webm' -o -iname '*.mov' \\) 2>/dev/null "
      + "| while read -r f; do rel=\"${f#$root/}\"; dest=\"$out/$rel.jpg\"; "
      + "mkdir -p \"$(dirname \"$dest\")\"; [ -f \"$dest\" ] && continue; "
      + "ffmpeg -nostdin -loglevel error -y -i \"$f\" -frames:v 1 -vf scale=-2:500 -f image2 -c:v mjpeg -q:v 4 \"$dest\" 2>/dev/null; "
      + "done; echo done", "sh", root.wallpaperRoot, root.thumbRoot]
    stdout: SplitParser {
      onRead: data => {
        // the thumbnails are built: list them so the picker can use them
        if (data.trim() === "done") thumbRescan.restart();
      }
    }
  }

  function rescan() {
    scanned = [];
    wallpapers = [];
    categories = [];
    dirScanner.running = true;
    scanner.running = true;
  }

  function setCategory(name) {
    if (name === root.category) return;
    root.category = name;
    root.scanned = [];
    root.wallpapers = [];
    scanner.running = true;
  }

  // ------------------------------------------------------------------
  // Applying a wallpaper
  // ------------------------------------------------------------------

  // Apply a wallpaper: videos loop through mpvpaper, images through awww.
  // mpvpaper is always stopped first, so an image can follow a video.
  function applyWallpaper(path, animate) {
    if (!path) return;

    if (root.isVideo(path)) {
      setProcess.command = ["sh", "-c",
        "pkill -x mpvpaper >/dev/null 2>&1; "
        + "setsid -f mpvpaper -o \"no-audio loop hwdec=auto\" '*' \"$1\"",
        "sh", path];
    } else if (animate) {
      setProcess.command = ["sh", "-c",
        "pkill -x mpvpaper >/dev/null 2>&1; "
        + "exec awww img \"$1\" --transition-type grow --transition-pos center --transition-duration 1",
        "sh", path];
    } else {
      setProcess.command = ["sh", "-c",
        "pkill -x mpvpaper >/dev/null 2>&1; "
        + "exec awww img \"$1\" --transition-type none",
        "sh", path];
    }
    setProcess.running = true;
  }

  function setWallpaper(path) {
    if (!path) return;
    currentWallpaper = path;
    applyWallpaper(path, true);

    // The theme engine watches wallpaper.conf and regenerates the palette
    // from it.
    saveProcess.command = ["sh", "-c",
      "mkdir -p \"$(dirname \"$1\")\" && printf '%s' \"$2\" > \"$1\"",
      "sh", root.wallpaperConf, path];
    saveProcess.running = true;
    root.wallpaperChosen(path);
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
