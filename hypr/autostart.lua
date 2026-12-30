-- Programs started with the session.

local paths = require("hypr.lib.paths")

---Returns the option that selects a config file, preferring the user's copy.
---@param name string config file name
---@return string option empty when the program finds the user's file by itself
local function packaged_unless_user(name)
    local file = io.open(paths.user_dir .. "/" .. name, "r")
    if file ~= nil then
        file:close()
        return ""
    end
    return " -c " .. paths.root .. "/configs/hypr/" .. name
end

-- The clipboard history, which a nested session keeps apart (hypr/env.lua); the script leaves it out while it is off.
local clipboard_history = {}
for _, type in ipairs({ "text", "image" }) do
    table.insert(
        clipboard_history,
        "wl-paste --type " .. type .. " --watch sh '" .. paths.root .. "/shell/scripts/clipboard-history.sh' store"
    )
end

-- A nested session must not start a second copy of these, because they act on the real one.
local session_only = {
    -- Portals, the polkit agent and the shell service need the environment set before
    -- graphical-session.target starts. The session target also starts the shell.
    "dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE"
        .. " CLIPHIST_DB_PATH"
        .. " && systemctl --user start hyprdora-session.target",
    "gnome-keyring-daemon --start --components=secrets",
    "/usr/libexec/hyprdora/first-login.sh",
    "hypridle" .. packaged_unless_user("hypridle.conf"),
    -- KDE Connect's icon in the tray, which opens its window; its service starts from its XDG autostart entry.
    "kdeconnect-indicator",
}

hl.on("hyprland.start", function()
    for _, command in ipairs(clipboard_history) do
        hl.exec_cmd(command)
    end
    -- In a real session the shell runs as a service that restarts it after a crash.
    if paths.dev then
        -- Same as in the shell service: Qt's touchpad gesture handling crashes the shell.
        -- Workaround: qt-touchpad-gesture-crash
        hl.exec_cmd(
            "QT_WAYLAND_DISABLED_INTERFACES=zwp_pointer_gestures_v1 "
                .. paths.root
                .. "/configs/systemd/shell-start.sh -p "
                .. os.getenv("HYPRDORA_SHELL")
        )
        return
    end
    for _, command in ipairs(session_only) do
        hl.exec_cmd(command)
    end
end)
