-- ==================================================
-- I3-STYLE WINDOW RESIZE MODE
-- ==================================================

local programs = require("modules.programs")
local mainMod = programs.mainMod

-- Resize increment in pixels
local step = 10

-- Alternative: faster resizing
-- local step = 25

-- Alternative: finer resizing
-- local step = 5

local function resize(x, y)
    return hl.dsp.window.resize({
        x = x,
        y = y,
        relative = true,
    })
end

-- Enter resize mode
hl.bind(mainMod .. " + R",
    hl.dsp.submap("resize"),
    { description = "Enter resize mode" })

-- Resize mode bindings
hl.define_submap("resize", function()

    hl.bind("left",
        resize(-step, 0),
        { repeating = true })

    hl.bind("right",
        resize(step, 0),
        { repeating = true })

    hl.bind("up",
        resize(0, -step),
        { repeating = true })

    hl.bind("down",
        resize(0, step),
        { repeating = true })

    -- Exit resize mode
    hl.bind("Escape", hl.dsp.submap("reset"))
    hl.bind("Return", hl.dsp.submap("reset"))

    hl.bind(mainMod .. " + R",
        hl.dsp.submap("reset"))

    -- Alternative: exit on any unrecognized key
    -- hl.bind("catchall", hl.dsp.submap("reset"))

end)
-- ==================================================
-- DIRECT KEYBOARD RESIZING
-- ==================================================

hl.bind(mainMod .. " + CTRL + left",
    resize(-step, 0),
    { repeating = true })

hl.bind(mainMod .. " + CTRL + right",
    resize(step, 0),
    { repeating = true })

hl.bind(mainMod .. " + CTRL + up",
    resize(0, -step),
    { repeating = true })

hl.bind(mainMod .. " + CTRL + down",
    resize(0, step),
    { repeating = true })
