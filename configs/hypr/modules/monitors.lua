-- ==================================================
-- PORTABLE MONITOR CONFIGURATION
-- ==================================================

local hardware = require("modules.hardware")

-- Machine-specific settings are read from:
-- ~/.config/hypr-local/hardware.conf

local internal_output = hardware.get("INTERNAL_OUTPUT", "auto")
local internal_mode = hardware.get("INTERNAL_MODE", "preferred")
local internal_position = hardware.get("INTERNAL_POSITION", "0x0")
local internal_scale = hardware.number("INTERNAL_SCALE", 1, 0.5, 4)

local external_mode = hardware.get("EXTERNAL_MODE", "preferred")
local external_position = hardware.get("EXTERNAL_POSITION", "auto-right")
local external_scale = hardware.number("EXTERNAL_SCALE", 1, 0.5, 4)

-- ==================================================
-- INTERNAL DISPLAY
-- ==================================================

-- Apply a dedicated monitor rule only when an
-- explicit connector has been configured locally.

if internal_output ~= "auto"
    and internal_output:match("^[%w_-]+$") then

    hl.monitor({
        output   = internal_output,
        mode     = internal_mode,
        position = internal_position,
        scale    = internal_scale,
        disabled = false,
    })
end

-- ==================================================
-- GENERIC MONITOR FALLBACK
-- ==================================================

-- Applies to monitors without an explicit rule.
-- Also provides a safe default on fresh installations.

hl.monitor({
    output   = "",
    mode     = external_mode,
    position = external_position,
    scale    = external_scale,
    disabled = false,

    -- Alternative: automatic scaling
    -- scale = "auto",

    -- Alternative display arrangements
    -- position = "auto-left",
    -- position = "auto-up",
    -- position = "auto-down",

    -- Alternative: mirror the configured internal display
    -- mirror = internal_output,
})
