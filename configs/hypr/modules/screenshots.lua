-- ==================================================
-- SCREENSHOT KEYBINDINGS
-- ==================================================

local script = "$HOME/.config/hypr/scripts/screenshot.sh"

-- Select a region
hl.bind("Print",
    hl.dsp.exec_cmd(script .. " region"))

-- Capture entire desktop
hl.bind("SHIFT + Print",
    hl.dsp.exec_cmd(script .. " fullscreen"))

-- Capture active window
hl.bind("CTRL + Print",
    hl.dsp.exec_cmd(script .. " window"))

-- Alternative: Super + Print for active window
-- hl.bind("SUPER + Print",
--     hl.dsp.exec_cmd(script .. " window"))
