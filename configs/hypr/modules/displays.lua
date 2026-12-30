-- ==================================================
-- DISPLAY MANAGEMENT
-- ==================================================

local display_menu =
    "$HOME/.config/hypr/scripts/display-menu.sh"

-- ThinkPad Fn + F7
hl.bind(
    "XF86Display",
    hl.dsp.exec_cmd(display_menu),
    { description = "Display projection menu" }
)

-- Alternative: Windows-style projection shortcut
-- hl.bind("SUPER + P", hl.dsp.exec_cmd(display_menu))

-- Optional: direct advanced display settings
-- hl.bind("SUPER + SHIFT + P", hl.dsp.exec_cmd("wdisplays"))
