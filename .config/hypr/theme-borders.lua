-- Border colors for the current theme.
--
-- The theme engine (quickshell/theme-switcher/Theme.qml) owns the palette. It
-- writes the slice the compositor needs into the quickshell config dir, so
-- this module only has to read it:
--
--     ~/.config/quickshell/hypr-theme.conf
--         active1=rgba(abc7ff)
--         active2=rgba(bec6dc)
--         angle=45
--         inactive=rgba(44474e)
--
-- Reading it here (instead of hardcoding colors) means the borders survive a
-- reload or a reboot: the file is written whenever the theme changes, and
-- hyprland.lua picks it up the next time it runs. While the session is live
-- the engine pushes the same values with `hyprctl eval 'hl.config(...)'`, so
-- both paths have to agree on the format.

local function configDir()
    return os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")
end

local function readBorders()
    local file = io.open(configDir() .. "/quickshell/hypr-theme.conf", "r")
    if not file then
        return nil
    end

    local values = {}
    for line in file:lines() do
        local key, value = line:match("^%s*(%w+)%s*=%s*(.-)%s*$")
        if key and value ~= "" then
            values[key] = value
        end
    end
    file:close()

    return values
end

local borders = readBorders() or {}

-- The active border is a gradient (two colors of the accent family), the
-- inactive one is a single flat color. `hl.config` wants the gradient as a
-- table -- the old "rgba(a) rgba(b) 45deg" string is not accepted.
return {
    active = {
        colors = {
            borders.active1 or "rgba(8d9199ff)",
            borders.active2 or "rgba(59c6c8ff)"
        },
        angle = tonumber(borders.angle) or 45
    },
    inactive = borders.inactive or "rgba(43474eff)"
}
