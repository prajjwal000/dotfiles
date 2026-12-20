pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

/*
 * The qylock lockscreen themes.
 *
 * The animated previews are the GIFs that ship in the qylock repository
 * (~/.local/share/qylock/Assets). Their file names do not always match the
 * theme names ("pixel-night-city" -> "pixel_night_city.gif",
 * "windows_7" -> "win7.gif", ...), so the mapping is derived by normalising
 * both sides and comparing. Only the handful of names that cannot be derived
 * are listed in `aliases`.
 *
 * A preview is only ever marked as animated when the file really is a GIF:
 * an AnimatedImage pointed at a PNG or a JPEG fails to decode and retries
 * forever, which freezes the whole shell.
 */

Singleton {
  id: root

  property list<string> themes: []
  property string currentTheme: ""
  property string lastError: ""

  readonly property string home: Quickshell.env("HOME")

  // Where the themes live. The bootstrap links ~/.config/qylock/themes to the
  // qylock checkout, but a machine that was set up by hand (or that ran the
  // bootstrap before the repository was cloned) only has the checkout.
  property string themesDir: home + "/.config/qylock/themes"
  readonly property string qylockThemesDir: home + "/.local/share/qylock/themes"
  readonly property string assetsDir: home + "/.local/share/qylock/Assets"
  readonly property string configPath: home + "/.config/qylock/theme"

  // normalised name -> absolute gif path
  property var gifIndex: ({})

  // theme name -> absolute still path (only the themes that ship a bg.png)
  property var stillIndex: ({})

  // normalised theme name -> normalised asset stem (the exceptions)
  readonly property var aliases: ({
    "last_of_us": "the_last_of_us",
    "windows_7": "win7"
  })

  function norm(value) {
    return (value || "").toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_|_$/g, "");
  }

  // ------------------------------------------------------------------
  // Scanning
  // ------------------------------------------------------------------

  // Picks the directory that actually holds the themes.
  Process {
    id: rootFinder
    command: ["sh", "-c",
      "if [ -d \"$1\" ]; then echo \"$1\"; elif [ -d \"$2\" ]; then echo \"$2\"; else echo \"$1\"; fi",
      "sh", root.home + "/.config/qylock/themes", root.qylockThemesDir]
    running: false
    stdout: StdioCollector {
      onStreamFinished: {
        const dir = text.trim();
        if (dir !== "" && dir !== root.themesDir) root.themesDir = dir;
        // the scan starts once the directory is known
        scanner.running = true;
        assetScanner.running = true;
        stillScanner.running = true;
      }
    }
  }

  // theme names (directories that contain a Main.qml)
  Process {
    id: scanner
    command: ["sh", "-c",
      "find \"" + root.themesDir + "\" -maxdepth 3 -name Main.qml -exec dirname {} \\; 2>/dev/null "
      + "| sed 's|.*/themes/||' | sort"
    ]
    running: false
    stdout: SplitParser {
      onRead: data => {
        const path = data.trim();
        if (path !== "" && !root.themes.includes(path)) {
          root.themes = [...root.themes, path];
        }
      }
    }
  }

  // the GIF assets
  Process {
    id: assetScanner
    command: ["sh", "-c",
      "find \"" + root.assetsDir + "\" -maxdepth 1 -type f -iname '*.gif' 2>/dev/null | sort"
    ]
    running: false
    stdout: SplitParser {
      onRead: data => {
        const path = data.trim();
        if (path === "") return;
        const file = path.split("/").pop();
        const stem = file.replace(/\.gif$/i, "");
        const key = root.norm(stem) + ".gif";
        if (!root.gifIndex[key]) {
          root.gifIndex = Object.assign({}, root.gifIndex, { [key]: path });
        }
      }
    }
  }

  // the still images that ship with a theme
  Process {
    id: stillScanner
    command: ["sh", "-c",
      "find \"" + root.themesDir + "\" -maxdepth 2 -type f -iname 'bg.png' 2>/dev/null | sort"
    ]
    running: false
    stdout: SplitParser {
      onRead: data => {
        const path = data.trim();
        if (path === "") return;
        const name = path.slice(root.themesDir.length + 1).replace(/\/bg\.png$/i, "");
        if (!root.stillIndex[name]) {
          root.stillIndex = Object.assign({}, root.stillIndex, { [name]: path });
        }
      }
    }
  }

  // Load saved theme
  FileView {
    id: configFile
    path: root.configPath
    printErrors: false
    onTextChanged: {
      const saved = configFile.text().trim();
      if (saved !== "") root.currentTheme = saved;
    }
  }

  Component.onCompleted: {
    rootFinder.running = true;
  }

  function rescan() {
    themes = [];
    gifIndex = ({});
    stillIndex = ({});
    rootFinder.running = true;
  }

  // ------------------------------------------------------------------
  // Preview resolution
  // ------------------------------------------------------------------

  // Returns the GIF for a theme, or "" when the theme has no animation.
  function gifFor(name) {
    const index = root.gifIndex;
    const key = root.norm(name);
    if (index[key + ".gif"]) return index[key + ".gif"];

    const alias = root.aliases[key];
    if (alias && index[alias + ".gif"]) return index[alias + ".gif"];

    // "clockwork/orbital" and friends share the parent's animation
    if ((name || "").indexOf("/") >= 0) {
      const parent = root.norm(name.split("/")[0]);
      if (index[parent + ".gif"]) return index[parent + ".gif"];
    }
    return "";
  }

  // The still that is shown when a theme has no animation.
  function stillFor(name) {
    return root.stillIndex[name] || "";
  }

  function getPreviewPath(name) {
    return root.gifFor(name);
  }

  // The directory of a theme (the source for the greeter install).
  function themeDirFor(name) {
    const dir = root.themesDir + "/" + name;
    return root.themes.includes(name) ? dir : "";
  }

  // ------------------------------------------------------------------
  // Applying a theme
  // ------------------------------------------------------------------

  // Picking a theme changes both places: the in-session lock screen and the
  // SDDM greeter. The lock screen needs no permission, the greeter does -
  // but that is a single polkit prompt, and the agent remembers it for a
  // while, so picking a few themes in a row does not ask again.
  function setTheme(name) {
    currentTheme = name;

    // the in-session lock screen
    saveProcess.command = ["sh", "-c",
      "mkdir -p \"$HOME/.config/qylock\" && printf '%s' \"$1\" > \"$HOME/.config/qylock/theme\"", "sh", name
    ];
    saveProcess.running = true;

    // the SDDM greeter
    root.applyGreeter(name);
  }

  // Install a theme as the SDDM greeter theme (needs root).
  function applyGreeter(name) {
    const src = root.themeDirFor(name);
    if (src === "") {
      root.lastError = "unknown theme: " + name;
      return;
    }
    // never start a second one: that would ask for a second password
    if (greeterProcess.running) return;

    greeterProcess.command = ["timeout", "60", "pkexec",
      root.home + "/.local/bin/apply-greeter-theme", name, src];
    greeterProcess.running = true;
  }

  Process {
    id: saveProcess
    command: []
    running: false
  }

  Process {
    id: greeterProcess
    command: []
    running: false
    stdout: StdioCollector {
      onStreamFinished: if (text.trim() !== "") root.lastError = ""
    }
    stderr: StdioCollector {
      onStreamFinished: if (text.trim() !== "") root.lastError = text.trim()
    }
  }
}
