pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The location, on or off for the whole system, and the time zone that follows it. What uses the location has a
// setting of its own, which is kept while the location is off and has its effect again once it is on. HyprDora's portal backend is the user's Geoclue agent: it
// is told the two settings here, and while both are on it hands each new location over IPC, after a move of
// more than 15 km. The zone for it comes from Open-Meteo, which knows the zones' borders, so a place near one
// gets its own country's zone rather than the nearest city's; DateTime then sets it. A place whose zone could
// not be asked for, such as without a network, is kept and asked for again.
Singleton {
    id: root

    readonly property bool enabled: Settings.location
    readonly property bool automaticTimezone: Settings.location && Settings.automaticTimezone
    // A location from the IP address is coarser than this, in metres; behind a VPN it is the server's.
    readonly property int coarse: 10000
    // { latitude, longitude } waiting for its zone, or null.
    property var place: null
    property var request: null

    /**
     * Turns the automatic time zone on or off; it has its effect only while the location is on.
     * @param {bool} on  whether the time zone follows the location
     */
    function setAutomaticTimezone(on) {
        Settings.set("automaticTimezone", on ? true : undefined);
    }

    /**
     * Turns the location on or off for the whole system, leaving the settings of what uses it as they are.
     * @param {bool} on  whether anything may have the location
     */
    function setEnabled(on) {
        Settings.set("location", on ? true : undefined);
    }

    // Tells the portal both settings, one call at a time, so that an earlier one cannot come last and leave the
    // location on. The portal ignores a call from another Hyprland's shell, such as a nested one's on the same
    // session bus.
    function configure() {
        if (teller.running)
            return;
        teller.told = [enabled, automaticTimezone].join();
        teller.command = ["busctl", "--user", "call", "org.freedesktop.impl.portal.desktop.hyprdora", "/org/freedesktop/portal/desktop", "org.hyprdora.Location", "Configure", "bbs", String(enabled), String(automaticTimezone), Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ?? ""];
        teller.running = true;
    }

    Process {
        id: teller

        property string told: ""

        onExited: {
            if (told !== [root.enabled, root.automaticTimezone].join())
                root.configure();
        }
    }

    /**
     * Sets the time zone of a place once it is known, unless the place may be a VPN server's.
     * @param {real} latitude  degrees
     * @param {real} longitude  degrees
     * @param {real} accuracy  metres
     * @returns {bool} whether the place is taken
     */
    function locate(latitude, longitude, accuracy) {
        if (!automaticTimezone || !(Math.abs(latitude) <= 90 && Math.abs(longitude) <= 180))
            return false;
        if (Vpn.connected && !(accuracy <= coarse)) {
            console.info(log, `a location within ${Math.round(accuracy / 1000)} km behind a VPN, left alone`);
            return false;
        }
        // The place may have changed while another waited for its next try.
        cancel();
        lookup.lastRun = 0;
        place = {
            latitude,
            longitude
        };
        lookup.check();
        return true;
    }

    // Asks Open-Meteo for the zone of the place.
    function ask() {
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
        xhr.open("GET", `https://api.open-meteo.com/v1/forecast?latitude=${place.latitude.toFixed(2)}&longitude=${place.longitude.toFixed(2)}&timezone=auto`);
        xhr.send();
        timeout.restart();
    }

    // Let go before aborting: an aborted request ends as done, which would read as a failed lookup.
    function cancel() {
        const xhr = request;
        request = null;
        timeout.stop();
        xhr?.abort();
    }

    /**
     * Sets the zone a finished lookup found, or leaves the place for another try when there was no answer.
     * @param {XMLHttpRequest} xhr  finished request
     */
    function finish(xhr) {
        let zone;
        try {
            zone = xhr.status === 200 ? JSON.parse(xhr.responseText)?.timezone : undefined;
        } catch (e) {}
        if (typeof zone !== "string") {
            console.warn(log, `no answer from Open-Meteo: ${xhr.status}`);
            lookup.failed();
            return;
        }
        place = null;
        // A zone named after a region and a place; out at sea Open-Meteo gives GMT, which is no place's.
        if (/^[A-Z][A-Za-z_]*(\/[A-Za-z0-9_+-]+)+$/.test(zone) && !zone.startsWith("Etc/"))
            DateTime.follow(zone);
        else
            console.info(log, `no place's time zone: ${zone}`);
    }

    onEnabledChanged: configure()
    onAutomaticTimezoneChanged: {
        configure();
        if (!automaticTimezone) {
            // Nothing under way may change the zone any more.
            cancel();
            place = null;
            DateTime.followed = "";
        }
    }
    Component.onCompleted: configure()

    Timer {
        id: timeout
        interval: 15000
        onTriggered: {
            root.cancel();
            console.warn(log, "no answer from Open-Meteo in time");
            lookup.failed();
        }
    }

    // Runs only while a place waits for its zone; small, so on a metered network too.
    ScheduledTask {
        id: lookup
        interval: Settings.timezoneRetry
        enabled: root.place !== null
        allowMetered: true
        onRun: root.ask()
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
