import QtQuick
import qs.config
import qs.components
import qs.services

// Emoji picker, on SUPER + period as in KDE: a search over a grid of emoji, by group, the recently used first.
// Typing searches names and keywords, in the shell's language and in English; arrows move, Enter or a click
// copies the emoji to the clipboard and closes; Tab goes to the next group; Esc or a click outside closes.
// The hands at the bottom choose the skin tone of every emoji that has them.
BarPanel {
    id: frame

    name: "emoji"
    side: "center"
    topMargin: Math.round((window?.height ?? 0) * 0.18)
    panelWidth: picker.columns * picker.cellSize + Theme.px(28)
    padding: 0
    exclusiveKeyboard: true
    belowBar: false

    QtObject {
        id: picker

        readonly property int columns: 10
        readonly property int cellSize: Theme.px(46)
    }

    content: Component {
        Item {
            id: root

            // -1 for the recently used, otherwise a group of Unicode's.
            property int group: Emoji.recent.length > 0 ? -1 : 0
            readonly property var shown: search.text.trim() !== "" ? Emoji.search(search.text) : group < 0 ? Emoji.recent.map(c => Emoji.emoji.find(e => e.char === c)).filter(Boolean) : Emoji.emoji.filter(e => e.group === group)
            readonly property var current: shown[grid.currentIndex] ?? null
            // The skin tone under the pointer, whose name the footer shows, or -1.
            property int hoveredTone: -1

            function choose(item) {
                if (!item)
                    return;
                Emoji.copy(item);
                Panels.close("emoji");
            }

            function nextGroup(step) {
                const first = Emoji.recent.length > 0 ? -1 : 0;
                const count = Emoji.groups.length;
                group = group + step > count - 1 ? first : group + step < first ? count - 1 : group + step;
                grid.currentIndex = 0;
            }

            implicitHeight: field.height + tabs.height + 6 * picker.cellSize + footer.height + Theme.px(24)

            Component.onCompleted: {
                Emoji.load();
                search.forceActiveFocus();
            }

            Item {
                id: field

                anchors {
                    top: parent.top
                    left: parent.left
                    right: parent.right
                    margins: Theme.px(6)
                }
                height: Theme.px(52)

                Icon {
                    id: searchIcon
                    anchors {
                        left: parent.left
                        leftMargin: Theme.px(14)
                        verticalCenter: parent.verticalCenter
                    }
                    text: Icons.search
                    color: Theme.muted
                    font.pixelSize: Theme.iconSizeLarge
                }

                TextInput {
                    id: search

                    anchors {
                        left: searchIcon.right
                        right: parent.right
                        leftMargin: Theme.px(12)
                        rightMargin: Theme.px(14)
                        verticalCenter: parent.verticalCenter
                    }
                    color: Theme.foreground
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.accentText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeLarge
                    clip: true

                    onTextChanged: grid.currentIndex = 0

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: search.text === ""
                        text: I18n.t("emoji.placeholder")
                        color: Theme.dim
                        font.pixelSize: Theme.fontSizeLarge
                    }

                    Keys.onPressed: event => {
                        const last = grid.count - 1;
                        switch (event.key) {
                        case Qt.Key_Escape:
                            Panels.close("emoji");
                            break;
                        case Qt.Key_Right:
                            grid.currentIndex = Math.min(last, grid.currentIndex + 1);
                            break;
                        case Qt.Key_Left:
                            grid.currentIndex = Math.max(0, grid.currentIndex - 1);
                            break;
                        case Qt.Key_Down:
                            grid.currentIndex = Math.min(last, grid.currentIndex + picker.columns);
                            break;
                        case Qt.Key_Up:
                            grid.currentIndex = Math.max(0, grid.currentIndex - picker.columns);
                            break;
                        case Qt.Key_Tab:
                            root.nextGroup(1);
                            search.clear();
                            break;
                        case Qt.Key_Backtab:
                            root.nextGroup(-1);
                            search.clear();
                            break;
                        case Qt.Key_Return:
                        case Qt.Key_Enter:
                            root.choose(root.current);
                            break;
                        default:
                            return;
                        }
                        event.accepted = true;
                    }
                }
            }

            // The groups, each shown by an emoji of its own, the recently used by a clock.
            Row {
                id: tabs

                anchors {
                    top: field.bottom
                    horizontalCenter: parent.horizontalCenter
                }
                height: Theme.px(40)
                opacity: search.text.trim() === "" ? 1 : 0.4

                Repeater {
                    model: (Emoji.recent.length > 0 ? [-1] : []).concat(Emoji.groups.map((g, i) => i))

                    Rectangle {
                        required property int modelData

                        width: Theme.px(40)
                        height: Theme.px(36)
                        radius: Theme.radius
                        color: root.group === modelData && search.text.trim() === "" ? Theme.surface : tabArea.containsMouse ? Theme.surfaceHover : "transparent"

                        Icon {
                            anchors.centerIn: parent
                            visible: parent.modelData < 0
                            text: Icons.clock
                            color: root.group === parent.modelData ? Theme.accent : Theme.muted
                            font.pixelSize: Theme.iconSizeImage
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: parent.modelData >= 0
                            text: ["😀", "👋", "🐻", "🍔", "✈️", "⚽", "💡", "🔣", "🏁"][parent.modelData] ?? ""
                            font.pixelSize: Theme.px(20)
                        }

                        MouseArea {
                            id: tabArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.group = parent.modelData;
                                search.clear();
                                grid.currentIndex = 0;
                            }
                        }
                    }
                }
            }

            GridView {
                id: grid

                anchors {
                    top: tabs.bottom
                    topMargin: Theme.px(4)
                    horizontalCenter: parent.horizontalCenter
                }
                width: picker.columns * picker.cellSize
                height: 6 * picker.cellSize
                cellWidth: picker.cellSize
                cellHeight: picker.cellSize
                clip: true
                model: root.shown
                boundsBehavior: Flickable.StopAtBounds
                currentIndex: 0

                delegate: Rectangle {
                    id: cell

                    required property var modelData
                    required property int index

                    width: picker.cellSize - Theme.px(2)
                    height: picker.cellSize - Theme.px(2)
                    radius: Theme.radius
                    color: GridView.isCurrentItem ? Theme.surface : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: Emoji.shown(cell.modelData)
                        font.pixelSize: Theme.px(28)
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: grid.currentIndex = cell.index
                        onClicked: root.choose(cell.modelData)
                    }
                }
            }

            Label {
                anchors.centerIn: grid
                visible: grid.count === 0
                text: !Emoji.loaded ? I18n.t("emoji.noData") : I18n.t("emoji.empty")
                color: Theme.muted
            }

            // The current emoji's name, or the skin tone's under the pointer.
            Label {
                id: footer

                anchors {
                    top: grid.bottom
                    left: parent.left
                    right: tones.left
                    topMargin: Theme.px(6)
                    leftMargin: Theme.px(16)
                    rightMargin: Theme.px(8)
                }
                height: Theme.px(28)
                elide: Text.ElideRight
                color: Theme.muted
                font.pixelSize: Theme.fontSizeSmall
                text: root.hoveredTone >= 0 ? I18n.t(`emoji.tone${root.hoveredTone}`) : root.current ? root.current.label : ""
            }

            // The skin tone: the default yellow, then light to dark.
            Row {
                id: tones

                anchors {
                    verticalCenter: footer.verticalCenter
                    right: parent.right
                    rightMargin: Theme.px(12)
                }
                spacing: Theme.px(2)

                Repeater {
                    model: ["✋", "✋🏻", "✋🏼", "✋🏽", "✋🏾", "✋🏿"]

                    Rectangle {
                        id: tone

                        required property string modelData
                        required property int index

                        width: Theme.px(28)
                        height: Theme.px(28)
                        radius: Theme.radius
                        color: Settings.emojiSkinTone === index ? Theme.surface : toneArea.containsMouse ? Theme.surfaceHover : "transparent"
                        border.width: Settings.emojiSkinTone === index ? 1 : 0
                        border.color: Theme.accent

                        Text {
                            anchors.centerIn: parent
                            text: tone.modelData
                            font.pixelSize: Theme.px(16)
                        }

                        MouseArea {
                            id: toneArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onContainsMouseChanged: root.hoveredTone = containsMouse ? tone.index : -1
                            onClicked: {
                                Emoji.setSkinTone(tone.index);
                                search.forceActiveFocus();
                            }
                        }
                    }
                }
            }
        }
    }
}
