import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.wallpaper

/*
 * The theme picker.
 *
 * One list, one selection, one preview:
 *   - "Wallpaper" is the first entry of the list, the presets follow. There
 *     is no mode switch: picking an entry *is* the choice.
 *   - the left side is a mock of the desktop, painted with the palette of
 *     the selected entry, so a theme is seen in context instead of as a row
 *     of swatches.
 *   - browsing previews (the desktop follows, through a separate preview
 *     palette); picking commits.
 */

Scope {
    id: root
    property var theme: Theme
    property string font: "JetBrainsMono Nerd Font Propo"

    IpcHandler {
        target: "theme"

        function toggle(): void { root.toggle(); }

        // The engine API, exposed so themes can be driven from a script.
        function setMode(mode: string): void { root.theme.setMode(mode); }
        function setTheme(index: int): void { root.theme.setTheme(index); }
    }

    // The list: the wallpaper first, then the presets.
    readonly property var entries: {
        const list = [{
            "kind": "wallpaper",
            "name": "Wallpaper",
            "description": "generated from the current wallpaper",
            "accent": root.theme.wallpaperPalette.accent
        }];
        for (let i = 0; i < root.theme.themes.length; i++) {
            const t = root.theme.themes[i];
            list.push({
                "kind": "preset",
                "name": t.name,
                "description": t.description,
                "accent": t.colors.accent || "#7aa2f7"
            });
        }
        return list;
    }

    // The entry that is in effect right now (wallpaper = 0, presets = n+1).
    readonly property int activeIndex: root.theme.mode === "wallpaper"
        ? 0
        : root.theme.currentIndex + 1

    property int selectedIndex: 0
    property string searchText: ""

    readonly property var filtered: {
        const query = searchText.trim().toLowerCase();
        const result = [];
        for (let i = 0; i < root.entries.length; i++) {
            const e = root.entries[i];
            if (query === "" || e.name.toLowerCase().indexOf(query) >= 0
                        || e.description.toLowerCase().indexOf(query) >= 0)
                result.push({ "entry": e, "index": i });
        }
        return result;
    }

    function close() {
        themePanel.visible = false;
        root.theme.setPreview(null);
    }

    function commit(index) {
        if (index === 0) {
            root.theme.setMode("wallpaper");
        } else {
            root.theme.setTheme(index - 1);
        }
        root.close();
    }

    function move(delta) {
        if (root.filtered.length === 0) return;
        let pos = 0;
        for (let i = 0; i < root.filtered.length; i++) {
            if (root.filtered[i].index === root.selectedIndex) { pos = i; break; }
        }
        pos = Math.max(0, Math.min(root.filtered.length - 1, pos + delta));
        root.selectedIndex = root.filtered[pos].index;
    }

    // The selected entry is what the desktop previews.
    onSelectedIndexChanged: {
        const palette = root.theme.previewFor(root.selectedIndex);
        if (palette) root.theme.setPreview(palette);
    }

    PanelWindow {
        id: themePanel
        visible: false
        focusable: true
        color: "transparent"

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        WlrLayershell.namespace: "quickshell-theme"

        exclusionMode: ExclusionMode.Ignore

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        // Click outside closes the picker. There is no dim overlay: the
        // desktop stays fully visible behind the picker.
        MouseArea {
            anchors.fill: parent
            onClicked: root.close()
        }

        Rectangle {
            id: themeBox
            anchors.centerIn: parent
            width: 780
            height: 470
            radius: 14
            color: root.theme.bgBase
            border.color: root.theme.bgBorder
            border.width: 1

            Behavior on color { ColorAnimation { duration: 150 } }
            Behavior on border.color { ColorAnimation { duration: 150 } }

            RowLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 14

                // ------------------------------------------------------
                // The preview: the desktop, painted with the palette of
                // the selected entry.
                // ------------------------------------------------------
                Rectangle {
                    Layout.preferredWidth: 330
                    Layout.fillHeight: true
                    radius: 10
                    color: root.theme.bgSurface
                    border.color: root.theme.bgBorder
                    border.width: 1
                    clip: true

                    Behavior on color { ColorAnimation { duration: 150 } }

                    // The wallpaper is what the theme is derived from, so
                    // it is what the theme has to be seen on.
                    Image {
                        anchors.fill: parent
                        source: root.theme.wallpaper && root.theme.wallpaperKind === "image"
                                ? "file://" + root.theme.wallpaper : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                        opacity: 0.55
                    }

                    // A scrim, so the mock stays readable over a light
                    // wallpaper as well.
                    Rectangle {
                        anchors.fill: parent
                        color: root.theme.bgBase
                        opacity: 0.35
                    }

                    Column {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 8

                        // The bar, as it looks on the desktop.
                        Rectangle {
                            width: parent.width
                            height: 22
                            radius: 4
                            color: root.theme.bgBase
                            opacity: 0.82
                            border.color: root.theme.bgBorder
                            border.width: 1

                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                spacing: 5

                                Repeater {
                                    model: 3
                                    Rectangle {
                                        width: 12
                                        height: 8
                                        radius: 4
                                        color: root.theme.bgHover
                                    }
                                }
                            }

                            Text {
                                anchors.centerIn: parent
                                text: "12:42"
                                color: root.theme.textPrimary
                                font.pixelSize: 10
                                font.family: root.font
                            }
                        }

                        // Two windows, with the text that has to be readable.
                        Rectangle {
                            width: parent.width
                            height: 96
                            radius: 8
                            color: root.theme.bgSurface
                            border.color: root.theme.bgBorder
                            border.width: 1

                            Column {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 6

                                Row {
                                    spacing: 6

                                    Rectangle {
                                        width: 8
                                        height: 8
                                        radius: 4
                                        color: root.theme.accentPrimary
                                    }
                                    Text {
                                        text: "active window"
                                        color: root.theme.textPrimary
                                        font.pixelSize: 12
                                        font.family: root.font
                                        font.bold: true
                                    }
                                }

                                Rectangle { width: 90; height: 6; radius: 3; color: root.theme.bgHover }
                                Rectangle { width: 140; height: 6; radius: 3; color: root.theme.bgHover }
                                Rectangle { width: 60; height: 6; radius: 3; color: root.theme.bgHover }
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: 96
                            radius: 8
                            color: root.theme.bgSurface
                            border.color: root.theme.bgBorder
                            border.width: 1

                            Column {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 6

                                Text {
                                    text: "inactive window"
                                    color: root.theme.textSecondary
                                    font.pixelSize: 12
                                    font.family: root.font
                                }

                                Rectangle { width: 120; height: 6; radius: 3; color: root.theme.bgHover }
                                Rectangle { width: 150; height: 6; radius: 3; color: root.theme.bgHover }
                            }
                        }

                        // Text at every level, on a surface -- the way it
                        // actually appears on the desktop.
                        Rectangle {
                            width: parent.width
                            height: 58
                            radius: 8
                            color: root.theme.bgSurface
                            border.color: root.theme.bgBorder
                            border.width: 1

                            Column {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 4

                                Text {
                                    text: "Text"
                                    color: root.theme.textPrimary
                                    font.pixelSize: 12
                                    font.family: root.font
                                }
                                Text {
                                    text: "dimmed text"
                                    color: root.theme.textMuted
                                    font.pixelSize: 11
                                    font.family: root.font
                                }
                                Text {
                                    text: "an accent"
                                    color: root.theme.accentPrimary
                                    font.pixelSize: 11
                                    font.family: root.font
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // ------------------------------------------------------
                // The list.
                // ------------------------------------------------------
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 8

                    // The search field. It is the only place the pointer
                    // starts, and it is a plain text input.
                    Rectangle {
                        Layout.fillWidth: true
                        height: 32
                        radius: 8
                        color: root.theme.bgSurface
                        border.color: root.theme.accentPrimary
                        border.width: 1

                        Behavior on color { ColorAnimation { duration: 150 } }
                        Behavior on border.color { ColorAnimation { duration: 150 } }

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: "⌕"
                            color: root.theme.textMuted
                            font.pixelSize: 14
                            font.family: root.font
                        }

                        TextInput {
                            id: searchInput
                            anchors.left: parent.left
                            anchors.leftMargin: 28
                            anchors.right: parent.right
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            color: root.theme.textPrimary
                            font.pixelSize: 13
                            font.family: root.font
                            clip: true
                            selectByMouse: true
                            focus: themePanel.visible

                            onTextChanged: root.searchText = text;

                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Escape) {
                                    event.accepted = true;
                                    if (text.length > 0) {
                                        text = "";
                                    } else {
                                        root.close();
                                    }
                                } else if (event.key === Qt.Key_Down) {
                                    event.accepted = true;
                                    root.move(1);
                                } else if (event.key === Qt.Key_Up) {
                                    event.accepted = true;
                                    root.move(-1);
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    event.accepted = true;
                                    root.commit(root.selectedIndex);
                                }
                            }
                        }

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 28
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Search themes"
                            color: root.theme.textMuted
                            font.pixelSize: 13
                            font.family: root.font
                            visible: searchInput.text.length === 0
                        }
                    }

                    // The entries.
                    ListView {
                        id: themeList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        model: root.filtered
                        clip: true
                        spacing: 2
                        boundsBehavior: Flickable.StopAtBounds
                        highlightMoveDuration: 120
                        highlightMoveVelocity: -1

                        delegate: Rectangle {
                            id: delegateRoot
                            required property var modelData
                            required property int index

                            width: themeList.width
                            height: 34
                            radius: 8
                            color: delegateRoot.modelData.index === root.selectedIndex
                                   ? root.theme.bgSelected : "transparent"

                            Behavior on color { ColorAnimation { duration: 120 } }

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10

                                // One dot of the accent color: enough to
                                // tell the themes apart, not a wall of
                                // swatches.
                                Rectangle {
                                    width: 12
                                    height: 12
                                    radius: 6
                                    color: delegateRoot.modelData.entry.accent
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 1

                                    Text {
                                        text: delegateRoot.modelData.entry.name
                                        color: delegateRoot.modelData.index === root.selectedIndex
                                               ? root.theme.textPrimary : root.theme.textSecondary
                                        font.pixelSize: 13
                                        font.family: root.font
                                        font.bold: delegateRoot.modelData.index === root.selectedIndex

                                        Behavior on color { ColorAnimation { duration: 150 } }
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                Text {
                                    text: delegateRoot.modelData.index === root.activeIndex ? "●" : ""
                                    color: root.theme.accentPrimary
                                    font.pixelSize: 10
                                    font.family: root.font
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.selectedIndex = delegateRoot.modelData.index
                                onClicked: root.commit(delegateRoot.modelData.index)
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            text: "No themes found"
                            color: root.theme.textMuted
                            font.pixelSize: 13
                            font.family: root.font
                            visible: themeList.count === 0
                        }
                    }

                    // What the current theme is, in facts.
                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: root.theme.bgBorder
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            Layout.fillWidth: true
                            text: {
                                if (root.theme.mode === "wallpaper") {
                                    const name = root.theme.wallpaper
                                        ? root.theme.wallpaper.split("/").pop()
                                        : "no wallpaper";
                                    return name;
                                }
                                const entry = root.entries[root.activeIndex];
                                return entry ? entry.name : "";
                            }
                            color: root.theme.textSecondary
                            font.pixelSize: 11
                            font.family: root.font
                            elide: Text.ElideMiddle

                            Behavior on color { ColorAnimation { duration: 150 } }
                        }

                        Text {
                            text: root.theme.mode === "wallpaper"
                                  ? root.theme.appearance + " · matugen"
                                  : root.theme.appearance
                            color: root.theme.textMuted
                            font.pixelSize: 11
                            font.family: root.font

                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                    }
                }
            }
        }

        // The keyboard belongs to the search field: it has the focus, so it
        // handles the keys. Escape clears the search, or closes the picker
        // when there is nothing to clear.
    }

    // Opening the picker starts at the theme in use, and previews it.
    function toggle(): void {
        if (themePanel.visible) {
            root.close();
            return;
        }
        root.searchText = "";
        searchInput.text = "";
        root.selectedIndex = root.activeIndex;
        themePanel.visible = true;
        searchInput.forceActiveFocus();
    }
}
