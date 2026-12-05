import QtQuick
import Qt.labs.folderlistmodel
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services

// Dark or light theme for the shell and GTK applications, the icon theme, animations, and the wallpaper: HyprDora's own,
// or any picture, which then shows after them.
Column {
    id: root

    // Three pictures to a row, in the screen's usual shape.
    readonly property real tileWidth: (width - 2 * Theme.px(6)) / 3

    component WallpaperTile: ClippingRectangle {
        id: tile

        property string path: ""
        readonly property bool selected: Wallpaper.current === path

        width: root.tileWidth
        height: Math.round(width * 10 / 16)
        radius: Theme.radius
        color: Theme.surface

        Image {
            anchors.fill: parent
            source: tile.path !== "" ? `file://${tile.path}` : ""
            sourceSize.width: Theme.px(240)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }

        Rectangle {
            anchors.fill: parent
            radius: tile.radius
            color: "transparent"
            border.width: tile.selected ? 2 : area.containsMouse ? 1 : 0
            border.color: tile.selected ? Theme.accent : Theme.muted
        }

        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Wallpaper.set(tile.path)
        }
    }

    // An animation setting with its switch: "off" turns them all off; the others, each kind on its own, are
    // greyed out while all are off.
    component AnimationRow: ItemRow {
        id: animationRow

        required property string key
        readonly property bool all: key === "off"
        readonly property bool checked: all ? Settings.animationsOff : !Settings.animationsOff && Settings.overrides.animations?.[key] !== false

        function toggle() {
            if (all)
                Settings.setIn("animations", "off", Settings.animationsOff ? undefined : true);
            else
                Settings.setIn("animations", key, checked ? false : undefined);
        }

        width: parent.width
        title: I18n.t(`appearance.animations.${key}`)
        interactive: all || !Settings.animationsOff
        opacity: interactive ? 1 : 0.5
        onClicked: toggle()

        trailing: Switch {
            anchors.verticalCenter: parent.verticalCenter
            checked: animationRow.checked
            active: animationRow.interactive
            onToggled: animationRow.toggle()
        }
    }

    spacing: Theme.px(2)

    SectionTitle {
        text: I18n.t("appearance.theme")
    }

    Repeater {
        model: ["dark", "light"]

        ListRow {
            required property string modelData

            width: parent.width
            text: I18n.t(`appearance.${modelData}`)
            selected: Settings.theme === modelData
            onClicked: Settings.set("theme", modelData === "dark" ? undefined : modelData)
        }
    }

    SectionTitle {
        topPadding: Theme.px(8)
        text: I18n.t("appearance.icons")
    }

    Repeater {
        model: Settings.iconThemes

        ListRow {
            required property string modelData

            width: parent.width
            text: modelData
            selected: Settings.iconTheme === modelData
            onClicked: Settings.set("iconTheme", modelData === "Papirus" ? undefined : modelData)
        }
    }

    SectionTitle {
        topPadding: Theme.px(8)
        text: I18n.t("appearance.animations")
    }

    Repeater {
        model: ["off", "shell", "windows", "apps"]

        AnimationRow {
            required property string modelData
            key: modelData
            subtitle: modelData === "apps" ? I18n.t("appearance.animations.appsNote") : ""
        }
    }

    SectionTitle {
        topPadding: Theme.px(8)
        text: I18n.t("appearance.wallpaper")
    }

    FolderListModel {
        id: wallpapers
        folder: `file://${Wallpaper.folder}`
        nameFilters: ["*.jpg", "*.png"]
        showDirs: false
    }

    Flow {
        width: parent.width
        spacing: Theme.px(6)

        Repeater {
            model: wallpapers

            WallpaperTile {
                required property string filePath

                path: filePath
            }
        }

        // A picture of one's own, after HyprDora's.
        WallpaperTile {
            visible: !Wallpaper.current.startsWith(`${Wallpaper.folder}/`)
            path: visible ? Wallpaper.current : ""
        }

        Rectangle {
            width: root.tileWidth
            height: Math.round(width * 10 / 16)
            radius: Theme.radius
            color: chooseArea.containsMouse ? Theme.surfaceHover : Theme.surface

            Icon {
                anchors.centerIn: parent
                text: Icons.plus
                color: Theme.muted
            }

            MouseArea {
                id: chooseArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Wallpaper.choose()
            }
        }
    }
}
