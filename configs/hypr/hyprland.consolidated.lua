--------------------------------------------------
-- HYPRLAND CONSOLIDATED CONFIGURATION
-- Automatically generated.
--
-- Edit the modular configuration instead.
-- Regenerate using scripts/consolidate-config.sh.
--
-- External scripts, wallpapers and application
-- configurations remain separate dependencies.
--------------------------------------------------


--------------------------------------------------
-- MODULE: modules/hardware.lua
--------------------------------------------------
package.preload["modules.hardware"] = function(...)
-- ==================================================
-- LOCAL HARDWARE CONFIGURATION READER
-- ==================================================

local hardware = {}

local config_home = os.getenv("XDG_CONFIG_HOME")

if not config_home or config_home == "" then
    config_home = os.getenv("HOME") .. "/.config"
end

hardware.path = config_home .. "/hypr-local/hardware.conf"

local values = {}

local file = io.open(hardware.path, "r")

if file then
    for line in file:lines() do
        local key, value = line:match(
            "^%s*([A-Z_][A-Z0-9_]*)%s*=%s*(.-)%s*$"
        )

        if key and value and value ~= "" then
            values[key] = value
        end
    end

    file:close()
end

-- Return a string setting or its default value.
function hardware.get(key, default)
    return values[key] or default
end

-- Return a validated numeric setting.
function hardware.number(key, default, minimum, maximum)
    local value = tonumber(values[key])

    if not value or value ~= value then
        return default
    end

    if minimum and value < minimum then
        return default
    end

    if maximum and value > maximum then
        return default
    end

    return value
end

return hardware

end

--------------------------------------------------
-- MODULE: modules/monitors.lua
--------------------------------------------------
package.preload["modules.monitors"] = function(...)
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

end

--------------------------------------------------
-- MODULE: modules/programs.lua
--------------------------------------------------
package.preload["modules.programs"] = function(...)
---------------------
---- MY PROGRAMS ----
---------------------

-- Set programs that you use
local terminal    = "kitty"
local fileManager = "nemo"
local menu        = "hyprlauncher"

local mainMod = "SUPER" -- Sets "Windows" key as main modifier

return {
    terminal = terminal,
    fileManager = fileManager,
    menu = menu,
    mainMod = mainMod,
}

end

--------------------------------------------------
-- MODULE: modules/autostart.lua
--------------------------------------------------
package.preload["modules.autostart"] = function(...)
local terminal = require("modules.programs").terminal

-------------------
---- AUTOSTART ----
-------------------

-- See https://wiki.hypr.land/configuring/core/autostart/

-- Autostart necessary processes (like notifications daemons, status bars, etc.)
-- Or execute your favorite apps at launch like this:
--
hl.on("hyprland.start", function () 
  hl.exec_cmd(terminal)
-- hl.exec_cmd("nm-applet") -- Duplicate entry disabled
--   hl.exec_cmd("waybar & hyprpaper & firefox")
  hl.exec_cmd("hypridle")

  -- Initialize systemd-supervised graphical services
  hl.exec_cmd("~/.config/hypr/scripts/session-services.sh start")


  -- Graphical Polkit authentication agent (direct Hyprland session)
  -- Alternative: start authentication agent independently
  -- hl.exec_cmd("systemctl --user start hyprpolkitagent.service")

  -- Alternative: launch directly without systemd supervision
  -- hl.exec_cmd("/usr/libexec/hyprpolkitagent")

  -- Disable authentication agent autostart: comment out both commands
  hl.exec_cmd("swayosd-server")
  hl.exec_cmd("hyprpaper")

  -- Notification daemon supervised by systemd
  -- Alternative: start notification daemon independently
  -- hl.exec_cmd("systemctl --user start swaync.service")

  -- Alternative: launch directly without systemd supervision
  -- hl.exec_cmd("swaync")

  -- Disable notification daemon autostart: comment out both commands

  hl.exec_cmd("waybar -c ~/.config/waybar/config.jsonc -s ~/.config/waybar/style.css")
  -- NetworkManager system tray and authentication agent
  hl.exec_cmd("nm-applet")

  -- Bluetooth system tray and authentication agent
  hl.exec_cmd("blueman-applet")
end)

--------------------------
---- SESSION CLEANUP -----
--------------------------

hl.on("hyprland.shutdown", function ()
  hl.exec_cmd("~/.config/hypr/scripts/session-services.sh stop")

  -- Alternative: retain graphical services until user manager exits.
  -- Comment the cleanup command above.
end)

end

--------------------------------------------------
-- MODULE: modules/environment.lua
--------------------------------------------------
package.preload["modules.environment"] = function(...)
-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------

-- See https://wiki.hypr.land/configuring/core/environment-variables/

hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")

end

--------------------------------------------------
-- MODULE: modules/permissions.lua
--------------------------------------------------
package.preload["modules.permissions"] = function(...)
-----------------------
----- PERMISSIONS -----
-----------------------

-- See https://wiki.hypr.land/configuring/core/advanced-configuration/permissions/
-- Please note permission changes here require a Hyprland restart and are not applied on-the-fly
-- for security reasons

-- hl.config({
--   ecosystem = {
--     enforce_permissions = true,
--   },
-- })

-- hl.permission("/usr/(bin|local/bin)/grim", "screencopy", "allow")
-- hl.permission("/usr/(lib|libexec|lib64)/xdg-desktop-portal-hyprland", "screencopy", "allow")
-- hl.permission("/usr/(bin|local/bin)/hyprpm", "plugin", "allow")

end

--------------------------------------------------
-- MODULE: modules/appearance.lua
--------------------------------------------------
package.preload["modules.appearance"] = function(...)
-----------------------
---- LOOK AND FEEL ----
-----------------------

-- Refer to https://wiki.hypr.land/configuring/core/config-options/
hl.config({
    general = {
        gaps_in  = 5,
        gaps_out = 20,

        border_size = 2,

        col = {
            active_border   = { colors = {"rgba(cba6f7ee)", "rgba(89b4faee)"}, angle = 45 },
            inactive_border = "rgba(45475aaa)",
        },

-- Default Hyprland theme (alternative)
-- col = {
--     active_border = "rgba(33ccffee) rgba(00ff99ee) 45deg",
--     inactive_border = "rgba(595959aa)",
-- },
        -- Set to true to enable resizing windows by clicking and dragging on borders and gaps
        resize_on_border = false,

        -- Please see https://wiki.hypr.land/configuring/extra/tearing/ before you turn this on
        allow_tearing = false,

        layout = "dwindle",
    },

    decoration = {
        rounding       = 10,
        rounding_power = 2,

        -- Change transparency of focused and unfocused windows
        active_opacity   = 1.0,
        inactive_opacity = 1.0,

        shadow = {
            enabled      = true,
            range        = 4,
            render_power = 3,
            color        = 0xee11111b,
--color = 0xee11111b, hyprland
        },

        blur = {
            enabled   = true,
            size      = 3,
            passes    = 1,
            vibrancy  = 0.1696,
        },
    },

    animations = {
        enabled = true,
    },
})

end

--------------------------------------------------
-- MODULE: modules/animations.lua
--------------------------------------------------
package.preload["modules.animations"] = function(...)
-- Default curves and animations, see https://wiki.hypr.land/configuring/core/animations/
hl.curve("easeOutQuint",   { type = "bezier", points = { {0.23, 1},    {0.32, 1}    } })
hl.curve("easeInOutCubic", { type = "bezier", points = { {0.65, 0.05}, {0.36, 1}    } })
hl.curve("linear",         { type = "bezier", points = { {0, 0},       {1, 1}       } })
hl.curve("almostLinear",   { type = "bezier", points = { {0.5, 0.5},   {0.75, 1}    } })
hl.curve("quick",          { type = "bezier", points = { {0.15, 0},    {0.1, 1}     } })

-- Default springs
hl.curve("easy",           { type = "spring", mass = 1, stiffness = 238.1191, damping = 24.21279333 })

hl.animation({ leaf = "global",        enabled = true,  speed = 10,   bezier = "default" })
hl.animation({ leaf = "border",        enabled = true,  speed = 5.39, bezier = "easeOutQuint" })
hl.animation({ leaf = "windows",       enabled = true,  speed = 4.79, spring = "easy" })
hl.animation({ leaf = "windowsIn",     enabled = true,  speed = 4.1,  spring = "easy",         style = "popin 87%" })
hl.animation({ leaf = "windowsOut",    enabled = true,  speed = 1.49, bezier = "linear",       style = "popin 87%" })
hl.animation({ leaf = "fadeIn",        enabled = true,  speed = 1.73, bezier = "almostLinear" })
hl.animation({ leaf = "fadeOut",       enabled = true,  speed = 1.46, bezier = "almostLinear" })
hl.animation({ leaf = "fade",          enabled = true,  speed = 3.03, bezier = "quick" })
hl.animation({ leaf = "layers",        enabled = true,  speed = 3.81, bezier = "easeOutQuint" })
hl.animation({ leaf = "layersIn",      enabled = true,  speed = 4,    bezier = "easeOutQuint", style = "fade" })
hl.animation({ leaf = "layersOut",     enabled = true,  speed = 1.5,  bezier = "linear",       style = "fade" })
hl.animation({ leaf = "fadeLayersIn",  enabled = true,  speed = 1.79, bezier = "almostLinear" })
hl.animation({ leaf = "fadeLayersOut", enabled = true,  speed = 1.39, bezier = "almostLinear" })
hl.animation({ leaf = "workspaces",    enabled = true,  speed = 1.94, bezier = "almostLinear", style = "fade" })
hl.animation({ leaf = "workspacesIn",  enabled = true,  speed = 1.21, bezier = "almostLinear", style = "fade" })
hl.animation({ leaf = "workspacesOut", enabled = true,  speed = 1.94, bezier = "almostLinear", style = "fade" })
hl.animation({ leaf = "zoomFactor",    enabled = true,  speed = 7,    bezier = "quick" })

end

--------------------------------------------------
-- MODULE: modules/layouts.lua
--------------------------------------------------
package.preload["modules.layouts"] = function(...)
-- Ref https://wiki.hypr.land/configuring/core/rules/workspace-rules/
-- "Smart gaps" / "No gaps when only"
-- uncomment all if you wish to use that.
-- hl.workspace_rule({ workspace = "w[tv1]", gaps_out = 0, gaps_in = 0 })
-- hl.workspace_rule({ workspace = "f[1]",   gaps_out = 0, gaps_in = 0 })
-- hl.window_rule({
--     name  = "no-gaps-wtv1",
--     match = { float = false, workspace = "w[tv1]" },
--     border_size = 0,
--     rounding    = 0,
-- })
-- hl.window_rule({
--     name  = "no-gaps-f1",
--     match = { float = false, workspace = "f[1]" },
--     border_size = 0,
--     rounding    = 0,
-- })

-- See https://wiki.hypr.land/configuring/layouts/dwindle-layout/ for more
hl.config({
    dwindle = {
        preserve_split = true, -- You probably want this
    },
})

-- See https://wiki.hypr.land/configuring/layouts/master-layout/ for more
hl.config({
    master = {
        new_status = "master",
    },
})

-- See https://wiki.hypr.land/configuring/layouts/scrolling-layout/ for more
hl.config({
    scrolling = {
        fullscreen_on_one_column = true,
    },
})

end

--------------------------------------------------
-- MODULE: modules/misc.lua
--------------------------------------------------
package.preload["modules.misc"] = function(...)
----------------
----  MISC  ----
----------------

hl.config({
    misc = {
        force_default_wallpaper = -1,    -- Set to 0 or 1 to disable the anime mascot wallpapers
        disable_hyprland_logo   = false, -- If true disables the random hyprland logo / anime girl background. :(
    },
})


----------------
---- LAYERS ----
----------------

hl.config({
    layers = {
        allow_new_top_layers_over_existing_fullscreen = true, -- Set to false to make newly mapped top layers render below existing covering fullscreen window
    },
})

end

--------------------------------------------------
-- MODULE: modules/input.lua
--------------------------------------------------
package.preload["modules.input"] = function(...)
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

end

--------------------------------------------------
-- MODULE: modules/keybindings.lua
--------------------------------------------------
package.preload["modules.keybindings"] = function(...)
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

-- Reload configuration
hl.bind(
    mainMod .. " + SHIFT + C",
    hl.dsp.exec_cmd("hyprctl reload")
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

end

--------------------------------------------------
-- MODULE: modules/workspaces.lua
--------------------------------------------------
package.preload["modules.workspaces"] = function(...)
--------------------------------------------------
-- WORKSPACE MANAGEMENT
--------------------------------------------------

local mainMod = require("modules.programs").mainMod

--------------------------------------------------
-- Workspace mapping
--------------------------------------------------

--  1 :  Terminal
--  2 :   തീക്കുറു
--  3 :   നമ്മളിടം
--  4 :  സിനിമ പിടിത്തം
--  5 :  ഇരുട്ടറ
--  6 :  ഫയലുകൾ
--  7 : 7
--  8 :   പണി
--  9 : 9
-- 10 : 10

-- Workspace names and icons are rendered by Waybar.
-- Numerical IDs are used internally by Hyprland.

--------------------------------------------------
-- Numerical workspace navigation
--------------------------------------------------

for i = 1, 10 do
    local key = i % 10

    -- Switch to workspace
    hl.bind(
        mainMod .. " + " .. key,
        hl.dsp.focus({ workspace = i })
    )

    -- Move window and follow it
    hl.bind(
        mainMod .. " + SHIFT + " .. key,
        hl.dsp.window.move({
            workspace = i,
            follow = true,
        })
    )

    -- Alternative: move silently without following
    -- Replace follow = true with follow = false.
end

--------------------------------------------------
-- Cycle through existing workspaces
--------------------------------------------------

hl.bind(
    mainMod .. " + N",
    hl.dsp.focus({ workspace = "e+1" })
)

hl.bind(
    mainMod .. " + P",
    hl.dsp.focus({ workspace = "e-1" })
)

--------------------------------------------------
-- Move window to next existing workspace
--------------------------------------------------

hl.bind(
    mainMod .. " + SHIFT + N",
    hl.dsp.window.move({
        workspace = "e+1",
        follow = true,
    })
)

--------------------------------------------------
-- Mouse wheel workspace navigation
--------------------------------------------------

hl.bind(
    mainMod .. " + mouse_down",
    hl.dsp.focus({ workspace = "e+1" })
)

hl.bind(
    mainMod .. " + mouse_up",
    hl.dsp.focus({ workspace = "e-1" })
)

--------------------------------------------------
-- Special workspaces
--------------------------------------------------

-- Scratchpad intentionally disabled.


--------------------------------------------------
-- RETURN TO LAST OCCUPIED WORKSPACE ON CLOSE
--------------------------------------------------

local auto_return_on_close = true
local workspace_history = {}
local occupied = {}

--------------------------------------------------
-- Track workspace history
--------------------------------------------------

local function remember_workspace(ws)
    if not ws or ws.id < 1 then
        return
    end

    for i = #workspace_history, 1, -1 do
        if workspace_history[i] == ws.id then
            table.remove(workspace_history, i)
        end
    end

    table.insert(workspace_history, 1, ws.id)
    occupied[ws.id] = not ws.is_empty
end

--------------------------------------------------
-- Initialize workspace occupancy
--------------------------------------------------

for _, ws in ipairs(hl.get_workspaces()) do
    occupied[ws.id] = not ws.is_empty
end

remember_workspace(hl.get_active_workspace())

--------------------------------------------------
-- Track workspace changes
--------------------------------------------------

hl.on("workspace.active", function(ws)
    remember_workspace(ws)
end)

--------------------------------------------------
-- Track newly opened windows
--------------------------------------------------

hl.on("window.open", function()
    local ws = hl.get_active_workspace()

    if ws then
        occupied[ws.id] = not ws.is_empty
    end
end)

--------------------------------------------------
-- Return when the active workspace becomes empty
--------------------------------------------------

hl.on("window.destroy", function()

    if not auto_return_on_close then
        return
    end

    local active = hl.get_active_workspace()

    if not active or active.id < 1 then
        return
    end

    local id = active.id
    local was_occupied = occupied[id]
    local is_empty = active.is_empty

    occupied[id] = not is_empty

    -- Only act on an occupied-to-empty transition.
    if not was_occupied or not is_empty then
        return
    end

    local workspaces = hl.get_workspaces()
    local available = {}

    for _, ws in ipairs(workspaces) do
        if ws.id > 0 and not ws.is_empty then
            available[ws.id] = true
        end
    end

    -- Prefer the most recently visited workspace.
    for _, previous_id in ipairs(workspace_history) do
        if previous_id ~= id and available[previous_id] then
            hl.dispatch(
                hl.dsp.focus({ workspace = previous_id })
            )
            return
        end
    end

    -- Fallback to an occupied workspace.
    for _, ws in ipairs(workspaces) do
        if available[ws.id] and ws.id ~= id then
            hl.dispatch(
                hl.dsp.focus({ workspace = ws.id })
            )
            return
        end
    end
end)

end

--------------------------------------------------
-- MODULE: modules/windowrules.lua
--------------------------------------------------
package.preload["modules.windowrules"] = function(...)
--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------

-- See https://wiki.hypr.land/configuring/core/rules/

-- Example window rules that are useful

local suppressMaximizeRule = hl.window_rule({
    -- Ignore maximize requests from all apps. You'll probably like this.
    name  = "suppress-maximize-events",
    match = { class = ".*" },

    suppress_event = "maximize",
})
-- suppressMaximizeRule:set_enabled(false)

hl.window_rule({
    -- Fix some dragging issues with XWayland
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },

    no_focus = true,
})

-- Layer rules also return a handle.
-- local overlayLayerRule = hl.layer_rule({
--     name  = "no-anim-overlay",
--     match = { namespace = "^my-overlay$" },
--     no_anim = true,
-- })
-- overlayLayerRule:set_enabled(false)

-- Hyprland-run windowrule
hl.window_rule({
    name  = "move-hyprland-run",
    match = { class = "hyprland-run" },

    move  = "20 monitor_h-120",
    float = true,
})

end

--------------------------------------------------
-- MODULE: modules/applications.lua
--------------------------------------------------
package.preload["modules.applications"] = function(...)
--------------------------------------------------
-- AUTOMATIC APPLICATION ASSIGNMENT
--------------------------------------------------

-- true  : Switch to the application's workspace.
-- false : Open application in the background.

local follow_workspace = true

-- Alternative:
-- local follow_workspace = false

--------------------------------------------------
-- Application-to-workspace mapping
--------------------------------------------------

local assignments = {

    -- Workspace 1:  Terminal
    {
        name = "terminals",
        class = "^(kitty|cool-retro-term|Gnome-terminal|gnome-terminal|org[.]gnome[.]Terminal)$",
        workspace = 1,
    },

    -- Workspace 2:  തീക്കുറുക്കൻ
    {
        name = "firefox",
        class = "^(firefox-esr|firefox)$",
        workspace = 2,
    },

    -- Workspace 3:  നമ്മളിടം
    {
        name = "chromium",
        class = "^(Chromium|chromium|chromium-browser|org[.]chromium[.]Chromium)$",
        workspace = 3,
    },

    -- Workspace 4:  സിനിമ പിടിത്തം
    {
        name = "kdenlive",
        class = "^(kdenlive|Kdenlive|org[.]kde[.]kdenlive)$",
        workspace = 4,
    },

    -- Workspace 5:  ഇരുട്ടറ
    {
        name = "tor-browser",
        class = "^(Tor Browser|tor-browser|torbrowser|org[.]torproject[.]torbrowser)$",
        workspace = 5,
    },

    -- Workspace 6:  ഫയലുകൾ
    {
        name = "nemo",
        class = "^(Nemo|nemo|org[.]nemo[.]Nemo)$",
        workspace = 6,
    },

    -- Workspace 7: Unassigned

    -- Workspace 8:  പണി
    {
        name = "vscode",
        class = "^(Code|code|code-oss|VSCodium|codium)$",
        workspace = 8,
    },

    {
        name = "octave",
        class = "^(octave-gui|octave|org[.]octave[.]Octave)$",
        workspace = 8,
    },

    {
        name = "matlab",
        class = "^(MATLAB.*|Matlab.*|matlab.*)$",
        workspace = 8,
    },

    -- Workspace 9: Unassigned
    -- Workspace 10: Unassigned
}

--------------------------------------------------
-- Register application assignment rules
--------------------------------------------------

for _, app in ipairs(assignments) do

    local target = tostring(app.workspace)

    if not follow_workspace then
        target = target .. " silent"
    end

    hl.window_rule({
        name = "assign-" .. app.name,
        match = {
            initial_class = app.class,
        },
        workspace = target,
    })

end

end

--------------------------------------------------
-- MODULE: modules/groups.lua
--------------------------------------------------
package.preload["modules.groups"] = function(...)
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
-- ==================================================
-- GROUP BAR APPEARANCE - CATPPUCCIN MOCHA
-- ==================================================

hl.config({
    group = {
        col = {
            border_active          = "rgba(cba6f7ee)",
            border_inactive        = "rgba(45475aaa)",
            border_locked_active   = "rgba(fab387ee)",
            border_locked_inactive = "rgba(585b70aa)",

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

            text_color = "rgba(11111bff)",
            text_color_inactive = "rgba(cdd6f4ff)",
            text_color_locked_active = "rgba(11111bff)",
            text_color_locked_inactive = "rgba(cdd6f4ff)",

            scrolling = true,
            middle_click_close = true,
            stacked = false,

            col = {
                active          = "rgba(cba6f7ff)",
                inactive        = "rgba(313244ff)",
                locked_active   = "rgba(fab387ff)",
                locked_inactive = "rgba(585b70ff)",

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

end

--------------------------------------------------
-- MODULE: modules/resize.lua
--------------------------------------------------
package.preload["modules.resize"] = function(...)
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

end

--------------------------------------------------
-- MODULE: modules/screenshots.lua
--------------------------------------------------
package.preload["modules.screenshots"] = function(...)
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

end

--------------------------------------------------
-- MODULE: modules/displays.lua
--------------------------------------------------
package.preload["modules.displays"] = function(...)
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

end

--------------------------------------------------
-- MODULE: themes/init.lua
--------------------------------------------------
package.preload["themes.init"] = function(...)
--------------------------------------------------
-- ACTIVE DESKTOP THEME
--------------------------------------------------

return require("themes.mocha")

-- Future alternatives:
-- return require("themes.macchiato")
-- return require("themes.frappe")
-- return require("themes.latte")

end

--------------------------------------------------
-- MODULE: themes/mocha.lua
--------------------------------------------------
package.preload["themes.mocha"] = function(...)
--------------------------------------------------
-- CATPPUCCIN MOCHA
-- Static desktop colour palette
--------------------------------------------------

return {
    rosewater = "f5e0dc",
    flamingo  = "f2cdcd",
    pink      = "f5c2e7",
    mauve     = "cba6f7",
    red       = "f38ba8",
    maroon    = "eba0ac",
    peach     = "fab387",
    yellow    = "f9e2af",
    green     = "a6e3a1",
    teal      = "94e2d5",
    sky       = "89dceb",
    sapphire  = "74c7ec",
    blue      = "89b4fa",
    lavender  = "b4befe",

    text      = "cdd6f4",
    subtext1  = "bac2de",
    subtext0  = "a6adc8",

    overlay2  = "9399b2",
    overlay1  = "7f849c",
    overlay0  = "6c7086",

    surface2  = "585b70",
    surface1  = "45475a",
    surface0  = "313244",

    base      = "1e1e2e",
    mantle    = "181825",
    crust     = "11111b",
}

end

--------------------------------------------------
-- ORIGINAL ENTRY POINT
--------------------------------------------------
-- Hyprland modular configuration
-- Debian Forky / Hyprland 0.57.2

-- Monitor and shared program definitions
require("modules.monitors")
require("modules.programs")

-- Session configuration
require("modules.autostart")
require("modules.environment")
require("modules.permissions")

-- Appearance and layouts
require("modules.appearance")
require("modules.animations")
require("modules.layouts")
require("modules.misc")

-- Input and keybindings
-- Workspace bindings are loaded by keybindings.lua.
require("modules.input")
require("modules.keybindings")

-- Window rules
require("modules.windowrules")

-- Automatic application-to-workspace assignment
require("modules.applications")
require("modules.groups")
require("modules.resize")
require("modules.screenshots")
require("modules.displays")


