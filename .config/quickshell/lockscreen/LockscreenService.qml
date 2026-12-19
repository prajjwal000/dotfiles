pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
  id: root

  property list<string> themes: []
  property string currentTheme: ""
  property string themesDir: Quickshell.env("HOME") + "/.config/qylock/themes"
  // qylock is cloned by `mise bootstrap` into ~/.local/share/qylock
  property string assetsDir: Quickshell.env("HOME") + "/.local/share/qylock/Assets"
  property string configPath: Quickshell.env("HOME") + "/.config/qylock/theme"

  // Preview mapping: theme name -> gif filename in Assets/
  readonly property var previewMap: ({
    "clockwork/orbital": "clockwork.gif",
    "clockwork/tape": "clockwork.gif",
    "clockwork/neo-brutalism": "clockwork.gif",
    "clockwork/neo-orbital": "clockwork.gif",
    "dog-samurai": "dog_samurai.gif",
    "enfield": "enfield.gif",
    "field": "field.gif",
    "forest": "forest.gif",
    "Genshin": "genshin.gif",
    "girl-coffee": "girl_coffee.gif",
    "girl-pillow": "girl_pillow.gif",
    "last-of-us": "the_last_of_us.gif",
    "man-bicycle": "man_bicycle.gif",
    "material-you": "material-you.gif",
    "minecraft": "minecraft.gif",
    "nier-automata": "nier_automata.gif",
    "ninja_gaiden": "ninja_gaiden.gif",
    "nothing": "nothing.gif",
    "osu": "osu.gif",
    "osumania": "osumania.gif",
    "pixel-coffee": "pixel_coffee.gif",
    "pixel-cyberpunk": "pixel-cyberpunk.gif",
    "pixel-dusk-city": "pixel_dusk_city.gif",
    "pixel-emerald": "pixel-emerald.gif",
    "pixel-hollowknight": "pixel_hollowknight.gif",
    "pixel-munchlax": "pixel_munchlax.gif",
    "pixel-night-city": "pixel_night_city.gif",
    "pixel-rainyroom": "pixel_rainyroom.gif",
    "pixel-sakura": "pixel-sakura.gif",
    "pixel-skyscrapers": "pixel_skyscrapers.gif",
    "pixel-waterfall": "pixel-waterfall.gif",
    "R1999_1": "R1999_1.gif",
    "R1999_2": "R1999_2.gif",
    "star-rail": "star_rail.gif",
    "sword": "sword.gif",
    "terraria": "terraria.gif",
    "windows_7": "win7.gif",
    "winter": "winter.gif",
    "women-umbrella": "women_umbrella.gif",
    "wuwa": "wuwa.gif"
  })

  // Scan theme directories
  Process {
    id: scanner
    command: ["sh", "-c",
      "find \"" + root.themesDir + "\" -maxdepth 3 -name Main.qml -exec dirname {} \\; 2>/dev/null | sed 's|.*/themes/||' | sort"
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

  // Load saved theme
  FileView {
    id: configFile
    path: root.configPath
    onTextChanged: {
      const saved = configFile.text().trim();
      if (saved !== "") root.currentTheme = saved;
    }
  }

  Component.onCompleted: {
    scanner.running = true;
  }

  function rescan() {
    themes = [];
    scanner.running = true;
  }

  function setTheme(name) {
    currentTheme = name;

    // Save to config for in-session lock
    saveProcess.command = ["sh", "-c",
      "mkdir -p \"$HOME/.config/qylock\" && printf '%s' \"$1\" > \"$HOME/.config/qylock/theme\"", "sh", name
    ];
    saveProcess.running = true;

    // Also apply as SDDM greeter theme (requires sudo via pkexec)
    sddmProcess.command = ["pkexec", Quickshell.env("HOME") + "/.local/share/quickshell-lockscreen/apply-sddm-theme.sh", name];
    sddmProcess.running = true;
  }

  function getPreviewPath(name) {
    const gif = previewMap[name];
    if (gif) return assetsDir + "/" + gif;
    // Fallback: try theme name as gif, then bg.png from theme dir
    const autoGif = assetsDir + "/" + name.replace("/", "_") + ".gif";
    const bgPng = themesDir + "/" + name + "/bg.png";
    return bgPng;
  }

  Process {
    id: saveProcess
    command: []
    running: false
  }

  Process {
    id: sddmProcess
    command: []
    running: false
  }
}
