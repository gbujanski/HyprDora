-- Merges default and user keybindings and registers them.

local user = require("hypr.lib.user")

local M = {}

---Returns a comparable form of a key combination, independent of case and order.
---@param keys string key combination such as "SUPER + T"
---@return string
local function normalized(keys)
    local parts = {}
    for part in keys:gmatch("[^+%s]+") do
        parts[#parts + 1] = part:lower()
    end
    table.sort(parts)
    return table.concat(parts, "+")
end

---Returns what makes an entry unique: its keys, and whether it acts on release.
---@param entry table keybinding entry
---@return string
local function identity(entry)
    local release = entry[4] ~= nil and entry[4].release
    return normalized(entry[1]) .. (release and ":release" or "")
end

---Returns the keybindings of a list with the group heading each comes under, leaving the headings out.
---@param list table[] entries and headings such as { group = "Windows" }
---@param defaults boolean whether these are the defaults, each its own origin
---@return table[] copies of the entries, each with its `group` or none, `from` and `origin`
local function grouped(list, defaults)
    local result = {}
    local group = nil
    for _, entry in ipairs(list) do
        if entry.group ~= nil and entry[1] == nil then
            group = entry.group
        else
            result[#result + 1] = {
                entry[1],
                entry[2],
                entry[3],
                entry[4],
                group = group,
                from = entry.from,
                origin = defaults and entry[1] or nil,
            }
        end
    end
    return result
end

---Reports keys listed more than once in one file. A default turned off there leaves its keys to another entry:
---one after it, or one moved to them from anywhere in the file, as moves come last.
---@param entries table[] keybinding entries
---@param source string file name for the message
local function report_duplicates(entries, source)
    local seen = {}
    for _, entry in ipairs(entries) do
        local key = identity(entry)
        local earlier = seen[key]
        local off = entry[2] == false
        if earlier and not (off and earlier.from) then
            user.report("duplicate keybinding in " .. source .. ": " .. entry[1])
        end
        if not off then
            seen[key] = entry
        end
    end
end

---Combines the lists. A later entry replaces an earlier one for the same keys, and `false` removes it; one
---without a group of its own keeps the earlier one's. An entry with `from` moves the keybinding at those keys
---to its own, with its action, description, options, group and origin, in its place unless its new keys have
---one. A list's moves come after its other entries, all taken out first, so one can go to the keys another
---leaves or one turned off.
---@param defaults table[] default entries
---@param layers table[] lists of user entries, each { file name, entries }, the last winning
---@return table[] merged entries in order
local function merged(defaults, layers)
    local result = {}
    local index = {}
    local function put(entry)
        local key = identity(entry)
        if index[key] then
            entry.group = entry.group or result[index[key]].group
            result[index[key]] = entry
        else
            result[#result + 1] = entry
            index[key] = #result
        end
    end
    for _, entry in ipairs(defaults) do
        put(entry)
    end
    for _, layer in ipairs(layers) do
        local moves = {}
        for _, entry in ipairs(layer[2]) do
            if entry.from then
                local at = index[identity({ entry.from })]
                if at and result[at][2] then
                    local moved = result[at]
                    result[at] = { moved[1], false, nil, moved[4] }
                    moves[#moves + 1] = {
                        at = at,
                        entry = { entry[1], moved[2], moved[3], moved[4], group = moved.group, origin = moved.origin },
                    }
                else
                    user.report("no keybinding at " .. entry.from .. " to move in " .. layer[1])
                end
            end
        end
        for _, entry in ipairs(layer[2]) do
            if not entry.from then
                put(entry)
            end
        end
        for _, move in ipairs(moves) do
            local left = result[move.at]
            if index[identity(move.entry)] == nil and left[2] == false then
                index[identity(left)] = nil
                result[move.at] = move.entry
                index[identity(move.entry)] = move.at
            else
                put(move.entry)
            end
        end
    end
    return result
end

---Registers keybindings, and the submap the shell records a new shortcut in.
---@param defaults table[] default entries: { keys, action, description, options }, and group headings
---@param layers table[] the user's files, each { file name, entries or nil }, the last winning
---@param dev boolean whether SUPER is replaced by ALT, because an outer session captures SUPER
function M.apply(defaults, layers, dev)
    defaults = grouped(defaults, true)
    report_duplicates(defaults, "defaults")
    local user_layers = {}
    for _, layer in ipairs(layers) do
        local name, entries = layer[1], layer[2]
        if entries ~= nil and type(entries) ~= "table" then
            user.report(name .. " must return a list")
            entries = nil
        end
        entries = grouped(entries or {}, false)
        report_duplicates(entries, name)
        user_layers[#user_layers + 1] = { name, entries }
    end

    for _, entry in ipairs(merged(defaults, user_layers)) do
        if entry[2] then
            local options = {}
            for name, value in pairs(entry[4] or {}) do
                options[name] = value
            end
            -- Hyprland keeps one description, so the group and the default's keys, which the settings change
            -- it by, go around it, after tabs the shell splits on.
            options.description = entry[3] and table.concat({ entry.group or "", entry[3], entry.origin or "" }, "\t")
            -- A combination that already has ALT, such as the magnifier's SUPER + ALT, takes CTRL for SUPER instead,
            -- as a key may appear once.
            local keys = entry[1]
            if dev then
                keys = keys:gsub("SUPER", keys:find("ALT") and "CTRL" or "ALT")
            end
            hl.bind(keys, entry[2], options)
        end
    end

    -- Empty, so the keys pressed while the shell records a shortcut reach it rather than what they start.
    -- Escape leaves it, should the shell not.
    hl.define_submap("record", function()
        hl.bind("Escape", hl.dsp.submap("reset"))
    end)
end

return M
