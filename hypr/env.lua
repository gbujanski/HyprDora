-- Session environment variables.

local paths = require("hypr.lib.paths")

hl.env("XCURSOR_THEME", "Bibata-Modern-Ice")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_THEME", "Bibata-Modern-Ice")
hl.env("HYPRCURSOR_SIZE", "24")

hl.env("GDK_BACKEND", "wayland,x11,*")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")

-- Clipboard history in memory only: a password copied by hand never reaches the disk, and the history ends
-- with the session. Programs from Hyprland, the shell service and a terminal's cliphist all read this path.
-- A nested session keeps one of its own, so its shell neither adds to the real one nor clears it.
hl.env("CLIPHIST_DB_PATH", os.getenv("XDG_RUNTIME_DIR") .. (paths.dev and "/cliphist-nested/db" or "/cliphist/db"))
