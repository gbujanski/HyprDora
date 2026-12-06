import QtQuick
import qs.config

// A vertically scrolling area with a thin scroll bar on the right while its contents are taller than it, and a
// fade with an arrow at the top or bottom edge while there is more to scroll to that way. The contents take usableWidth, which
// leaves room for the bar when it shows.
Flickable {
    id: root

    readonly property bool scrolls: contentHeight > height
    // For contents whose height follows their width, such as wrapped text: room made only once the bar shows
    // would rewrap them, which can show and hide the bar in turn as their height crosses the area's.
    property bool roomForBar: scrolls
    readonly property real usableWidth: width - (roomForBar ? Theme.px(8) : 0)

    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // What lies under the fades at the edges.
    property color markColor: Theme.background
    // Smaller in a short area, such as a text box a few lines tall, so they do not cover much of what it shows.
    readonly property real fadeHeight: Math.min(Theme.px(16), height / 8)

    // The latest rect ensureVisible was given, or the item scrollIntoView was, shown once the moves of one burst
    // have settled.
    property rect wantedRect
    property Item wantedItem: null
    // Whether the latest request was an item: one destroyed meanwhile leaves the area where it is.
    property bool wantsItem: false

    // Scrolls just enough for rect, in the contents' coordinates, to be seen: a text editor's cursor as one types.
    // Done later, once, so the area has taken the height its contents' new size gives it.
    function ensureVisible(rect: rect) {
        wantedRect = rect;
        wantsItem = false;
        Qt.callLater(scrollToWanted);
    }

    // Scrolls just enough for item, somewhere in the contents, to be seen: buttons that appear below the fold.
    // Its place is read later, once the contents have made room for it.
    function scrollIntoView(item: Item) {
        wantedItem = item;
        wantsItem = true;
        Qt.callLater(scrollToWanted);
    }

    function scrollToWanted() {
        if (wantsItem) {
            wantsItem = false;
            if (!wantedItem)
                return;
            // Positioners lay out at the next frame, which may come after this call: the item's place and the
            // contents' height are taken from the layout it will have.
            for (let item = wantedItem.parent; item && item !== contentItem; item = item.parent) {
                if (typeof item.forceLayout === "function")
                    item.forceLayout();
            }
            wantedRect = wantedItem.mapToItem(contentItem, 0, 0, wantedItem.width, wantedItem.height);
            wantedItem = null;
        }
        // Clear of the fades too, which would cover it at the edge.
        const top = wantedRect.y - fadeHeight;
        const bottom = wantedRect.y + wantedRect.height + fadeHeight;
        if (top < contentY)
            contentY = Math.max(0, top);
        else if (bottom > contentY + height)
            contentY = Math.max(0, Math.min(bottom, contentHeight) - height);
    }

    component EdgeFade: Rectangle {
        required property bool shown

        parent: root
        width: root.width
        height: root.fadeHeight
        opacity: shown ? 1 : 0
        visible: opacity > 0
        gradient: Gradient {
            GradientStop {
                position: 0
                color: root.markColor
            }
            GradientStop {
                position: 1
                color: Qt.rgba(root.markColor.r, root.markColor.g, root.markColor.b, 0)
            }
        }

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.animFast
            }
        }

        // Pointing up; the bottom fade turns it, with itself, to point down. None in a short area, such as a
        // text box, where it would cover the text.
        Icon {
            anchors.centerIn: parent
            visible: root.fadeHeight >= Theme.px(16)
            text: Icons.chevronUp
            color: Theme.muted
            font.pixelSize: Theme.px(16)
        }
    }

    EdgeFade {
        anchors.top: parent.top
        shown: root.contentY > 0
    }

    EdgeFade {
        anchors.bottom: parent.bottom
        rotation: 180
        shown: root.contentY + root.height < root.contentHeight - 1
    }

    Rectangle {
        parent: root
        anchors.right: parent.right
        y: root.visibleArea.yPosition * root.height
        width: Theme.px(3)
        height: root.visibleArea.heightRatio * root.height
        radius: Theme.radiusTiny
        color: Theme.dim
        visible: root.scrolls
    }
}
