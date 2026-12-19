// A 43PR-style full-screen tiled picker.
//
// Used by the wallpaper picker (images and videos) and by the lockscreen theme
// picker (qylock themes). The picker itself owns the overlay, the tiling, the
// selection ring and the keyboard handling; the caller only supplies a model
// and an onSelect handler.

import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Scope {
    id: root

    property var theme: DefaultTheme {}
    property string font: "JetBrainsMono Nerd Font"

    // list of { path: String, label: String, sublabel: String }
    property var model: []
    property string title: ""
    property string hint: ""
    property int selectedIndex: 0
    property bool visible: false

    signal selected(var item)
    signal closed()

    property int tileWidth: 220
    property int tileHeight: 140
    property int columns: 4
    property int spacing: 14

    function open() {
        root.selectedIndex = 0;
        root.visible = true;
    }

    function close() {
        root.visible = false;
        root.closed();
    }

    function move(delta) {
        if (root.model.length === 0) return;
        let i = root.selectedIndex + delta;
        if (i < 0) i = root.model.length - 1;
        if (i >= root.model.length) i = 0;
        root.selectedIndex = i;
    }

    function currentItem() {
        return root.selectedIndex >= 0 && root.selectedIndex < root.model.length
            ? root.model[root.selectedIndex] : null;
    }

    PanelWindow {
        id: picker
        visible: root.visible
        color: "transparent"

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        WlrLayershell.namespace: "quickshell-tile-picker"

        exclusionMode: ExclusionMode.Ignore

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        // dimmed backdrop
        Rectangle {
            anchors.fill: parent
            color: "#000000"
            opacity: 0.82

            MouseArea {
                anchors.fill: parent
                onClicked: root.close()
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 40
            spacing: 18

            // header
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Text {
                    text: root.title
                    color: root.theme.textPrimary
                    font.pixelSize: 20
                    font.family: root.font
                    font.bold: true
                    font.letterSpacing: 1
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: root.model.length + " items"
                    color: root.theme.textMuted
                    font.pixelSize: 12
                    font.family: root.font
                }
            }

            // tiles
            Flickable {
                id: flick
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: Math.max(height, grid.implicitHeight)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}

                Grid {
                    id: grid
                    width: flick.width
                    columns: root.columns
                    spacing: root.spacing

                    Repeater {
                        model: root.model

                        Rectangle {
                            required property var modelData
                            required property int index

                            width: root.tileWidth
                            height: root.tileHeight
                            radius: 10
                            color: "#111111"
                            border.width: root.selectedIndex === index ? 2 : 1
                            border.color: root.selectedIndex === index
                                ? root.theme.accentPrimary : root.theme.bgBorder
                            clip: true

                            scale: root.selectedIndex === index ? 1.03 : 1.0
                            Behavior on scale { NumberAnimation { duration: 120 } }
                            Behavior on border.color { ColorAnimation { duration: 120 } }

                            AnimatedImage {
                                anchors.fill: parent
                                source: modelData.path ? "file://" + modelData.path : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                                playing: modelData.animated === true
                                visible: modelData.path !== undefined && modelData.path !== ""
                            }

                            // dim overlay + label
                            Rectangle {
                                anchors.fill: parent
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: "#00000000" }
                                    GradientStop { position: 1.0; color: "#aa000000" }
                                }
                            }

                            Column {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.margins: 8
                                spacing: 1

                                Text {
                                    width: parent.width
                                    text: modelData.label !== undefined ? modelData.label : ""
                                    color: root.theme.textPrimary
                                    font.pixelSize: 12
                                    font.family: root.font
                                    elide: Text.ElideRight
                                }

                                Text {
                                    width: parent.width
                                    text: modelData.sublabel !== undefined ? modelData.sublabel : ""
                                    color: root.theme.textMuted
                                    font.pixelSize: 10
                                    font.family: root.font
                                    elide: Text.ElideRight
                                    visible: text !== ""
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                onEntered: root.selectedIndex = index

                                onClicked: {
                                    root.selectedIndex = index;
                                    const item = root.currentItem();
                                    if (item) root.selected(item);
                                    root.close();
                                }
                            }
                        }
                    }

                    // empty state
                    Text {
                        visible: root.model.length === 0
                        text: "nothing here yet"
                        color: root.theme.textMuted
                        font.pixelSize: 14
                        font.family: root.font
                    }
                }
            }

            // footer hints
            RowLayout {
                Layout.fillWidth: true
                spacing: 16

                Text {
                    text: "← → ↑ ↓  navigate"
                    color: root.theme.textMuted
                    font.pixelSize: 11
                    font.family: root.font
                }
                Text {
                    text: "⏎  select"
                    color: root.theme.textMuted
                    font.pixelSize: 11
                    font.family: root.font
                }
                Text {
                    text: "esc  close"
                    color: root.theme.textMuted
                    font.pixelSize: 11
                    font.family: root.font
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: root.hint
                    color: root.theme.textMuted
                    font.pixelSize: 11
                    font.family: root.font
                    visible: root.hint !== ""
                }
            }
        }

        // keyboard handling
        Item {
            anchors.fill: parent
            focus: root.visible

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    event.accepted = true;
                    root.close();
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    event.accepted = true;
                    const item = root.currentItem();
                    if (item) root.selected(item);
                    root.close();
                } else if (event.key === Qt.Key_Left) {
                    event.accepted = true;
                    root.move(-1);
                } else if (event.key === Qt.Key_Right) {
                    event.accepted = true;
                    root.move(1);
                } else if (event.key === Qt.Key_Up) {
                    event.accepted = true;
                    root.move(-root.columns);
                } else if (event.key === Qt.Key_Down) {
                    event.accepted = true;
                    root.move(root.columns);
                }
            }

            // wheel navigation
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                onWheel: wheel => {
                    wheel.accepted = true;
                    root.move(wheel.angleDelta.y > 0 ? -1 : 1);
                }
            }
        }
    }
}
