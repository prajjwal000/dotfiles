// A 43PR-style wallpaper / lock-theme carousel.
//
// The picker is a horizontal strip of tiles in 3D perspective: the tile in the
// middle of the screen is the biggest one, the tiles next to it tilt away
// from the viewer, shrink with a falloff curve and fade out towards the
// edges. The strip loops forever (the model is repeated and the view is
// silently shifted back to the middle copy), so there is never an end.
//
// The geometry is the port of 43pr's wallpaper picker (modules/wallpapers);
// the settings slider panel is deliberately left out.
//
// Rules that keep the shell responsive:
//   - the model is empty while the picker is closed, so not a single tile
//     (and not a single decoded image) exists until it is opened
//   - `AnimatedImage` is only used for real GIFs, and only for the active tile
//   - every image is decoded at the tile size (`sourceSize`), never at 4K
//
// Everything lives in one scope on purpose: wrapping the content in a
// `Component` would put the ListView out of reach of the outer functions
// (QML ids inside a Component are not visible outside of it).

import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import "../theme-switcher"

Scope {
    id: root

    property var theme: Theme
    property string font: "JetBrainsMono Nerd Font"

    // list of { path: String, label: String, sublabel: String, animated: bool }
    property var model: []
    property string title: ""
    property string hint: ""
    property string emptyText: "nothing here yet"
    property bool visible: false

    // optional category rail (folder names, "" is the root folder)
    property var categories: []
    property string category: ""
    signal categoryPicked(string name)

    signal selected(var item)
    signal closed()

    // ---- geometry -------------------------------------------------------
    // Everything is relative to the screen, so the picker looks the same on
    // any resolution.
    readonly property real ui: Screen.height / 1080
    readonly property real uiW: Screen.width / 1920
    readonly property real axisLen: Screen.width
    readonly property real axisU: axisLen / 1920
    readonly property real refHeight: 520

    property int tileCount: 6          // tiles that fit across the screen
    property real tileWidth: 1.25      // size along the strip
    property real tileHeight: 0.92     // size across the strip
    property real baseSpacing: 10      // gap between tiles
    property real zoomScale: 1.0       // size of the centered tile
    property real edgeScale: 0.62      // size of the outermost tiles
    property real edgeSpacing: 80      // how far the outer tiles are pulled in
    property real edgeCurve: 1.0       // curve of the pull-in
    property real edgeFade: 0          // fade towards the edges (0 = off)
    property real edgeFadeWidth: 0.45
    property real sizeCurve: 2.0       // curve of the size falloff
    property real tiltAngle: -24       // 3D tilt at the edges
    property real tiltDepth: 3.0       // perspective depth
    property real tiltCurve: 1.25
    property real skewFactor: 0
    property real parallax: 0.28
    property real shadowOpacity: 0.5
    property real activeOpacity: 1.0
    property real inactiveOpacity: 1.0
    property int animDuration: 260

    // ---- intro animation -------------------------------------------------
    property real intro: 0
    NumberAnimation on intro {
        from: 0; to: 1; duration: 320; easing.type: Easing.OutCubic
    }
    property real fade: 0
    NumberAnimation on fade {
        from: 0; to: 1; duration: 320; easing.type: Easing.InOutQuad
    }

    function open() {
        root.visible = true;
        list.userMoved = false;
    }

    function close() {
        root.visible = false;
        root.closed();
    }

    // Pick the tile that is currently in the middle.
    function activateCurrent() {
        if (list.count > 0) list.activateCurrent();
    }

    // ------------------------------------------------------------------
    // The window
    // ------------------------------------------------------------------

    PanelWindow {
        id: picker
        visible: root.visible
        color: "transparent"
        implicitWidth: Screen.width
        implicitHeight: Screen.height

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        WlrLayershell.namespace: "quickshell-carousel"

        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 1
        aboveWindows: true

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        // --------------------------------------------------------------
        // The strip
        // --------------------------------------------------------------
        ListView {
            id: list

            readonly property real overscan: Math.abs(root.edgeSpacing) * root.axisU + tileLen
            width: root.axisLen + 2 * overscan
            height: tileCross
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            z: 1
            focus: true
            orientation: ListView.Horizontal
            spacing: root.baseSpacing * root.axisU
            clip: false
            cacheBuffer: tileLen
            boundsBehavior: Flickable.StopAtBounds

            // The tiles only exist while the picker is open: an empty model
            // means no delegate, and therefore no image.
            readonly property var items: root.visible ? root.model : []

            // ---- infinite loop -------------------------------------
            // The model is the wallpaper list repeated `reps` times (an odd
            // number, so there is a middle copy). `index` is therefore a
            // virtual index; the real item is index % n. Before every move
            // the view is shifted by whole copies so it always sits near
            // the middle copy. The copies look identical, so the shift is
            // invisible and the strip never reaches an end.
            readonly property int n: list.items.length
            function gcd(a, b) { return b === 0 ? a : gcd(b, a % b) }
            readonly property int nc: n > 0 ? Math.round(n / gcd(n, 1)) : 0
            readonly property int halfVisible: Math.ceil(viewportCenter / Math.max(1, step)) + 2
            readonly property int sideCopies: nc > 0 ? Math.ceil(halfVisible / nc) + 1 : 0
            readonly property int reps: 2 * sideCopies + 1
            readonly property int midStart: sideCopies * nc
            property bool switching: false
            model: list.switching || nc <= 0 ? [] : list.virtualModel

            readonly property var virtualModel: {
                if (list.nc <= 0) return [];
                const out = [];
                const total = list.nc * list.reps;
                for (let i = 0; i < total; i++) out.push(list.items[i % list.n]);
                return out;
            }

            // ---- geometry -----------------------------------------
            readonly property real tileCross: root.refHeight * root.ui * root.tileHeight
            readonly property real tileLen: Math.max(1, (root.axisLen / Math.max(1, root.tileCount)
                                                        - (10 + root.baseSpacing) * root.axisU)
                                                      * root.tileWidth)
            readonly property real step: tileLen + root.baseSpacing * root.axisU
            readonly property real viewportCenter: width / 2
            readonly property real falloffRadius: root.axisLen / 2
            readonly property real sideMargin: Math.max(0, viewportCenter - tileLen / 2)

            leftMargin: sideMargin
            rightMargin: sideMargin

            property int selectedIndex: 0
            property int scrollIndex: 0
            property bool ready: false
            property bool userMoved: false
            property bool jumping: false
            property real wheelAcc: 0

            function setPos(v) { contentX = v; }
            function mod(a, m) { return ((a % m) + m) % m }
            function centerX(i) { return i * step - sideMargin; }

            function centerOnStart() {
                if (userMoved || n <= 0) return
                selectedIndex = midStart + Math.floor((nc - 1) / 2)
                scrollIndex = selectedIndex
                jumping = true
                setPos(centerX(scrollIndex))
                jumping = false
                ready = true
            }

            function reanchor() {
                if (n <= 0) return
                selectedIndex = midStart + mod(selectedIndex, nc)
                scrollIndex = midStart + mod(scrollIndex, nc)
                jumping = true
                setPos(centerX(scrollIndex))
                jumping = false
            }

            function recenter() {
                if (count <= 0) return
                if (!userMoved) { centerOnStart(); return; }
                jumping = true
                setPos(centerX(scrollIndex))
                jumping = false
            }

            // Shifts the view (and the indices) by whole copies so the
            // centered tile stays in the middle copy.
            function normalize() {
                if (n <= 0 || step <= 0) return
                const c = Math.round((contentX + sideMargin) / step)
                const k = Math.floor((c - midStart) / nc)
                if (k === 0) return
                const shift = k * nc
                jumping = true
                setPos(contentX - shift * step)
                selectedIndex = selectedIndex - shift
                scrollIndex = scrollIndex - shift
                jumping = false
            }

            function activateCurrent() {
                if (n <= 0) return
                const item = list.items[mod(selectedIndex, n)]
                if (item) root.selected(item)
                root.close()
            }

            function moveSelection(delta) {
                if (n <= 0) return
                normalize()
                const next = selectedIndex + delta
                selectedIndex = next
                scrollIndex = next
                setPos(centerX(next))
            }

            function wheelScroll(wheel) {
                const d = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x
                userMoved = true
                wheelAcc += d
                while (Math.abs(wheelAcc) >= 120) {
                    const dir = wheelAcc > 0 ? -1 : 1
                    moveSelection(dir)
                    wheelAcc += dir * 120
                }
                wheel.accepted = true
            }

            onCountChanged: {
                if (count <= 0) return
                if (!userMoved) centerOnStart(); else reanchor();
            }
            onWidthChanged: Qt.callLater(recenter)
            onTileLenChanged: Qt.callLater(recenter)
            onStepChanged: Qt.callLater(recenter)

            Behavior on contentX {
                enabled: list.ready && !list.jumping
                SmoothedAnimation { duration: root.animDuration }
            }

            // ---- the tiles -----------------------------------------
            delegate: Item {
                id: delegateItem

                required property int index

                width: list.tileLen
                height: list.tileCross

                readonly property bool cellActive: index === list.selectedIndex

                readonly property real baseCenter: (x - list.contentX) + list.tileLen / 2
                readonly property real distance: Math.abs(baseCenter - list.viewportCenter)
                readonly property real fraction: Math.min(1, distance / list.falloffRadius)
                readonly property real compression: Math.pow(fraction, root.edgeCurve)
                readonly property real edgeOffset: {
                    const amount = root.edgeSpacing * root.axisU * compression
                    return baseCenter < list.viewportCenter ? amount : -amount;
                }
                readonly property real drawnCenter: baseCenter + edgeOffset
                readonly property real drawnFraction: Math.min(1, Math.abs(drawnCenter - list.viewportCenter) / list.falloffRadius)
                readonly property real scaleFactor: root.zoomScale
                    + (root.edgeScale - root.zoomScale) * Math.pow(drawnFraction, root.sizeCurve)
                readonly property real fadeFactor: {
                    if (!(root.edgeFade > 0)) return 1
                    const w = root.edgeFadeWidth > 0 ? root.edgeFadeWidth : 0.35
                    const t = Math.max(0, Math.min(1, (drawnFraction - (1 - w)) / w))
                    return 1 - root.edgeFade * t * t * (3 - 2 * t)
                }

                readonly property real contentW: list.tileLen * scaleFactor
                readonly property real contentH: list.tileCross * Math.min(1, scaleFactor)

                // ---- 3D tilt -----------------------------------------
                readonly property real tiltRad: (drawnCenter < list.viewportCenter ? -1 : 1)
                    * root.tiltAngle * Math.pow(drawnFraction, root.tiltCurve) * Math.PI / 180
                readonly property matrix4x4 tiltMatrix: {
                    const a = tiltRad
                    if (Math.abs(a) < 1e-4) return Qt.matrix4x4()
                    const c = Math.cos(a), sn = Math.sin(a)
                    const cx = contentW / 2, cy = contentH / 2
                    const d = Math.max(1, contentW * root.tiltDepth)
                    return Qt.matrix4x4(
                        c + cx * sn / d, 0, sn - cx * c / d, cx * (1 - c) - cx * cx * sn / d,
                        cy * sn / d,     1, -cy * c / d,     -cy * sn * cx / d,
                        0,               0, 1,               0,
                        sn / d,          0, -c / d,          1 - sn * cx / d)
                }

                z: cellActive ? 1000 : Math.round(scaleFactor * 100)

                Item {
                    id: content
                    width: delegateItem.contentW
                    height: delegateItem.contentH
                    x: (delegateItem.width - width) / 2 + delegateItem.edgeOffset
                    y: (delegateItem.height - height) / 2
                    opacity: delegateItem.fadeFactor
                    transform: Matrix4x4 { matrix: delegateItem.tiltMatrix }

                    readonly property var item: list.n > 0 ? list.items[index % list.n] : null
                    readonly property string path: item && item.path ? item.path : ""
                    // the small thumbnail when there is one (4K wallpapers take
                    // a moment to decode), the original for animated files
                    readonly property string still: item && item.thumb ? item.thumb : path
                    readonly property bool isGif: path.toLowerCase().endsWith(".gif")
                    readonly property bool isVideo: /\.(mp4|mkv|webm|mov)$/i.test(path)

                    // shadow: only the centered tile gets one. A layer effect
                    // per tile would double the decodes and the render
                    // targets, and the outer tiles are faded anyway.
                    Image {
                        id: shadowImage
                        anchors.fill: parent
                        source: image.source
                        sourceSize.width: image.sourceSize.width
                        sourceSize.height: image.sourceSize.height
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        smooth: true
                        visible: root.shadowOpacity > 0 && delegateItem.cellActive
                        opacity: root.shadowOpacity
                        layer.enabled: visible
                        layer.effect: MultiEffect { brightness: -1 }
                        transform: Shear { xFactor: root.skewFactor }
                    }

                    // the wallpaper / preview
                    Item {
                        id: frame
                        anchors.fill: parent
                        clip: true
                        layer.enabled: root.parallax > 0
                        layer.smooth: true
                        transform: Shear { xFactor: root.skewFactor }

                        readonly property real offset: Math.max(-1, Math.min(1,
                            (delegateItem.drawnCenter - list.viewportCenter) / list.falloffRadius))
                        readonly property real extraW: width * root.parallax

                        Item {
                            x: -frame.extraW * (1 + frame.offset) / 2
                            width: frame.width + frame.extraW
                            height: frame.height

                            Image {
                                id: image
                                anchors.fill: parent
                                opacity: delegateItem.cellActive ? root.activeOpacity : root.inactiveOpacity
                                Behavior on opacity { NumberAnimation { duration: 150 } }
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: false
                                smooth: true
                                source: content.still !== "" ? "file://" + content.still : ""
                                sourceSize.width: list.tileLen * root.zoomScale
                                sourceSize.height: list.tileCross
                            }

                            // Only a real GIF is animated, and only while it
                            // is the selected tile. The still image above
                            // shows the first frame of a GIF, so a tile is
                            // never empty.
                            AnimatedImage {
                                id: gifImage
                                anchors.fill: parent
                                source: content.isGif && delegateItem.cellActive
                                    ? "file://" + content.path : ""
                                visible: status === AnimatedImage.Ready
                                playing: visible
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                                cache: false
                                sourceSize.width: list.tileLen * root.zoomScale
                                sourceSize.height: list.tileCross
                            }

                            // video tiles have no still frame: mark them
                            Text {
                                anchors.centerIn: parent
                                visible: content.isVideo
                                text: "󰍞"
                                color: root.theme.textPrimary
                                font.pixelSize: 26 * root.ui
                                font.family: root.font
                            }
                        }
                    }

                    // active tile frame + label
                    Rectangle {
                        anchors.fill: parent
                        radius: 6
                        color: "transparent"
                        border.width: delegateItem.cellActive ? 2 : 0
                        border.color: root.theme.accentPrimary
                        visible: delegateItem.cellActive
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 6 * root.ui
                        text: content.item && content.item.label !== undefined ? content.item.label : ""
                        color: root.theme.textPrimary
                        font.pixelSize: 12 * root.ui
                        font.family: root.font
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        visible: text !== ""
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            list.userMoved = true;
                            list.selectedIndex = delegateItem.index;
                            list.scrollIndex = delegateItem.index;
                            list.setPos(list.centerX(delegateItem.index));
                            list.activateCurrent();
                        }
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                onWheel: wheel => list.wheelScroll(wheel)
            }
        }

        // --------------------------------------------------------------
        // Header
        // --------------------------------------------------------------
        Item {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 24 * root.ui
            height: 40 * root.ui
            opacity: root.fade

            Text {
                id: titleText
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.title
                color: root.theme.textPrimary
                font.pixelSize: 20 * root.ui
                font.family: root.font
                font.bold: true
                font.letterSpacing: 2
            }

            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.model.length + (root.model.length === 1 ? " item" : " items")
                color: root.theme.textMuted
                font.pixelSize: 13 * root.ui
                font.family: root.font
            }
        }

        // --------------------------------------------------------------
        // Category rail
        // --------------------------------------------------------------
        Item {
            id: categoryBar
            visible: root.categories.length > 0
            opacity: root.fade
            z: 5
            width: root.categories.length * 130 * root.ui + 80 * root.ui
            height: 44 * root.ui
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 70 * root.ui

            Repeater {
                model: root.categories
                delegate: Text {
                    id: cat
                    required property string modelData
                    required property int index

                    readonly property bool selected: modelData === root.category

                    text: modelData === "" ? "Main" : modelData
                    width: 110 * root.ui
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                    x: categoryBar.width / 2 - width / 2
                      + (index - (root.categories.length - 1) / 2) * 130 * root.ui
                    y: (categoryBar.height - height) / 2
                    transformOrigin: Item.Center
                    scale: selected ? 1.2 : 1
                    opacity: selected ? 1 : 0.55
                    color: root.theme.textPrimary
                    font.family: root.font
                    font.pixelSize: 13 * root.ui
                    font.letterSpacing: 2

                    Behavior on scale { NumberAnimation { duration: 180 } }
                    Behavior on opacity { NumberAnimation { duration: 180 } }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.categoryPicked(cat.modelData)
                    }
                }
            }
        }

        // --------------------------------------------------------------
        // Footer hints
        // --------------------------------------------------------------
        Item {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 22 * root.ui
            height: 26 * root.ui
            opacity: root.fade

            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "← →  browse     ⏎  select     esc  close"
                color: root.theme.textMuted
                font.pixelSize: 12 * root.ui
                font.family: root.font
            }

            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.hint
                color: root.theme.textMuted
                font.pixelSize: 12 * root.ui
                font.family: root.font
                visible: root.hint !== ""
            }
        }

        // --------------------------------------------------------------
        // Empty state
        // --------------------------------------------------------------
        Text {
            anchors.centerIn: parent
            visible: root.visible && root.model.length === 0
            text: root.emptyText
            color: root.theme.textMuted
            font.pixelSize: 16 * root.ui
            font.family: root.font
        }

        // --------------------------------------------------------------
        // Keyboard
        // --------------------------------------------------------------
        Item {
            id: keyCatcher
            anchors.fill: parent
            focus: root.visible

            Keys.onPressed: event => {
                const key = event.key
                if (key === Qt.Key_Escape) {
                    event.accepted = true;
                    root.close();
                } else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
                    event.accepted = true;
                    list.activateCurrent();
                } else if (key === Qt.Key_Left || key === Qt.Key_A) {
                    event.accepted = true;
                    list.userMoved = true;
                    list.moveSelection(-1);
                } else if (key === Qt.Key_Right || key === Qt.Key_D) {
                    event.accepted = true;
                    list.userMoved = true;
                    list.moveSelection(1);
                } else if (key === Qt.Key_Home) {
                    event.accepted = true;
                    list.userMoved = true;
                    list.selectedIndex = list.midStart;
                    list.scrollIndex = list.selectedIndex;
                    list.setPos(list.centerX(list.scrollIndex));
                } else if (key === Qt.Key_End) {
                    event.accepted = true;
                    list.userMoved = true;
                    list.selectedIndex = list.midStart + list.nc - 1;
                    list.scrollIndex = list.selectedIndex;
                    list.setPos(list.centerX(list.scrollIndex));
                }
            }
        }
    }
}
