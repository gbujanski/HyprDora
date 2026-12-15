import QtQuick
import qs.config

// Text in the shell's font. Always plain: file names, the clipboard or a network's name may hold markup, which
// would load the images it names.
Text {
    textFormat: Text.PlainText
    color: Theme.foreground
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize
    verticalAlignment: Text.AlignVCenter
}
