pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import qs.wallpaper

/*
 * Theme engine.
 *
 * 43pr semantics, reimplemented in QML:
 *   - one semantic vocabulary (bg / fg / accent / border / ...)
 *   - every palette is merged onto the default palette, so it is always complete
 *   - a palette comes from a preset (presets.json) or from matugen (wallpaper)
 *   - appearance (light/dark) is inferred from the background luminance
 *
 * Two consumers:
 *   - quickshell: the palette is applied in memory (instant)
 *   - hyprland:   the accent/border colors are pushed with hyprctl
 */
Singleton {
    id: root

    // ------------------------------------------------------------------
    // Paths
    // ------------------------------------------------------------------

    readonly property string home: Quickshell.env("HOME")

    // The shell's own directory. Using it (instead of a hardcoded
    // ~/.config/quickshell) means the very same config can be staged
    // somewhere else and run from there.
    readonly property string configDir: Quickshell.env("QS_CONFIG_DIR") || Quickshell.shellDir
    readonly property string presetsPath: configDir + "/presets.json"
    readonly property string wallpaperConfPath: configDir + "/wallpaper.conf"
    readonly property string stateDir: Quickshell.env("QS_STATE_DIR")
        || (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/quickshell"
    readonly property string statePath: stateDir + "/theme.json"
    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME")
        || home + "/.cache") + "/quickshell"

    // ------------------------------------------------------------------
    // Semantic vocabulary (43pr's default.toml, trimmed to what is used)
    //
    // The base palette is Tokyo Night: it is what the shell falls back to
    // when there is no preset and no state file, so the bar is never a
    // black-and-white box.
    // ------------------------------------------------------------------

    readonly property var defaultPalette: ({
        "bg":           "#16161e",
        "bg_panel":     "#1a1b26",
        "bg_card":      "#1f2335",
        "bg_track":     "#24283b",
        "bg_hover":     "#292e42",
        "fg":           "#c0caf5",
        "fg_soft":      "#a9b1d6",
        "fg_dim":       "#9aa5ce",
        "fg_muted":     "#7982a9",
        "fg_faint":     "#565f89",
        "fg_dark":      "#414868",
        "accent":       "#7aa2f7",
        "accent2":      "#7dcfff",
        "highlight":    "#7dcfff",
        "border":       "#292e42",
        "border_strong":"#7aa2f7",
        "border_accent":"#3b4261",
        "danger":       "#f7768e",
        "urgent":       "#ff7a93",
        "ok":           "#9ece6a",
        "cursor":       "#c0caf5",
        "cursor_text":  "#16161e",
        "selection_bg": "#33467c",
        "selection_fg": "#c0caf5",
        "url":          "#73daca"
    })

    // ------------------------------------------------------------------
    // State
    // ------------------------------------------------------------------

    property var palette: root.defaultPalette      // always complete
    property string mode: "preset"                 // "preset" | "wallpaper"
    property string presetName: "default"
    property string wallpaper: ""
    property string wallpaperKind: "image"         // "image" | "video"
    property string appearance: "dark"
    property var themes: []                        // list view model for the picker
    property int currentIndex: 0
    property int previewIndex: -1
    property bool ready: false
    property string lastError: ""

    // ------------------------------------------------------------------
    // Consumer-facing palette (kept API-compatible with the old theme object)
    // ------------------------------------------------------------------

    readonly property color bgBase:       palette.bg || "#16161e"
    readonly property color bgSurface:    palette.bg_panel || "#1a1b26"
    readonly property color bgSelected:   palette.bg_card || "#1f2335"
    readonly property color bgCard:       palette.bg_card || "#1f2335"
    readonly property color bgTrack:      palette.bg_track || "#24283b"
    readonly property color bgHover:      palette.bg_hover || "#292e42"
    readonly property color bgBorder:     palette.border || "#292e42"
    readonly property color bgOverlay:    "#88000000"

    readonly property color textPrimary:  palette.fg || "#c0caf5"
    readonly property color textSecondary:palette.fg_soft || "#a9b1d6"
    readonly property color textMuted:    palette.fg_muted || "#7982a9"
    readonly property color textFaint:    palette.fg_faint || "#565f89"

    readonly property color accentPrimary: palette.accent || "#7aa2f7"
    readonly property color accentCyan:    palette.accent2 || "#7dcfff"
    readonly property color accentGreen:   palette.ok || "#9ece6a"
    readonly property color accentOrange:  palette.urgent || "#ff7a93"
    readonly property color accentRed:     palette.danger || "#f7768e"

    readonly property color urgencyLow:      textMuted
    readonly property color urgencyNormal:   accentPrimary
    readonly property color urgencyCritical: accentRed
    readonly property color batteryGood:     accentGreen
    readonly property color batteryWarning:  accentOrange
    readonly property color batteryCritical: accentRed

    readonly property int count: themes.length
    readonly property string currentName: presetName
    readonly property string currentFamily: mode === "wallpaper" ? "wallpaper" : "presets"

    // ------------------------------------------------------------------
    // Palette helpers
    // ------------------------------------------------------------------

    // 43pr's invariant: overlay onto the default palette -> never missing a key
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

    function inferAppearance(pal, hint) {
        if (hint === "light" || hint === "dark") return hint;
        return root.luminance(pal.bg) > 0.5 ? "light" : "dark";
    }

    function rgba(hex, alpha) {
        const h = (hex || "#000000").replace("#", "").substring(0, 6);
        const r = parseInt(h.substring(0, 2), 16);
        const g = parseInt(h.substring(2, 4), 16);
        const b = parseInt(h.substring(4, 6), 16);
        return "rgba(" + r + "," + g + "," + b + "," + (alpha || "ff") + ")";
    }

    // ------------------------------------------------------------------
    // matugen: the only external call of the engine
    // ------------------------------------------------------------------

    function roleColor(json, role, mode) {
        const colors = json && json.colors;
        if (!colors || !colors[role]) return null;
        const entry = (mode && colors[role][mode]) ? colors[role][mode]
                    : (colors[role].default ? colors[role].default : null);
        if (!entry || !entry.color) return null;
        return entry.color.toLowerCase();
    }

    // 43pr's matugen -> semantic mapping
    function fromMatugen(json, mode) {
        const d = root.defaultPalette;
        const pick = (role, fallback) => {
            const v = root.roleColor(json, role, mode);
            return v || fallback;
        };
        return {
            "bg":            pick("surface_container_lowest", d.bg),
            "bg_panel":      pick("surface", d.bg_panel),
            "bg_card":       pick("surface_container_low", d.bg_card),
            "bg_track":      pick("surface_container", d.bg_track),
            "bg_hover":      pick("surface_container_high", d.bg_hover),
            "fg":            pick("on_surface", d.fg),
            "fg_soft":       pick("on_surface", d.fg_soft),
            "fg_dim":        pick("on_surface_variant", d.fg_dim),
            "fg_muted":      pick("outline", d.fg_muted),
            "fg_faint":      pick("outline_variant", d.fg_faint),
            "fg_dark":       pick("outline", d.fg_dark),
            "accent":        pick("primary", d.accent),
            "accent2":       pick("secondary", d.accent2),
            "highlight":     pick("secondary", d.highlight),
            "border":        pick("outline_variant", d.border),
            "border_strong": pick("primary", d.border_strong),
            "border_accent": pick("outline_variant", d.border_accent),
            "danger":        pick("error", d.danger),
            "urgent":        pick("error", d.urgent),
            "ok":            pick("tertiary", d.ok),
            "cursor":        pick("primary", d.cursor),
            "cursor_text":   pick("on_primary", d.cursor_text),
            "selection_bg":  pick("primary_container", d.selection_bg),
            "selection_fg":  pick("on_primary_container", d.selection_fg),
            "url":           pick("primary", d.url)
        };
    }

    // ------------------------------------------------------------------
    // Applying a palette
    // ------------------------------------------------------------------

    function applyPalette(colors, hint, persist) {
        const pal = root.merged(colors);
        root.palette = pal;
        root.appearance = root.inferAppearance(pal, hint);
        root.pushToHyprland();
        if (persist !== false) root.saveState();
    }

    function applyPreset(name, persist) {
        const preset = root.presets[name];
        if (!preset) {
            root.lastError = "no such preset: " + name;
            return false;
        }
        root.mode = "preset";
        root.presetName = name;
        root.applyPalette(preset.colors || {}, preset.appearance, persist);
        return true;
    }

    // Legacy API used by the picker: index into the themes list
    function setTheme(index) {
        if (index < 0 || index >= root.themes.length) return;
        root.applyPreset(root.themes[index].name);
    }

    function setMode(newMode) {
        if (newMode === "wallpaper") {
            root.mode = "wallpaper";
            if (root.wallpaper) root.generateFromWallpaper(root.wallpaper);
            else root.saveState();
        } else {
            root.mode = "preset";
            root.applyPreset(root.presetName);
        }
    }

    function toggleMode() {
        root.setMode(root.mode === "wallpaper" ? "preset" : "wallpaper");
    }

    // Called by the wallpaper picker when a wallpaper is applied.
    function setWallpaper(path, kind) {
        root.wallpaper = path || "";
        root.wallpaperKind = kind || root.kindOf(root.wallpaper);
        if (root.mode === "wallpaper" && root.wallpaper)
            root.generateFromWallpaper(root.wallpaper);
        else
            root.saveState();
    }

    function kindOf(path) {
        const p = (path || "").toLowerCase();
        return p.endsWith(".mp4") || p.endsWith(".mkv") || p.endsWith(".webm") || p.endsWith(".mov")
            ? "video" : "image";
    }

    // matugen image <file> -m <mode> -t scheme-tonal-spot --json hex -q
    function generateFromWallpaper(path) {
        if (!path || !path.toString().length) return;
        root.wallpaper = path;
        root.lastError = "";
        matugenProc.command = ["matugen", "image", path.toString(),
                               "-m", root.appearance,
                               "-t", "scheme-tonal-spot",
                               "--json", "hex", "-q"];
        matugenProc.running = true;
    }

    function onMatugenOutput(text) {
        let json;
        try {
            json = JSON.parse(text);
        } catch (e) {
            root.lastError = "matugen returned invalid JSON";
            return;
        }
        root.mode = "wallpaper";
        root.applyPalette(root.fromMatugen(json, root.appearance), null, true);
    }

    // ------------------------------------------------------------------
    // Hyprland
    // ------------------------------------------------------------------

    function pushToHyprland() {
        const active = root.rgba(root.palette.accent, "ff") + " "
                     + root.rgba(root.palette.accent2 || root.palette.accent, "ff") + " 45deg";
        const inactive = root.rgba(root.palette.border, "ff");
        hyprPush.command = ["sh", "-c",
            "hyprctl keyword general:col.active_border \"$1\"; "
            + "hyprctl keyword general:col.inactive_border \"$2\"",
            "sh", active, inactive];
        hyprPush.running = true;

        bordersWriter.command = ["sh", "-c",
            "mkdir -p \"$(dirname \"$1\")\" && printf '%s\\n' \"$2\" > \"$1\"",
            "sh", root.cacheDir + "/hypr-borders.conf",
            "general {\n    col.active_border = " + active + "\n"
            + "    col.inactive_border = " + inactive + "\n}"];
        bordersWriter.running = true;
    }

    // ------------------------------------------------------------------
    // Wallpaper
    // ------------------------------------------------------------------

    function restoreWallpaper() {
        if (!root.wallpaper) return;
        if (root.wallpaperKind === "video") {
            wallpaperProc.command = ["sh", "-c",
                "pkill -x mpvpaper >/dev/null 2>&1; "
                + "setsid -f mpvpaper -o \"no-audio loop hwdec=auto\" '*' \"$1\"",
                "sh", root.wallpaper];
        } else {
            wallpaperProc.command = ["sh", "-c",
                "awww img \"$1\" --transition-type none", "sh", root.wallpaper];
        }
        wallpaperProc.running = true;
    }

    // ------------------------------------------------------------------
    // State persistence
    // ------------------------------------------------------------------

    function saveState() {
        stateView.setText(JSON.stringify({
            "mode": root.mode,
            "preset": root.presetName,
            "wallpaper": root.wallpaper,
            "wallpaperKind": root.wallpaperKind,
            "appearance": root.appearance,
            "palette": root.palette
        }));
    }

    function loadState() {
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
        root.wallpaper = data.wallpaper || "";
        root.wallpaperKind = data.wallpaperKind || "image";
        root.appearance = data.appearance || "dark";

        if (root.mode === "wallpaper" && data.palette) {
            // the palette is stored, so login does not need matugen
            root.applyPalette(data.palette, root.appearance, false);
        } else {
            root.applyPreset(root.presetName, false);
        }
        root.ready = true;
        root.restoreWallpaper();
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
                "family": p.family || "presets",
                "description": p.description || "",
                "appearance": p.appearance || "dark",
                "colors": p.colors || {}
            });
        }
        root.themes = list;
        const idx = names.indexOf(root.presetName);
        root.currentIndex = idx >= 0 ? idx : 0;
    }

    onPresetsChanged: root.rebuildThemeList()

    // Live preview while browsing the list
    onPreviewIndexChanged: {
        if (root.previewIndex >= 0 && root.previewIndex < root.themes.length) {
            const t = root.themes[root.previewIndex];
            const preset = root.presets[t.name];
            if (preset) root.applyPalette(preset.colors || {}, preset.appearance, false);
        } else if (root.ready) {
            // back to the active theme
            if (root.mode === "wallpaper" && root.palette)
                root.applyPalette(root.palette, root.appearance, false);
            else
                root.applyPreset(root.presetName, false);
        }
    }

    // ------------------------------------------------------------------
    // Processes / file views
    // ------------------------------------------------------------------

    Process {
        id: matugenProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: root.onMatugenOutput(text)
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim().length) root.lastError = text.trim()
        }
    }

    Process {
        id: hyprPush
        running: false
    }

    Process {
        id: bordersWriter
        running: false
    }

    Process {
        id: wallpaperProc
        running: false
    }

    // Presets: one JSON file, read through a blocking load so the shell never
    // renders with an empty palette.
    FileView {
        id: presetsView
        path: root.presetsPath
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound)
                root.lastError = "presets.json not found at " + root.presetsPath;
        }
    }

    // Engine state (mode / preset / wallpaper / palette). Written with
    // setText(), read once at startup.
    FileView {
        id: stateView
        path: root.statePath
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) {
                // no state yet: start from the default preset
                root.ready = true;
                root.applyPreset(root.presetName);
            }
        }
    }

    // The wallpaper picker writes wallpaper.conf; the engine follows it.
    FileView {
        id: wallpaperView
        path: root.wallpaperConfPath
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
            root.lastError = "malformed presets.json";
            return {};
        }
    }

    readonly property string wallpaperFile: wallpaperView.text().trim()

    onWallpaperFileChanged: {
        if (!root.ready) return;            // the engine state is authoritative
        if (root.wallpaperFile !== "" && root.wallpaperFile !== root.wallpaper)
            root.setWallpaper(root.wallpaperFile, root.kindOf(root.wallpaperFile));
    }

    // The wallpaper picker tells us directly when a wallpaper is applied.
    // A file watcher alone is not enough: a watcher cannot be attached to a
    // file that does not exist yet, and the mtime based fallback would need
    // a poll.
    Connections {
        target: WallpaperService
        function onWallpaperChanged(path) {
            if (!path || path === root.wallpaper) return;
            root.setWallpaper(path, root.kindOf(path));
        }
    }

    Component.onCompleted: root.loadState()
}
