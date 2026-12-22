pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import qs.wallpaper

/*
 * Theme engine.
 *
 * One palette, one place:
 *   - the vocabulary is a small set of semantic roles (see defaultPalette);
 *     a surface never invents a color of its own
 *   - a palette comes from a preset (presets.json) or from the wallpaper
 *     (matugen), and it is a pure function of that source: the same wallpaper
 *     always produces the same palette
 *   - the palette is applied in memory (instant) and written to hyprland's
 *     theme-borders.lua, which hyprland's config watcher reloads
 *
 * Two palettes can be alive at the same time:
 *   - palette         the committed theme
 *   - previewPalette  what the theme picker is browsing, null when it is not
 * Every consumer reads displayPalette, so browsing repaints the desktop and
 * still restores exactly what was there before.
 *
 * State lives next to the shell, in the quickshell config dir:
 *   - theme.conf        the theme state (mode, preset, palette)
 * The compositor gets its slice in ~/.config/hypr/theme-borders.lua.
 */

Singleton {
    id: root

    // ------------------------------------------------------------------
    // Paths
    // ------------------------------------------------------------------

    readonly property string home: Quickshell.env("HOME")

    // The shell's own directory, so a staged copy works from anywhere.
    readonly property string configDir: Quickshell.env("QS_CONFIG_DIR") || Quickshell.shellDir
    readonly property string presetsPath: configDir + "/presets.json"
    readonly property string themeConfPath: configDir + "/theme.conf"
    readonly property string wallpaperConfPath: configDir + "/wallpaper.conf"

    // The compositor's generated module. It lives with the other hyprland
    // files; hyprland reloads its config when this file changes.
    readonly property string hyprThemePath: Quickshell.env("QS_HYPR_THEME_PATH")
        || (Quickshell.env("XDG_CONFIG_HOME") || root.home + "/.config") + "/hypr/theme-borders.lua"

    // ------------------------------------------------------------------
    // The vocabulary
    //
    // Fourteen roles, all of them used. The accent family follows the
    // wallpaper; the status colors (ok/warn/error) stay semantic, because a
    // wallpaper has no notion of "success" -- a pink "success" color is not a
    // success color.
    // ------------------------------------------------------------------

    readonly property var defaultPalette: ({
        "bg":            "#16161e",
        "surface":       "#1f2335",
        "surfaceHover":  "#292e42",
        "surfaceActive": "#33467c",
        "overlay":       "#000000",
        "fg":            "#c0caf5",
        "fgMuted":       "#a9b1d6",
        "fgFaint":       "#7982a9",
        "accent":        "#7aa2f7",
        "accentAlt":     "#7dcfff",
        "border":        "#292e42",
        "ok":            "#9ece6a",
        "warn":          "#ff9e64",
        "error":         "#f7768e"
    })

    // ------------------------------------------------------------------
    // State
    // ------------------------------------------------------------------

    property var palette: root.defaultPalette      // the committed theme
    property var previewPalette: null              // what the picker is browsing
    property string mode: "preset"                 // "preset" | "wallpaper"
    property string presetName: "default"
    property var wallpaperPalette: root.defaultPalette  // last palette from the wallpaper
    property var themes: []                        // the presets, for the picker
    property int currentIndex: 0
    property bool ready: false
    property string knownWallpaper: ""             // the last wallpaper.conf value seen

    // What everything on screen actually uses.
    readonly property var displayPalette: root.previewPalette || root.palette

    // ------------------------------------------------------------------
    // The palette, as the surfaces see it
    // ------------------------------------------------------------------

    readonly property color bgBase:       root.displayPalette.bg
    readonly property color bgSurface:    root.displayPalette.surface
    readonly property color bgHover:      root.displayPalette.surfaceHover
    readonly property color bgSelected:   root.displayPalette.surfaceActive
    readonly property color bgBorder:     root.displayPalette.border
    readonly property color bgOverlay:    Qt.rgba(root.displayPalette.overlay.r,
                                                  root.displayPalette.overlay.g,
                                                  root.displayPalette.overlay.b, 0.53)
    readonly property color textPrimary:  root.displayPalette.fg
    readonly property color textSecondary:root.displayPalette.fgMuted
    readonly property color textMuted:    root.displayPalette.fgFaint
    readonly property color accentPrimary:root.displayPalette.accent
    readonly property color accentCyan:   root.displayPalette.accentAlt
    readonly property color accentGreen:  root.displayPalette.ok
    readonly property color accentOrange: root.displayPalette.warn
    readonly property color accentRed:    root.displayPalette.error

    readonly property color urgencyLow:      root.textMuted
    readonly property color urgencyNormal:   root.accentPrimary
    readonly property color urgencyCritical: root.accentRed
    readonly property color batteryGood:     root.accentGreen
    readonly property color batteryWarning:  root.accentOrange
    readonly property color batteryCritical: root.accentRed

    // Light or dark is a property of the palette, not a separate setting:
    // it is read off the background, so previewing a theme shows the right
    // one without anybody having to keep two things in sync.
    readonly property string appearance: root.luminance(root.displayPalette.bg) > 0.5 ? "light" : "dark"

    // ------------------------------------------------------------------
    // Palette helpers
    // ------------------------------------------------------------------

    // Every source is merged onto the default palette, so it is always
    // complete: a palette never has a missing role.
    function merged(colors) {
        const out = Object.assign({}, root.defaultPalette);
        for (const key in colors) {
            const v = colors[key];
            if (typeof v === "string" && /^#[0-9a-fA-F]{6}$/.test(v.trim()))
                out[key] = v.trim().toLowerCase();
        }
        return out;
    }

    function luminance(hex) {
        const h = (hex || "#000000").replace("#", "").substring(0, 6);
        const r = parseInt(h.substring(0, 2), 16) / 255;
        const g = parseInt(h.substring(2, 4), 16) / 255;
        const b = parseInt(h.substring(4, 6), 16) / 255;
        return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    }

    // "rgba(abc7ff)" -- the form hyprland's color parser takes.
    function rgbaHex(hex, alpha) {
        const h = (hex || "#000000").replace("#", "").substring(0, 6).toLowerCase();
        return "rgba(" + h + (alpha || "ff") + ")";
    }

    // ------------------------------------------------------------------
    // matugen: the only external call of the engine
    // ------------------------------------------------------------------

    function roleColor(json, role) {
        const colors = json && json.colors;
        if (!colors || !colors[role]) return null;
        // "default" is the variant matugen picked for this image: reading it
        // is what makes the palette a function of the image alone.
        const entry = colors[role].default ? colors[role].default : colors[role].dark;
        if (!entry || !entry.color) return null;
        return entry.color.toLowerCase();
    }

    function fromMatugen(json) {
        const d = root.defaultPalette;
        const pick = (role, fallback) => {
            const v = root.roleColor(json, role);
            return v || fallback;
        };
        return {
            "bg":            pick("surface_container_lowest", d.bg),
            "surface":       pick("surface_container_low", d.surface),
            "surfaceHover":  pick("surface_container_high", d.surfaceHover),
            "surfaceActive": pick("primary_container", d.surfaceActive),
            "fg":            pick("on_surface", d.fg),
            "fgMuted":       pick("on_surface_variant", d.fgMuted),
            "fgFaint":       pick("outline_variant", d.fgFaint),
            "accent":        pick("primary", d.accent),
            "accentAlt":     pick("secondary", d.accentAlt),
            "border":        pick("outline_variant", d.border)
            // ok / warn / error stay semantic: a wallpaper has no "success".
        };
    }

    // matugen cannot read a video (it panics), so a video wallpaper is
    // themable through the still frame the wallpaper service already keeps in
    // its thumbnail cache.
    function sourceForWallpaper(path) {
        if (WallpaperService.isVideo(path))
            return WallpaperService.thumbFor(path) || "";
        return path || "";
    }

    // matugen image <file> -m smart -t scheme-tonal-spot --prefer darkness
    // --json hex -q
    //
    // -m smart lets matugen pick light or dark from the image itself, and
    // --prefer keeps it from asking which source color to use (it would fail
    // without a terminal). Both make the result a pure function of the file.
    function generateFromWallpaper(path) {
        if (!path || !path.toString().length) return;

        const source = root.sourceForWallpaper(path);
        if (!source) {
            console.warn("theme: no still frame for " + path);
            return;
        }

        matugenProc.command = ["matugen", "image", source.toString(),
                               "-m", "smart",
                               "-t", "scheme-tonal-spot",
                               "--prefer", "darkness",
                               "--json", "hex", "-q"];
        matugenProc.running = true;
    }

    function onMatugenOutput(text) {
        let json;
        try {
            json = JSON.parse(text);
        } catch (e) {
            console.warn("theme: matugen returned invalid JSON");
            return;
        }
        root.applyPalette(root.fromMatugen(json), "wallpaper");
    }

    // ------------------------------------------------------------------
    // Applying a palette
    // ------------------------------------------------------------------

    function applyPalette(colors, source) {
        const pal = root.merged(colors);
        root.palette = pal;
        if (source === "wallpaper")
            root.wallpaperPalette = pal;
        root.previewPalette = null;
        root.saveHyprTheme();
        root.saveState();
    }

    function applyPreset(name) {
        const preset = root.presets[name];
        if (!preset) {
            console.warn("theme: no such preset: " + name);
            return false;
        }
        root.mode = "preset";
        root.presetName = name;
        root.applyPalette(preset.colors || {}, "preset");
        return true;
    }

    // The picker indexes into the preset list.
    function setTheme(index) {
        if (index < 0 || index >= root.themes.length) return;
        root.applyPreset(root.themes[index].name);
    }

    function setMode(newMode) {
        if (newMode === "wallpaper") {
            root.mode = "wallpaper";
            const current = WallpaperService.currentWallpaper || root.knownWallpaper;
            if (current)
                root.generateFromWallpaper(current);
            else
                root.saveState();
        } else {
            root.mode = "preset";
            root.applyPreset(root.presetName);
        }
    }

    // wallpaper.conf changed: regenerate when the theme follows the wallpaper.
    function setWallpaper(path) {
        if (root.mode === "wallpaper" && path)
            root.generateFromWallpaper(path);
    }

    // ------------------------------------------------------------------
    // Previewing
    //
    // The picker browses palettes; the desktop follows. The preview is a
    // separate palette, so leaving the picker restores the committed one
    // exactly -- the wallpaper palette is never overwritten by a preset.
    // ------------------------------------------------------------------

    function previewFor(index) {
        if (index < 0) return null;
        if (index === 0)
            return root.wallpaperPalette;      // the wallpaper is entry 0
        const theme = root.themes[index - 1];
        if (!theme) return null;
        return root.merged(theme.colors || {});
    }

    function setPreview(palette) {
        root.previewPalette = palette || null;
    }

    // ------------------------------------------------------------------
    // Hyprland
    // ------------------------------------------------------------------

    // The whole border module is written in place: hyprland watches the
    // required file with inotify (IN_CLOSE_WRITE), so closing the write
    // reloads its config and the new borders apply at runtime. Nothing is
    // pushed over IPC.
    function saveHyprTheme() {
        const active1 = root.rgbaHex(root.palette.accent);
        const active2 = root.rgbaHex(root.palette.accentAlt);
        const inactive = root.rgbaHex(root.palette.border);

        const lua = "-- Generated by the theme engine. Hyprland reloads the config when this file changes.\n"
                  + "return {\n"
                  + "    active = { colors = { \"" + active1 + "\", \"" + active2 + "\" }, angle = 45 },\n"
                  + "    inactive = \"" + inactive + "\",\n"
                  + "}\n";

        hyprThemeWriter.command = ["sh", "-c",
            "f=\"$1\"; mkdir -p \"$(dirname \"$f\")\"; "
            + "if [ -f \"$f\" ] && printf '%s' \"$2\" | cmp -s - \"$f\"; then exit 0; fi; "
            + "printf '%s' \"$2\" > \"$f\"",
            "sh", root.hyprThemePath, lua];
        hyprThemeWriter.running = true;
    }

    // ------------------------------------------------------------------
    // State
    // ------------------------------------------------------------------

    function saveState() {
        // Written through a process rather than FileView.setText(): a write
        // that lands while the view is still loading gets dropped, and the
        // theme state is not something that may go missing.
        const json = JSON.stringify({
            "mode": root.mode,
            "preset": root.presetName,
            "palette": root.palette
        });
        stateWriter.command = ["sh", "-c",
            "mkdir -p \"$(dirname \"$1\")\" && printf '%s' \"$2\" > \"$1\"",
            "sh", root.themeConfPath, json];
        stateWriter.running = true;
    }

    function loadState() {
        root.knownWallpaper = root.wallpaperFile;
        const st = stateView.text();
        let data = null;
        if (st && st.trim().length > 0) {
            try {
                data = JSON.parse(st);
            } catch (e) {
                data = null;
            }
        }

        if (!data) {
            root.ready = true;
            root.applyPreset(root.presetName);
            return;
        }

        root.mode = data.mode === "wallpaper" ? "wallpaper" : "preset";
        root.presetName = data.preset || "default";

        if (root.mode === "wallpaper" && data.palette) {
            // the palette was stored, so login does not need matugen
            root.palette = root.merged(data.palette);
            root.wallpaperPalette = root.palette;
            root.saveHyprTheme();
        } else {
            root.applyPreset(root.presetName);
        }

        root.ready = true;
    }

    // ------------------------------------------------------------------
    // Presets
    // ------------------------------------------------------------------

    function rebuildThemeList() {
        const list = [];
        const names = Object.keys(root.presets).sort();
        for (const n of names) {
            const p = root.presets[n];
            list.push({
                "name": n,
                "description": p.description || "",
                "colors": p.colors || {}
            });
        }
        root.themes = list;
        const idx = names.indexOf(root.presetName);
        root.currentIndex = idx >= 0 ? idx : 0;
    }

    onPresetsChanged: root.rebuildThemeList()

    // ------------------------------------------------------------------
    // Processes and file views
    // ------------------------------------------------------------------

    Process {
        id: matugenProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: root.onMatugenOutput(text)
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim().length) console.warn("theme: " + text.trim())
        }
    }

    Process {
        id: hyprThemeWriter
        running: false
    }

    Process {
        id: stateWriter
        running: false
    }

    // The presets, read once so the shell never renders with an empty palette.
    FileView {
        id: presetsView
        path: root.presetsPath
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }

    // The theme state, written by saveState() and read once at startup.
    FileView {
        id: stateView
        path: root.themeConfPath
        blockLoading: true
        printErrors: false
    }

    // The wallpaper picker writes wallpaper.conf; the engine follows it.
    FileView {
        id: wallpaperView
        path: root.wallpaperConfPath
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }

    readonly property var presets: {
        const t = presetsView.text();
        if (!t || t.trim() === "") return {};
        try {
            return JSON.parse(t);
        } catch (e) {
            console.warn("theme: malformed presets.json");
            return {};
        }
    }

    readonly property string wallpaperFile: wallpaperView.text().trim()

    onWallpaperFileChanged: {
        if (!root.ready) return;
        const path = root.wallpaperFile;
        if (path === "" || path === root.knownWallpaper) return;
        root.knownWallpaper = path;
        root.setWallpaper(path);
    }

    Component.onCompleted: root.loadState()
}
