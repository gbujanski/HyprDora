-- Entry point of the HyprDora config. The user's hyprland.lua only loads this file.

local hypr_dir = debug.getinfo(1, "S").source:match("^@(.*)/init%.lua$")
package.path = hypr_dir:match("^(.*)/[^/]+$") .. "/?.lua;" .. package.path

local paths = require("hypr.lib.paths")
local user = require("hypr.lib.user")

_G.act = require("hypr.lib.actions")

require("hypr.env")
require("hypr.look")
require("hypr.input")
require("hypr.rules")
require("hypr.autostart")

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })
user.load("monitors")
-- Settings the shell writes, such as keyboard layouts and the pointer; settings.lua below can override them.
user.load("input")
-- Whether windows animate, which the shell writes from its Appearance settings.
user.load("animations")
-- Workspaces applications open on, which the shell writes from its settings.
user.load("workspaces")
-- The magnifier, which the shell writes from its Accessibility settings.
user.load("accessibility")

-- Shortcuts the shell writes from its settings, then the user's own binds.lua, which wins.
require("hypr.lib.binds").apply(require("hypr.binds"), {
    { "shortcuts.lua", user.load("shortcuts") },
    { "binds.lua", user.load("binds") },
}, paths.dev)

user.load("settings")
