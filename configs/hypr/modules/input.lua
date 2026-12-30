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



-- Example: external mouse configuration
-- hl.device({
--     name = "epic-mouse-v1",
--     sensitivity = -0.5,
--     natural_scroll = false,
-- })

-- ==================================================
-- OPTIONAL LOCAL INPUT DEVICE OVERRIDES
-- ==================================================

local hardware = require("modules.hardware")

local function configure_device(name)
    -- Automatic mode inherits the global input settings.
    if name == "auto" or name == "" then
        return
    end

    -- Reject malformed device names.
    if not name:match("^[%w_.-]+$") then
        return
    end

    hl.device({
        name = name,
        sensitivity = 0,
        natural_scroll = true,

        -- Alternative: slower pointer
        -- sensitivity = -0.3,

        -- Alternative: faster pointer
        -- sensitivity = 0.3,

        -- Alternative: traditional scrolling
        -- natural_scroll = false,
    })
end

configure_device(hardware.get("TRACKPOINT_DEVICE", "auto"))
configure_device(hardware.get("TOUCHPAD_DEVICE", "auto"))
