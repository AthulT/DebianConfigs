-- ==================================================
-- INTERNAL DISPLAY
-- ==================================================

hl.monitor({
    output   = "eDP-1",
    mode     = "1920x1080@60.00100",
    position = "0x0",
    scale    = 1.2,
    disabled = false,
})

-- ==================================================
-- EXTERNAL DISPLAY FALLBACK
-- ==================================================

hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto-right",
    scale    = 1,
    disabled = false,

    -- Alternative: automatic scaling
    -- scale = "auto",

    -- Alternative display arrangements
    -- position = "auto-left",
    -- position = "auto-up",
    -- position = "auto-down",

    -- Alternative: duplicate by default
    -- mirror = "eDP-1",
})
