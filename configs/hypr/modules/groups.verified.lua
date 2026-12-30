-- ==================================================
-- WINDOW GROUP MANAGEMENT
-- ==================================================

local programs = require("modules.programs")
local mainMod = programs.mainMod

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
