-- ==================================================
-- WINDOW GROUP MANAGEMENT
-- ==================================================

local programs = require("modules.programs")
local mainMod = programs.mainMod
local theme = require("themes.init")
local rgba = theme.rgba

-- Toggle tabbed grouping
hl.bind(mainMod .. " + W",
    hl.dsp.group.toggle())

-- Next window in group
hl.bind(mainMod .. " + Tab",
    hl.dsp.group.next())

-- Previous window in group
hl.bind(mainMod .. " + SHIFT + Tab",
    hl.dsp.group.prev())

-- Lock/unlock the active group
hl.bind(mainMod .. " + G",
    hl.dsp.group.lock({ action = "toggle" }))

-- Alternative: lock/unlock all groups
-- hl.bind(mainMod .. " + G",
--     hl.dsp.group.lock({
--         all = true,
--         action = "toggle"
--     }))

-- Optional: remove active window from group
-- hl.bind(mainMod .. " + CTRL + W",
--     hl.dsp.window.move({ out_of_group = true }))
-- ==================================================
-- GROUP BAR APPEARANCE - ACTIVE THEME
-- ==================================================

hl.config({
    group = {
        col = {
            border_active          = rgba("mauve", "ee"),
            border_inactive        = rgba("surface1", "aa"),
            border_locked_active   = rgba("peach", "ee"),
            border_locked_inactive = rgba("surface2", "aa"),

            -- Alternative: original Hyprland colours
            -- border_active          = "0x66ffff00",
            -- border_inactive        = "0x66777700",
            -- border_locked_active   = "0x66ff5500",
            -- border_locked_inactive = "0x66775500",
        },

        groupbar = {
            enabled = true,
            height = 24,
            indicator_height = 3,
            indicator_gap = 2,

            rounding = 5,
            rounding_power = 2.0,
            round_only_edges = false,

            render_titles = true,
            text_padding = 8,

            text_color = rgba("crust", "ff"),
            text_color_inactive = rgba("text", "ff"),
            text_color_locked_active = rgba("crust", "ff"),
            text_color_locked_inactive = rgba("text", "ff"),

            scrolling = true,
            middle_click_close = true,
            stacked = false,

            col = {
                active          = rgba("mauve", "ff"),
                inactive        = rgba("surface0", "ff"),
                locked_active   = rgba("peach", "ff"),
                locked_inactive = rgba("surface2", "ff"),

                -- Alternative: original Hyprland colours
                -- active          = "0x66ffff00",
                -- inactive        = "0x66777700",
                -- locked_active   = "0x66ff5500",
                -- locked_inactive = "0x66775500",
            },

            -- Alternative: compact group bar
            -- height = 14,

            -- Alternative: square indicators
            -- rounding = 0,

            -- Alternative: vertical stacking (i3 style)
            -- stacked = true,

            -- Alternative: disable scroll switching
            -- scrolling = false,

            -- Alternative: disable middle-click closing
            -- middle_click_close = false,

            -- Alternative: hide window titles
            -- render_titles = false,
        },
    },
})
