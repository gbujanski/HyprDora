import QtQuick
import qs.config

// What a list says when it has nothing in it, such as "No events today".
Label {
    leftPadding: Theme.px(4)
    topPadding: Theme.px(4)
    bottomPadding: Theme.px(4)
    color: Theme.muted
    wrapMode: Text.WordWrap
}
