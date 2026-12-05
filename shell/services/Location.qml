pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The location, and the time zone that follows it. HyprDora's portal backend is the user's Geoclue agent: it
// is told the two settings here, and while both are on it hands each new location over IPC, after a move of
// more than 15 km. The zone for it comes from Open-Meteo, which knows the zones' borders, so a place near one
// gets its own country's zone rather than the nearest city's; DateTime then sets it.
Singleton {
    id: root

    readonly property bool enabled: Settings.location
    readonly property bool automaticTimezone: Settings.location && Settings.automaticTimezone
    // A location from the IP address is coarser than this, in metres; behind a VPN it is the server's.
    readonly property int coarse: 10000
    property var request: null

    /**
     * Turns the automatic time zone on or off; on, it turns the location on too.
     * @param {bool} on  whether the time zone follows the location
     */
    function setAutomaticTimezone(on) {
        if (on)
            Settings.set("location", true);
        Settings.set("automaticTimezone", on ? true : undefined);
    }

    /**
     * Turns the location on or off for every application and for the time zone.
     * @param {bool} on  whether applications may have the location
     */
    function setEnabled(on) {
        Settings.set("location", on ? true : undefined);
        // Turned on again later, the time zone waits for its own switch and the note under it.
        if (!on)
            Settings.set("automaticTimezone", undefined);
    }

    // The portal ignores a call from another Hyprland's shell, such as a nested one's on the same session bus.
    function configure() {
        Quickshell.execDetached(["busctl", "--user", "call", "org.freedesktop.impl.portal.desktop.hyprdora", "/org/freedesktop/portal/desktop", "org.hyprdora.Location", "Configure", "bbs", String(enabled), String(automaticTimezone), Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ?? ""]);
    }

    /**
     * Sets the time zone of a place, unless the place may be a VPN server's.
     * @param {real} latitude  degrees
     * @param {real} longitude  degrees
     * @param {real} accuracy  metres
     * @returns {bool} whether the zone is looked up
     */
    function locate(latitude, longitude, accuracy) {
        if (!automaticTimezone || !(Math.abs(latitude) <= 90 && Math.abs(longitude) <= 180))
            return false;
        if (Vpn.connected && !(accuracy <= coarse)) {
            console.info(log, `a location within ${Math.round(accuracy / 1000)} km behind a VPN, left alone`);
            return false;
        }
        cancel();
        const xhr = new XMLHttpRequest();
        request = xhr;
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE || root.request !== xhr)
                return;
            root.request = null;
            timeout.stop();
            root.finish(xhr);
        };
        // A hundredth of a degree, about a kilometre, is plenty for a zone.
        xhr.open("GET", `https://api.open-meteo.com/v1/forecast?latitude=${latitude.toFixed(2)}&longitude=${longitude.toFixed(2)}&timezone=auto`);
        xhr.send();
        timeout.restart();
        return true;
    }

    // Let go before aborting: an aborted request ends as done, which would read as a failed lookup.
    function cancel() {
        const xhr = request;
        request = null;
        xhr?.abort();
    }

    /**
     * Sets the zone a finished lookup found.
     * @param {XMLHttpRequest} xhr  finished request
     */
    function finish(xhr) {
        let zone = "";
        try {
            zone = xhr.status === 200 ? JSON.parse(xhr.responseText).timezone ?? "" : "";
        } catch (e) {}
        // A zone named after a region and a place; out at sea Open-Meteo gives GMT, which is no place's.
        if (typeof zone === "string" && /^[A-Z][A-Za-z_]*(\/[A-Za-z0-9_+-]+)+$/.test(zone) && !zone.startsWith("Etc/"))
            DateTime.follow(zone);
        else
            console.warn(log, `no time zone from Open-Meteo: ${xhr.status}`);
    }

    onEnabledChanged: configure()
    onAutomaticTimezoneChanged: configure()
    Component.onCompleted: configure()

    Timer {
        id: timeout
        interval: 15000
        onTriggered: root.cancel()
    }

    IpcHandler {
        target: "location"

        // From the portal; ignored while the automatic time zone is off.
        function located(latitude: real, longitude: real, accuracy: real): bool {
            return root.locate(latitude, longitude, accuracy);
        }
    }

    LoggingCategory {
        id: log
        name: "hyprdora.location"
    }
}
