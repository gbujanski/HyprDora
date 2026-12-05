import QtQuick
import qs.config

// A vertically scrolling area with a thin scroll bar on the right while its contents are taller than it.
// The contents take usableWidth, which leaves room for the bar when it shows.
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

    // The latest rect ensureVisible was given, shown once the moves of one burst have settled.
    property rect wantedRect

    // Scrolls just enough for rect, in the contents' coordinates, to be seen: a text editor's cursor as one types.
    // Done later, once, so the area has taken the height its contents' new size gives it.
    function ensureVisible(rect: rect) {
        wantedRect = rect;
        Qt.callLater(scrollToWanted);
    }

    function scrollToWanted() {
        if (wantedRect.y < contentY)
            contentY = wantedRect.y;
        else if (wantedRect.y + wantedRect.height > contentY + height)
            contentY = Math.max(0, Math.min(wantedRect.y + wantedRect.height, contentHeight) - height);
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
