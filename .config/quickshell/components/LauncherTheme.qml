pragma Singleton

import Quickshell
import QtQuick

/*
 * Adapter that exposes the theme engine's palette through the API the 43PR
 * launcher expects (bg / accent / text / ...). The launcher sets `source` to
 * the engine theme object; every other module can use it too.
 */
Singleton {
    id: root

    // the engine theme object (set by whoever instantiates the launcher)
    property var source: null

    readonly property color bg: source ? source.bgBase : "#1a1b26"
    readonly property color border: source ? source.bgBorder : "#32364a"
    readonly property color accent: source ? source.accentPrimary : "#7aa2f7"
    readonly property color accent2: source ? source.accentCyan : "#7dcfff"
    readonly property color text: source ? source.textPrimary : "#c0caf5"
    readonly property color textDim: source ? source.textMuted : "#565f89"

    property real bgAlpha: 0.92

    readonly property string fontFamily: "JetBrainsMono Nerd Font"
    readonly property string iconFont: "JetBrainsMono Nerd Font"

    readonly property int animFast: 100
    readonly property int animMed: 200
    readonly property int animSlow: 280

    function alpha(c, a) {
        if (!c) return "transparent";
        return Qt.rgba(c.r, c.g, c.b, a);
    }
}
