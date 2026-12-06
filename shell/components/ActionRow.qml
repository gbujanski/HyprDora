import QtQuick
import qs.config

// The buttons that settle a form or a change, such as Cancel and Apply, at the right. When the row appears in a
// scrolling area, the area scrolls so it can be seen, rather than leaving it below the fold. A form shown by
// hiding and showing what holds the row counts as the row appearing.
Row {
    id: root

    property bool created: false

    function reveal() {
        for (let item = parent; item; item = item.parent) {
            if (typeof item.scrollIntoView === "function") {
                item.scrollIntoView(root);
                return;
            }
        }
    }

    anchors.right: parent?.right
    spacing: Theme.px(6)

    // Rows already there when the page opens leave it at the top.
    Component.onCompleted: Qt.callLater(() => created = true)
    onVisibleChanged: {
        if (visible && created)
            reveal();
    }
}
