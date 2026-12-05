pragma Singleton

import QtQuick
import Quickshell

Singleton {
    id: root

    // Dark or light, chosen under Appearance in the settings.
    readonly property bool light: Settings.theme === "light"

    readonly property var dark: ({
            background: "#181818",
            // Between the background and a surface: an unfolded list and the row it unfolds from.
            surfaceLow: "#212121",
            surface: "#2a2a2a",
            surfaceHover: "#333333",
            foreground: "#e6e6e6",
            muted: "#9a9a9a",
            dim: "#5c5c5c",
            accent: "#2fcf5e",
            accentText: "#0c1a10",
            accentSoft: "#1d3a26",
            warning: "#ff9900",
            error: "#fb4b4b"
        })
    // A darker green and amber keep the accents readable on a light background.
    readonly property var lightPalette: ({
            background: "#f6f6f6",
            surfaceLow: "#eeeeee",
            surface: "#e6e6e6",
            surfaceHover: "#dadada",
            foreground: "#1e1e1e",
            muted: "#5e5e5e",
            dim: "#a2a2a2",
            accent: "#1f9e46",
            accentText: "#ffffff",
            accentSoft: "#d3efdb",
            warning: "#c46f00",
            error: "#d43838"
        })
    readonly property var palette: light ? lightPalette : dark

    // Colors
    readonly property color background: palette.background
    readonly property color surfaceLow: palette.surfaceLow
    readonly property color surface: palette.surface
    readonly property color surfaceHover: palette.surfaceHover
    readonly property color foreground: palette.foreground
    readonly property color muted: palette.muted
    readonly property color dim: palette.dim
    readonly property color accent: palette.accent
    readonly property color accentText: palette.accentText
    readonly property color accentSoft: palette.accentSoft
    readonly property color warning: palette.warning
    readonly property color error: palette.error
    readonly property color captureDim: "#80000000"

    // Every size in the shell goes through this scale, the text size chosen under Accessibility, so a new
    // one applies at once. A hairline of 1 stays 1.
    readonly property real scale: Settings.textScale

    /**
     * A size in pixels at the normal text size, at the chosen one.
     * @param {real} size  pixels at the normal text size
     */
    function px(size: real): int {
        return Math.round(size * scale);
    }

    // Fonts
    readonly property string fontFamily: "Adwaita Sans"
    readonly property string iconFamily: "JetBrainsMono Nerd Font Propo"
    readonly property int fontSize: px(13)
    readonly property int fontSizeSmall: px(11)
    readonly property int fontSizeTitle: px(15)
    // Week numbers and day names in the calendar.
    readonly property int fontSizeTiny: px(10)
    // The launcher's search field and the calendar's date.
    readonly property int fontSizeLarge: px(18)
    // A code to compare, such as when pairing Bluetooth.
    readonly property int fontSizeHuge: px(24)
    // The temperature in the weather.
    readonly property int fontSizeDisplay: px(28)
    readonly property int iconSize: px(16)
    // Beside text in a row: arrows, a lock, repetition.
    readonly property int iconSizeSmall: px(14)
    // A tile's, a list row's or the indicator's icon.
    readonly property int iconSizeLarge: px(20)
    // In place of an application's image, when there is none.
    readonly property int iconSizeImage: px(22)
    // In place of a cover.
    readonly property int iconSizeCover: px(28)
    // The large icon at the head of a panel, such as the battery's or the weather's.
    readonly property int iconSizeHero: px(34)

    // Sizes
    readonly property int barHeight: px(30)
    readonly property int spacing: px(4)
    readonly property int radius: px(6)
    // Scroll bars, marks and handles.
    readonly property int radiusTiny: px(2)
    // The screens in the display layout.
    readonly property int radiusSmall: px(4)

    // Animations; none when turned off under Appearance. A spinner keeps turning, as it shows work under way.
    readonly property int animFast: Settings.shellAnimations ? 120 : 0
    readonly property int animPanel: Settings.shellAnimations ? 160 : 0

    // Panels
    readonly property int panelWidth: px(380)
    readonly property int panelMargin: px(6)
    readonly property int panelPadding: px(14)
    readonly property int panelRadius: px(12)
}
