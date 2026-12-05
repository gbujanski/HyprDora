import QtQuick
import qs.config
import "Exclusive.js" as Exclusive

// A row that unfolds more rows, such as a list of choices: the row stays as it is, and what it unfolds opens in
// a box of its own under it, a little lighter than the panel, with an optional title. Nothing in the row moves
// or narrows, and the box makes clear where the unfolded rows end. The row goes in header; what unfolds is the
// content, laid out contentWidth wide.
Column {
    id: root

    property bool expanded: false
    // Unfolding it folds whichever other exclusive one is unfolded, so that one choice list is open at a time.
    property bool exclusive: false
    // Shown at the top of the box, as a section title; none when empty.
    property string boxTitle: ""
    property alias header: headerSlot.data
    default property alias content: contentColumn.data
    readonly property int inset: Theme.px(6)
    readonly property real contentWidth: width - 2 * inset

    onExpandedChanged: {
        if (exclusive)
            Exclusive.changed(root, expanded);
    }
    Component.onDestruction: Exclusive.changed(root, false)

    spacing: Theme.px(4)
    // Room before whatever follows the box.
    bottomPadding: expanded ? Theme.px(4) : 0

    Item {
        id: headerSlot
        width: root.width
        height: childrenRect.height
    }

    Rectangle {
        width: root.width
        height: boxColumn.implicitHeight + 2 * root.inset
        visible: root.expanded
        radius: Theme.radius + Theme.px(2)
        color: Theme.surfaceLow

        Column {
            id: boxColumn

            x: root.inset
            y: root.inset
            width: root.contentWidth
            spacing: Theme.px(2)

            SectionTitle {
                visible: root.boxTitle !== ""
                leftPadding: Theme.px(4)
                bottomPadding: Theme.px(2)
                text: root.boxTitle
            }

            Column {
                id: contentColumn
                width: parent.width
                spacing: Theme.px(2)
            }
        }
    }
}
