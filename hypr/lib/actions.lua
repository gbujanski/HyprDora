-- Named actions available in keybinding files as `act`.

local apps = require("hypr.apps")
local paths = require("hypr.lib.paths")

local exec = hl.dsp.exec_cmd

---Builds an action that calls a function of the shell through IPC.
---@param call string IPC target, function and arguments
---@return string command shell command
local function shell_call(call)
    return paths.shell .. " ipc call " .. call
end

return {
    exec = exec,
    -- An application by its desktop entry, as the launcher starts it.
    ---@param id string desktop entry id
    app = function(id)
        return exec("gtk-launch '" .. id:gsub("'", "'\\''") .. "'")
    end,

    terminal = exec(apps.terminal),
    files = exec(apps.files),
    browser = exec(apps.browser),
    launcher = exec(shell_call("panel launcher apps")),
    overview = exec(shell_call("panel toggle overview")),
    clipboard = exec(shell_call("panel launcher clipboard")),
    emoji = exec(shell_call("panel toggle emoji")),
    lock = exec("loginctl lock-session"),

    action_center = exec(shell_call("panel toggle actioncenter")),
    power_menu = exec(shell_call("panel page power")),
    cheat_sheet = exec(shell_call("panel toggle cheatsheet")),
    notes = exec(shell_call("panel calendar notes")),
    magnifier = exec(shell_call("accessibility toggleMagnifier")),
    touchpad_toggle = exec(shell_call("input toggleTouchpad")),
    touchpad_on = exec(shell_call("input setTouchpad true")),
    touchpad_off = exec(shell_call("input setTouchpad false")),
    zoom_in = exec(shell_call("accessibility stepMagnifier 1")),
    zoom_out = exec(shell_call("accessibility stepMagnifier -1")),
    power_press = exec(shell_call("powerbutton press")),
    power_release = exec(shell_call("powerbutton release")),
    capture = exec(shell_call("capture toggle")),
    display_mode = exec(shell_call("displaymode press")),
    -- Through the shell, which shows the new layout; hyprctl is a fallback for when it is not running.
    next_layout = exec(shell_call("input nextLayout") .. " || hyprctl switchxkblayout all next"),

    close = hl.dsp.window.close(),
    pseudo = hl.dsp.window.pseudo(),
    fullscreen = hl.dsp.window.fullscreen({ action = "toggle", mode = "fullscreen" }),
    -- Fills the screen but leaves the bar and the gaps, as a maximized window does.
    maximize = hl.dsp.window.fullscreen({ action = "toggle", mode = "maximized" }),
    float = hl.dsp.window.float({ action = "toggle" }),
    center = hl.dsp.window.center(),
    -- On every workspace; Hyprland pins only floating windows.
    pin = hl.dsp.window.pin({ action = "toggle" }),

    -- A tiled window swaps places in the direction; a floating one goes to that edge.
    ---@param direction string left, right, up or down
    move_window = function(direction)
        return hl.dsp.window.move({ direction = direction })
    end,
    -- By a step, held to repeat: right and down grow the window, left and up shrink it.
    ---@param x integer pixels to add to the width
    ---@param y integer pixels to add to the height
    resize_window = function(x, y)
        return hl.dsp.window.resize({ x = x, y = y, relative = true })
    end,
    toggle_split = hl.dsp.layout("togglesplit"),
    drag = hl.dsp.window.drag(),
    resize = hl.dsp.window.resize(),

    focus_left = hl.dsp.focus({ direction = "left" }),
    focus_right = hl.dsp.focus({ direction = "right" }),
    focus_up = hl.dsp.focus({ direction = "up" }),
    focus_down = hl.dsp.focus({ direction = "down" }),

    ---@param id integer|string workspace
    workspace = function(id)
        return hl.dsp.focus({ workspace = id })
    end,
    ---@param id integer|string workspace
    move_to = function(id)
        return hl.dsp.window.move({ workspace = id })
    end,
    special = hl.dsp.workspace.toggle_special("magic"),

    -- Through the shell, which shows the indicator for them; wpctl is a fallback for when it is not running.
    volume_up = exec(
        shell_call("audio stepVolume 0.05")
            .. " || { wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+; wpctl set-mute @DEFAULT_AUDIO_SINK@ 0; }"
    ),
    volume_down = exec(
        shell_call("audio stepVolume -0.05")
            .. " || { wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-; wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -qv 'Volume: 0.00' && wpctl set-mute @DEFAULT_AUDIO_SINK@ 0; }"
    ),
    mute = exec(shell_call("audio toggleMute") .. " || wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),
    mic_mute = exec(shell_call("audio toggleMicrophone") .. " || wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),

    -- brightnessctl is a fallback for when the shell is not running.
    brightness_up = exec(shell_call("brightness step 0.05") .. " || brightnessctl -e4 -n2 set 5%+"),
    brightness_down = exec(shell_call("brightness step -0.05") .. " || brightnessctl -e4 -n2 set 5%-"),
    keyboard_light_up = exec(
        shell_call("brightness stepKeyboard 0.1") .. " || brightnessctl -d '*::kbd_backlight' set 10%+"
    ),
    keyboard_light_down = exec(
        shell_call("brightness stepKeyboard -0.1") .. " || brightnessctl -d '*::kbd_backlight' set 10%-"
    ),

    media_next = exec("playerctl next"),
    media_previous = exec("playerctl previous"),
    media_toggle = exec("playerctl play-pause"),
}
