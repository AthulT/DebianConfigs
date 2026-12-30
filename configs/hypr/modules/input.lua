-- ==================================================
-- INPUT CONFIGURATION
-- ==================================================

hl.config({
    input = {

        -- ==========================================
        -- KEYBOARD
        -- ==========================================

        kb_layout  = "us",
        kb_variant = "",
        kb_model   = "",
        kb_options = "",
        kb_rules   = "",

        -- ==========================================
        -- POINTER
        -- ==========================================

        follow_mouse = 1,

        -- Alternative: click to focus
        -- follow_mouse = 0,

        sensitivity = 0,

        -- Alternative: slower pointer
        -- sensitivity = -0.3,

        -- Alternative: faster pointer
        -- sensitivity = 0.3,

        -- Natural scrolling for pointing devices
        natural_scroll = true,

        -- Alternative: traditional scrolling
        -- natural_scroll = false,

        -- ==========================================
        -- TOUCHPAD
        -- ==========================================
        touchpad = {

            natural_scroll = true,

            -- Alternative: traditional scrolling
            -- natural_scroll = false,

            -- Tap-to-click and tap-and-drag are enabled
            -- by default in Hyprland 0.57.2.

            drag_lock = 1,

            -- Alternative: disable drag lock
            -- drag_lock = 0,
        },

    },
})

-- ==================================================
-- TOUCHPAD GESTURES
-- ==================================================

hl.gesture({
    fingers = 3,
    direction = "horizontal",
    action = "workspace"
})

-- ==================================================
-- DEVICE-SPECIFIC CONFIGURATION
-- ==================================================

hl.device({
    name = "elan-trackpoint",
    sensitivity = 0,
    natural_scroll = true,

    -- Alternative: faster TrackPoint
    -- sensitivity = 0.3,

    -- Alternative: traditional scrolling
    -- natural_scroll = false,
})

hl.device({
    name = "elan-touchpad",
    sensitivity = 0,
    natural_scroll = true,

    -- Alternative: faster touchpad
    -- sensitivity = 0.3,
})

-- Example: external mouse configuration
-- hl.device({
--     name = "epic-mouse-v1",
--     sensitivity = -0.5,
--     natural_scroll = false,
-- })
