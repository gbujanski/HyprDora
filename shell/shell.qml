//@ pragma UseQApplication
import QtQuick
import Quickshell
import qs.modules.bar
import qs.modules.actioncenter
import qs.modules.actioncenter.pages
import qs.modules.notifications
import qs.modules.osd
import qs.modules.displays
import qs.modules.calendar
import qs.modules.battery
import qs.modules.audio
import qs.modules.drives
import qs.modules.capture
import qs.modules.media
import qs.modules.emoji
import qs.modules.launcher
import qs.modules.lock
import qs.modules.restore
import qs.modules.polkit
import qs.modules.updates
import qs.modules.overview
import qs.modules.cheatsheet
import qs.modules.extras
import qs.components
import qs.services

ShellRoot {
    // The installed shell does not reload itself while a package update replaces its files one by one;
    // make install restarts it once instead. A shell run from the repository keeps reloading on save.
    Component.onCompleted: Quickshell.watchFiles = !Quickshell.shellDir.startsWith("/etc/")

    // Singletons are created on first use, and these have no UI that would use them.
    readonly property var wallpaper: Wallpaper
    // Remove a clipboard history that is off, and keep what is copied from the phones it must not reach.
    readonly property var clipboard: Clipboard
    readonly property var phone: Phone
    // Removes a list of recent files that is off.
    readonly property var recentFiles: RecentFiles
    // Tells the portal the location settings, and takes the locations it hands over IPC.
    readonly property var location: Location
    readonly property var idle: Idle
    // The built-in screen follows the light from the session's start.
    readonly property var autoBrightness: AutoBrightness
    // The brightness and volume keys call these over IPC, which exists only once they are created.
    readonly property var brightness: Brightness
    readonly property var audio: Audio
    readonly property var automations: Automations
    readonly property var appearance: Appearance
    readonly property var backgroundApps: BackgroundApps
    // Applications' workspaces apply from the session's start.
    readonly property var appWorkspaces: AppWorkspaces
    // The magnifier's keybindings call it over IPC, which exists only once it is created.
    readonly property var accessibility: Accessibility
    // Shortcuts changed in settings.json reach Hyprland without the settings open.
    readonly property var shortcuts: Shortcuts
    // Calendar reminders work without the calendar open.
    readonly property var calendarEvents: CalendarEvents
    // The welcome screen opens by itself at a user's first session.
    readonly property var extras: Extras
    // Devices and the charger sound from the session's start.
    readonly property var sounds: Sounds
    // Offers after login to bind the TPM again when it did not open the disk.
    readonly property var bootUnlock: BootUnlock

    Variants {
        model: Quickshell.screens

        Bar {}
    }

    // A click on a screen other than the open panel's closes it.
    Variants {
        model: Quickshell.screens

        PanelClickAway {}
    }

    ActionCenter {}

    CalendarPanel {}

    Toasts {}

    NotificationPanel {}

    MediaPanel {}
    BatteryPanel {}
    SoundPanel {}

    // Wi-Fi, Bluetooth, the wired connection and VPN under their bar icons: the action center's own pages.
    PagePanel {
        name: "wifi"
        page: Component {
            WifiPage {}
        }
    }

    PagePanel {
        name: "bluetooth"
        page: Component {
            BluetoothPage {}
        }
    }

    PagePanel {
        name: "wired"
        page: Component {
            WiredPage {}
        }
    }

    PagePanel {
        name: "vpn"
        page: Component {
            VpnPage {}
        }
    }
    DrivesPanel {}
    LauncherPanel {}
    EmojiPanel {}
    LockScreen {}
    SystemRestoreWindow {}
    PolkitDialog {}
    UpdatesPanel {}
    UpdateScreen {}
    FirmwareWarning {}
    Overview {}
    CheatSheet {}
    ExtrasWindow {}

    Osd {}

    DisplayConfirm {}
    DisplayModeOverlay {}
    DisplaysPanel {}

    BatteryWarning {}
    NewDeviceNotice {}

    CaptureOverlay {}
}
