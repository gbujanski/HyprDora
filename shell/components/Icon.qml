import QtQuick
import qs.config

// A glyph of the icon font. Always plain: a notification's sender may name one, and markup would load the images it
// names.
Text {
    id: root

    // Struck through, for something turned off where the font has no such glyph; the gap along the line takes
    // the colour underneath, as in the font's own glyphs.
    property bool struck: false
    property color strikeGap: Theme.background

    textFormat: Text.PlainText
    color: Theme.foreground
    font.family: Theme.iconFamily
    font.pixelSize: Theme.iconSize
    verticalAlignment: Text.AlignVCenter
    horizontalAlignment: Text.AlignHCenter

    // In the font's proportions: on its 24-unit grid a line 2 units thick with 1.5 clear on each side.
    Rectangle {
        anchors.centerIn: parent
        visible: root.struck
        width: root.font.pixelSize * 1.1
        height: root.font.pixelSize * 5 / 24
        rotation: 45
        color: root.strikeGap

        Rectangle {
            anchors.centerIn: parent
            width: parent.width - parent.height
            height: root.font.pixelSize / 12
            radius: height / 2
            color: root.color
        }
    }
}
