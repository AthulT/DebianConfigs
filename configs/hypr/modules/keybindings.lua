--------------------------------------------------
-- KEYBOARD BINDINGS
--------------------------------------------------

local programs = require("modules.programs")

local terminal = programs.terminal
local fileManager = programs.fileManager
local menu = programs.menu
local mainMod = programs.mainMod

--------------------------------------------------
-- Application launchers
--------------------------------------------------

-- Terminal
hl.bind(
    mainMod .. " + Return",
    hl.dsp.exec_cmd(terminal)
)

-- Application launcher
hl.bind(
    mainMod .. " + Space",
    hl.dsp.exec_cmd(menu)
)

-- Theme picker (no Waybar module).
hl.bind(
    mainMod .. " + CTRL + T",
    hl.dsp.exec_cmd("~/.config/hypr/scripts/debian-theme menu")
)

-- Configuration centre: search canonical files, folders and checked actions.
hl.bind(
    mainMod .. " + CTRL + C",
    hl.dsp.exec_cmd("~/.config/hypr/scripts/config-centre.py menu"),
    { description = "Configuration centre" }
)

-- File manager
hl.bind(
    mainMod .. " + SHIFT + D",
    hl.dsp.exec_cmd(fileManager)
)

-- Firefox ESR
hl.bind(
    mainMod .. " + SHIFT + F",
    hl.dsp.exec_cmd("firefox-esr")
)

-- Tor Browser
hl.bind(
    mainMod .. " + SHIFT + T",
    hl.dsp.exec_cmd("torbrowser-launcher")
)

-- Google Meet
hl.bind(
    mainMod .. " + SHIFT + M",
    hl.dsp.exec_cmd(
        "~/.config/hypr/scripts/meeting.sh"
    )
)

--------------------------------------------------
-- Session management
--------------------------------------------------

-- Lock screen
hl.bind(
    mainMod .. " + L",
    hl.dsp.exec_cmd("loginctl lock-session")
)

-- Logout with confirmation
hl.bind(
    mainMod .. " + SHIFT + E",
    hl.dsp.exec_cmd(
        "$HOME/.config/hypr/scripts/logout.sh"
    )
)

-- Checked reload: never bypass the sanity checker from the shortcut.
hl.bind(
    mainMod .. " + SHIFT + C",
    hl.dsp.exec_cmd("~/.config/hypr/scripts/config-centre.py apply hyprland")
)

--------------------------------------------------
-- Window management
--------------------------------------------------

-- Gracefully close focused window
hl.bind(
    mainMod .. " + SHIFT + Q",
    hl.dsp.window.close()
)

-- Toggle fullscreen
hl.bind(
    mainMod .. " + F",
    hl.dsp.window.fullscreen({
        action = "toggle",
        mode = "fullscreen",
    })
)

-- Toggle floating
hl.bind(
    mainMod .. " + SHIFT + Space",
    hl.dsp.window.float({
        action = "toggle",
    })
)

--------------------------------------------------
-- Dwindle split management
--------------------------------------------------

-- Horizontal split: next window opens to the right
hl.bind(
    mainMod .. " + H",
    hl.dsp.layout("preselect r")
)

-- Vertical split: next window opens below
hl.bind(
    mainMod .. " + V",
    hl.dsp.layout("preselect d")
)

-- Toggle existing split orientation
hl.bind(
    mainMod .. " + E",
    hl.dsp.layout("togglesplit")
)

--------------------------------------------------
-- Directional focus and window movement
--------------------------------------------------

local directions = {
    { key = "left",  direction = "left"  },
    { key = "right", direction = "right" },
    { key = "up",    direction = "up"    },
    { key = "down",  direction = "down"  },
}

for _, item in ipairs(directions) do

    -- Focus window
    hl.bind(
        mainMod .. " + " .. item.key,
        hl.dsp.focus({
            direction = item.direction,
        })
    )

    -- Move window
    hl.bind(
        mainMod .. " + SHIFT + " .. item.key,
        hl.dsp.window.move({
            direction = item.direction,
        })
    )

end

--------------------------------------------------
-- Workspace management
--------------------------------------------------

require("modules.workspaces")

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Laptop multimedia keys for volume and LCD brightness
-- hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
-- hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })
-- hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, repeating = true })
-- hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true, repeating = true })
-- hl.bind("XF86MonBrightnessUp",  hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%+"),                  { locked = true, repeating = true })
-- hl.bind("XF86MonBrightnessDown",hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%-"),                  { locked = true, repeating = true })

-- Volume keys (repeat while held + work on lockscreen)
-- hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("swayosd-client --output-volume raise"))
-- hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("swayosd-client --output-volume lower"))
-- hl.bind("XF86AudioMute", hl.dsp.exec_cmd("swayosd-client --output-volume mute-toggle"))
-- hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("swayosd-client --input-volume mute-toggle"))

-- ==================================================
-- AUDIO CONTROLS
-- ==================================================

local volume_step = 5
local volume_max = 100

-- Alternative: original i3 volume increment
-- local volume_step = 10

-- Alternative: finer volume adjustment
-- local volume_step = 2

-- Alternative: allow amplified volume
-- local volume_max = 150

-- Increase speaker volume
hl.bind(
    "XF86AudioRaiseVolume",
    hl.dsp.exec_cmd(
        "swayosd-client --output-volume +" ..
        volume_step .. " --max-volume " .. volume_max
    ),
    { locked = true, repeating = true }
)

-- Decrease speaker volume
hl.bind(
    "XF86AudioLowerVolume",
    hl.dsp.exec_cmd(
        "swayosd-client --output-volume -" ..
        volume_step .. " --max-volume " .. volume_max
    ),
    { locked = true, repeating = true }
)

-- Toggle speaker mute
hl.bind(
    "XF86AudioMute",
    hl.dsp.exec_cmd("swayosd-client --output-volume mute-toggle"),
    { locked = true }
)

-- Toggle microphone mute
hl.bind(
    "XF86AudioMicMute",
    hl.dsp.exec_cmd("swayosd-client --input-volume mute-toggle"),
    { locked = true }
)

-- Brightness keys
-- hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("swayosd-client --brightness raise"))
-- hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("swayosd-client --brightness lower"))

-- ==================================================
-- DISPLAY BRIGHTNESS CONTROLS
-- ==================================================

-- Brightness settings and hardware detection are managed by:
-- ~/.config/hypr-local/hardware.conf
-- ~/.config/hypr/scripts/brightness.sh

hl.bind(
    "XF86MonBrightnessUp",
    hl.dsp.exec_cmd("~/.config/hypr/scripts/brightness.sh up"),
    { locked = true, repeating = true }
)

hl.bind(
    "XF86MonBrightnessDown",
    hl.dsp.exec_cmd("~/.config/hypr/scripts/brightness.sh down"),
    { locked = true, repeating = true }
)

-- Requires playerctl
-- hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { locked = true })
-- hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
-- hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
--hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { locked = true })
-- ==================================================
-- MEDIA PLAYBACK CONTROLS
-- ==================================================

hl.bind(
    "XF86AudioNext",
    hl.dsp.exec_cmd("swayosd-client --playerctl next"),
    { locked = true }
)

hl.bind(
    "XF86AudioPrev",
    hl.dsp.exec_cmd("swayosd-client --playerctl prev"),
    { locked = true }
)

hl.bind(
    "XF86AudioPlay",
    hl.dsp.exec_cmd("swayosd-client --playerctl play-pause"),
    { locked = true }
)

hl.bind(
    "XF86AudioPause",
    hl.dsp.exec_cmd("swayosd-client --playerctl play-pause"),
    { locked = true }
)

hl.bind(
    "XF86AudioStop",
    hl.dsp.exec_cmd("swayosd-client --playerctl stop"),
    { locked = true }
)

-- ==================================================
-- ALTERNATIVE: MEDIA CONTROLS WITHOUT OSD
-- ==================================================

-- hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
-- hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })
-- hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
-- hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
-- hl.bind("XF86AudioStop", hl.dsp.exec_cmd("playerctl stop"), { locked = true })
