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
  hl.exec_cmd("python3 ~/.config/hypr/scripts/audio-routing.py watch")
  hl.exec_cmd("python3 ~/.config/hypr/scripts/lid-session.py watch")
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

-- Start the per-session audio router when adding this configuration live.
-- The helper uses a singleton lock, so repeated reloads do not duplicate it.
hl.on("config.reloaded", function ()
  hl.exec_cmd("python3 ~/.config/hypr/scripts/audio-routing.py watch")
  hl.exec_cmd("python3 ~/.config/hypr/scripts/lid-session.py watch")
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

local theme = require("themes.init")

-- Refer to https://wiki.hypr.land/configuring/core/config-options/
hl.config({
    general = {
        gaps_in  = 5,
        gaps_out = 20,

        border_size = 2,

        col = {
            active_border   = theme.border,
            inactive_border = theme.inactive,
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
        rounding       = theme.rounding,
        rounding_power = 2,

        -- Change transparency of focused and unfocused windows
        active_opacity   = 1.0,
        inactive_opacity = 1.0,

        shadow = {
            enabled      = true,
            range        = 4,
            render_power = 3,
            color        = theme.shadow,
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
        -- The configuration centre validates saved Lua before explicit reload.
        disable_autoreload = true,
        -- disable_autoreload = false, -- Alternative: native reload on save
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

end

--------------------------------------------------
-- MODULE: modules/workspace_policy.lua
--------------------------------------------------
package.preload["modules.workspace_policy"] = function(...)
-- Pure workspace allocation policy; no compositor calls.
local policy = {}
policy.count = 10

function policy.managed(id)
    return type(id) == "number" and id % 1 == 0
        and id >= 1 and id <= policy.count
end

local function internal(name, configured)
    if configured and configured ~= "auto" then return name == configured end
    local lower = name:lower()
    return lower == "edp" or lower == "lvds" or lower == "dsi"
        or lower:match("^edp%-") or lower:match("^lvds%-")
        or lower:match("^dsi%-")
end

-- Primary first, then physical left-to-right (top-to-bottom and name
-- break ties). Disabled outputs and mirror sinks are not logical displays.
-- DPMS is deliberately NOT part of the allocation.
function policy.allocate(monitors, configured)
    local ordered, owner, ranges = {}, {}, {}
    -- Match hardware_internal_output(): fall back to connector detection
    -- if the local override no longer exists on this machine.
    if configured and configured ~= "auto" then
        local found = false
        for _, monitor in ipairs(monitors) do
            if monitor.name == configured then found = true; break end
        end
        if not found then configured = "auto" end
    end
    for _, monitor in ipairs(monitors) do
        if monitor.enabled and not monitor.is_mirror then
            ordered[#ordered + 1] = {
                name = monitor.name, x = monitor.x, y = monitor.y,
                internal = not not internal(monitor.name, configured),
            }
        end
    end
    table.sort(ordered, function(a, b)
        if a.internal ~= b.internal then return a.internal end
        if a.x ~= b.x then return a.x < b.x end
        if a.y ~= b.y then return a.y < b.y end
        return a.name < b.name
    end)

    local n = #ordered
    if n == 0 then return owner, ranges, ordered end
    local base, remainder = policy.count // n, policy.count % n
    local id = 1
    for index, monitor in ipairs(ordered) do
        local count = base + (index <= remainder and 1 or 0)
        local range = {}
        for _ = 1, count do
            owner[id] = monitor.name
            range[#range + 1] = id
            id = id + 1
        end
        ranges[monitor.name] = range
    end
    return owner, ranges, ordered
end

-- Numbers, not compositor enumeration order, determine cycling.
-- Skip empty and unmanaged workspaces; wrap at each monitor's boundaries.
function policy.cycle(owner, monitor, active, workspaces, direction)
    local ids = {}
    for _, ws in ipairs(workspaces) do
        if policy.managed(ws.id) and owner[ws.id] == monitor
            and not ws.is_empty then
            ids[#ids + 1] = ws.id
        end
    end
    table.sort(ids)
    if #ids == 0 then return nil end
    if direction > 0 then
        for _, id in ipairs(ids) do
            if not active or id > active then return id end
        end
        return ids[1]
    end
    for index = #ids, 1, -1 do
        if not active or ids[index] < active then return ids[index] end
    end
    return ids[#ids]
end

-- An output losing its active workspace should show an occupied assigned
-- workspace if possible, otherwise its first assigned number.
function policy.replacement(range, workspaces, history)
    if not range or #range == 0 then return nil end
    local occupied = {}
    for _, ws in ipairs(workspaces) do
        if policy.managed(ws.id) and not ws.is_empty then
            occupied[ws.id] = true
        end
    end
    local allowed = {}
    for _, id in ipairs(range) do allowed[id] = true end
    for _, id in ipairs(history or {}) do
        if allowed[id] and occupied[id] then return id end
    end
    for _, id in ipairs(range) do
        if occupied[id] then return id end
    end
    return range[1]
end

return policy

end

--------------------------------------------------
-- MODULE: modules/workspaces.lua
--------------------------------------------------
package.preload["modules.workspaces"] = function(...)
--------------------------------------------------
-- DYNAMIC MULTI-MONITOR WORKSPACE MANAGEMENT
--------------------------------------------------

local mainMod = require("modules.programs").mainMod
local hardware = require("modules.hardware")
local policy = require("modules.workspace_policy")
local internal_output = hardware.get("INTERNAL_OUTPUT", "auto")

-- State is scoped to this compositor session. Only the ten-number MRU
-- history is retained across Lua reloads in the instance runtime directory.
-- No daemon, persistent workspaces or generated monitor-specific config.
local owner, ranges, ordered = {}, {}, {}
local rules, enabled_rules = {}, {}
local history = {}
local busy, topology_dirty = false, true
local pending, attempts = false, 0
local timer, close_timer
local observation
local check_occupancy, schedule_close
local last_empty_transition = "none"

-- A fired native one-shot cannot be re-enabled on Hyprland 0.57.2.
-- Retain only pending handles; every scheduled check gets a fresh timer.
local function cancel_topology()
    if timer then timer:set_enabled(false); timer = nil end
    pending = false
end

local function cancel_close()
    if close_timer then close_timer:set_enabled(false); close_timer = nil end
end

local function reset_observation()
    cancel_close()
    observation = nil
end

local function monitor_name(ws)
    return ws and ws.monitor and ws.monitor.name or nil
end

local function snapshot_focus()
    local monitor = hl.get_active_monitor()
    local ws = hl.get_active_workspace()
    local window = hl.get_active_window()
    return {
        monitor = monitor and monitor.name,
        id = ws and ws.id,
        window = window and window.address,
    }
end

-- Hyprland tears down Lua state on reload (including theme switches).
-- Retain just the MRU list within the current compositor instance. The
-- restricted offline checker has no runtime environment, so does no I/O.
local function history_path()
    local runtime = os.getenv("XDG_RUNTIME_DIR")
    local signature = os.getenv("HYPRLAND_INSTANCE_SIGNATURE")
    if not runtime or runtime:sub(1, 1) ~= "/" or not signature
        or not signature:match("^[%w_%-]+$") then return nil end
    return runtime .. "/hypr/" .. signature .. "/debianconfigs-workspace-history"
end

local function load_history()
    local path = history_path()
    local file = path and io.open(path, "r")
    if not file then return end
    local contents = file:read(128) or ""
    file:close()
    local seen = {}
    for token in contents:gmatch("%S+") do
        local id = tonumber(token)
        if policy.managed(id) and not seen[id] then
            history[#history + 1] = id
            seen[id] = true
        end
    end
end

local function save_history()
    local path = history_path()
    if not path then return end
    -- The compositor owns this existing runtime directory. If unavailable,
    -- keep the in-memory history and try again on the next change/unload.
    local file = io.open(path .. ".tmp", "w")
    if not file then return end
    local written = file:write(table.concat(history, " "), "\n")
    local closed = file:close()
    if written and closed then os.rename(path .. ".tmp", path) end
end

load_history()
hl.on("config.unload", function()
    cancel_topology()
    reset_observation()
    save_history()
end)

local function same_observation(ws)
    return observation and ws and ws.id == observation.id
        and monitor_name(ws) == observation.monitor
end

-- Only an occupied -> empty transition on the *same focused workspace*
-- can trigger automatic return. Close/destroy events are hints, not proof:
-- native event payloads and ordering can differ from simulated callbacks.
-- An empty observation is not allowed to erase the positive occupancy
-- evidence until the transition has been handled or focus has changed.
local function observe(ws, refresh_members)
    local name = monitor_name(ws)
    -- A closing animation or output transition can briefly make a Lua
    -- workspace object unavailable. Wait for a real focus observation.
    if not name then return end
    if not policy.managed(ws.id) then
        reset_observation()
        return
    end
    if not same_observation(ws) then
        reset_observation()
        observation = { id = ws.id, monitor = name, occupied = false, members = {} }
    end
    -- Stable watchdog ticks only read the active workspace's occupancy.
    -- Enumerate windows on a new occupied observation or a relevant event.
    if not ws.is_empty and (not observation.occupied or refresh_members) then
        observation.occupied = true
        local members = {}
        for _, window in ipairs(hl.get_windows()) do
            if window.mapped and window.address then
                local location = window.workspace
                if location and location.id == ws.id then members[window.address] = true end
            end
        end
        observation.members = members
    end
end

local function remember(ws, refresh_members)
    if busy then return end
    ws = ws or hl.get_active_workspace()
    observe(ws, refresh_members)
    if not ws or not policy.managed(ws.id) or history[1] == ws.id then return end
    for i = #history, 1, -1 do
        if history[i] == ws.id then table.remove(history, i) end
    end
    table.insert(history, 1, ws.id)
    save_history()
end

local function same_owner(new)
    for id = 1, policy.count do
        if owner[id] ~= new[id] then return false end
    end
    return true
end

-- Numeric workspace rules also route *not yet created* workspaces, including
-- automatic application assignments. Disable old bindings before enabling
-- new ones; cache handles so repeated docking does not accumulate rules.
local function sync_rules(new)
    local changed = false
    for id = 1, policy.count do
        local old = enabled_rules[id]
        local target = new[id]
        if old ~= target then
            if old then rules[id][old]:set_enabled(false) end
            enabled_rules[id] = nil
            if target then
                rules[id] = rules[id] or {}
                local rule = rules[id][target]
                if rule then
                    rule:set_enabled(true)
                else
                    rules[id][target] = hl.workspace_rule({
                        workspace = tostring(id),
                        monitor = target,
                        persistent = false,
                    })
                end
                enabled_rules[id] = target
            end
            changed = true
        end
    end
    -- Apply the new rules before creating/selecting a workspace in this
    -- handler. Only do this on topology changes, never on a focus event.
    if changed then hl.exec_scheduled_prop_refresh_immediately() end
end

local function select_on_monitor(name, id)
    local monitor = hl.get_monitor(name)
    if not monitor or not monitor.enabled or monitor.is_mirror then return false end
    local ws = monitor.active_workspace
    if ws and ws.id == id then return false end
    -- Native Lua monitor selector creates a missing workspace, or moves an
    -- existing workspace as a whole, then changes this monitor's view.
    monitor:set_workspace(id)
    return true
end

local function restore_focus(focus)
    -- Re-resolve the window; never retain an expired compositor object
    -- across hotplug/reload. Keep the same window and its group/tab.
    if focus.window then
        for _, window in ipairs(hl.get_windows()) do
            if window.address == focus.window and window.mapped then
                local ws = window.workspace
                if ws and policy.managed(ws.id) and owner[ws.id] then
                    select_on_monitor(owner[ws.id], ws.id)
                end
                local active = hl.get_active_window()
                local monitor = hl.get_active_monitor()
                if not active or active.address ~= focus.window
                    or not monitor or (ws and monitor_name(ws) ~= monitor.name) then
                    hl.dispatch(hl.dsp.focus({ window = window }))
                end
                return
            end
        end
    end
    if policy.managed(focus.id) and owner[focus.id] then
        select_on_monitor(owner[focus.id], focus.id)
        hl.dispatch(hl.dsp.focus({ monitor = owner[focus.id] }))
        return
    end
    -- Named, special and >10 workspaces are not redistributed.
    local monitor = focus.monitor and hl.get_monitor(focus.monitor)
    if monitor and monitor.enabled and not monitor.is_mirror then
        hl.dispatch(hl.dsp.focus({ monitor = focus.monitor }))
    end
end

local function misplaced()
    for _, ws in ipairs(hl.get_workspaces()) do
        if policy.managed(ws.id) and owner[ws.id]
            and monitor_name(ws) ~= owner[ws.id] then return true end
    end
    return false
end

local function reconcile()
    local focus = snapshot_focus()
    local new, new_ranges, new_ordered =
        policy.allocate(hl.get_monitors({ all = true }), internal_output)
    if #new_ordered == 0 then
        -- Transient no-output topology (e.g. suspend): leave windows and
        -- rules alone until a real logical output is available again.
        topology_dirty = true
        return true
    end
    local changed = not same_owner(new)
    local prior_ranges = ranges
    owner, ranges, ordered = new, new_ranges, new_ordered
    sync_rules(owner)
    -- Property refresh can itself change a monitor layout. Do not execute a
    -- now-stale move plan; let the bounded retry use the final layout.
    local after_refresh = policy.allocate(hl.get_monitors({ all = true }), internal_output)
    if not same_owner(after_refresh) then
        topology_dirty = true
        return false
    end
    local moved = false

    -- First arrange each monitor's visible workspace. Moving an active
    -- workspace directly may cause Hyprland to create a fallback workspace;
    -- set a valid replacement before moving the remaining inactive ones.
    -- A valid active workspace on another output is never stolen.
    for _, entry in ipairs(ordered) do
        local name, range = entry.name, ranges[entry.name]
        local monitor = hl.get_monitor(name)
        local active = monitor and monitor.active_workspace
        local id = active and active.id
        if monitor and #range > 0 then
            local wrong = policy.managed(id) and owner[id] ~= name
            local new_output = changed and not prior_ranges[name]
            -- Leave intentionally selected unmanaged workspaces alone;
            -- an automatically created workspace on a new output may be
            -- replaced with its first assigned workspace.
            if wrong or not active or (new_output and not policy.managed(id)
                and focus.monitor ~= name) then
                local replacement = policy.replacement(range, hl.get_workspaces(), history)
                if replacement and select_on_monitor(name, replacement) then moved = true end
            end
        end
    end

    -- Move entire workspaces (no per-window reconstruction). Re-query
    -- after changing monitor views because Hyprland may create/remove empty
    -- workspaces as a side effect. Only numbered 1..10 are managed.
    for id = 1, policy.count do
        local ws = hl.get_workspace(id)
        if ws and owner[id] and monitor_name(ws) ~= owner[id] then
            hl.dispatch(hl.dsp.workspace.move({ workspace = id, monitor = owner[id] }))
            moved = true
        end
    end

    if moved or changed then
        -- Reconciliation itself can change which workspace is visible.
        -- Start a new occupancy observation, never auto-return due to docking.
        reset_observation()
        restore_focus(focus)
    end
    topology_dirty = false
    return not misplaced()
end

local function run_reconcile()
    if busy then return false end
    busy = true
    local ok, result = pcall(reconcile)
    busy = false
    if not ok then
        print("DebianConfigs workspace reconciliation: " .. tostring(result))
        return false
    end
    remember()
    return result
end

-- Native one-shot debounce: hotplug and projection changes may emit several
-- events while the layout is being applied. Retry a bounded number of times
-- if a workspace was temporarily unavailable. Never react to mouse focus
-- changes by reassigning workspaces.
local function arm(delay)
    cancel_topology()
    pending = true
    local handle
    handle = hl.timer(function()
        if timer ~= handle then return end
        timer = nil
        pending = false
        if run_reconcile() then
            attempts = 0
            if check_occupancy and not topology_dirty then check_occupancy() end
        elseif attempts < 3 then
            attempts = attempts + 1
            arm(300)
        else
            print("DebianConfigs: workspace allocation did not settle; reload or retry.")
        end
    end, { timeout = delay, type = "oneshot" })
    timer = handle
end

local function schedule(topology)
    if busy then return end
    if topology then topology_dirty = true end
    attempts = 0
    arm(200)
end

for _, event in ipairs({
    "hyprland.start", "config.reloaded", "monitor.added",
    "monitor.removed", "monitor.layout_changed",
}) do
    hl.on(event, function() schedule(true) end)
end

-- Native mirror/unmirror can change the logical output list without delivering
-- a usable layout event (or while the event-driven one-shot is still settling).
-- Observe actual logical outputs, not cursor focus or DPMS. Direct reconciliation
-- here also recovers a missed/stalled debounce callback. Limit retries for an
-- unchanged broken topology; any new topology or explicit event is still handled.
local watched_signature, watchdog_failures
local topology_watchdog = hl.timer(function()
    if busy then return end
    local current, _, outputs = policy.allocate(
        hl.get_monitors({ all = true }), internal_output)
    local names = {}
    for _, monitor in ipairs(outputs) do names[#names + 1] = monitor.name end
    local signature = table.concat(names, "\0")
    if signature ~= watched_signature then
        watched_signature = signature
        watchdog_failures = 0
    end
    if #outputs == 0 then
        topology_dirty = true
        return
    end
    if same_owner(current) and not topology_dirty and not pending and not misplaced() then
        watchdog_failures = 0
        if check_occupancy then check_occupancy() end
        return
    end
    if (watchdog_failures or 0) >= 3 then return end
    cancel_topology()
    if run_reconcile() then
        watchdog_failures = 0
        attempts = 0
        if check_occupancy and not topology_dirty then check_occupancy() end
    else
        watchdog_failures = (watchdog_failures or 0) + 1
        topology_dirty = true
    end
end, { timeout = 750, type = "repeat" })
hl.on("config.unload", function() topology_watchdog:set_enabled(false) end)

hl.on("workspace.created", function(ws)
    if not ws or not policy.managed(ws.id) then return end
    if not owner[ws.id] or monitor_name(ws) ~= owner[ws.id] then schedule(false) end
end)
hl.on("workspace.move_to_monitor", function(ws, monitor)
    if ws and policy.managed(ws.id) and owner[ws.id]
        and (not monitor or monitor.name ~= owner[ws.id]) then schedule(false) end
end)
hl.on("workspace.active", function(ws)
    -- A workspace can become visible on an unfocused output. Do not treat
    -- that event as a keyboard-focused workspace change.
    local monitor = hl.get_active_monitor()
    if ws and monitor and monitor_name(ws) == monitor.name then remember(ws) end
end)
hl.on("monitor.focused", function(monitor)
    remember(monitor and monitor.active_workspace)
end)
hl.on("window.open", function(window)
    local current = hl.get_active_workspace()
    local ws = window and window.workspace
    remember(current, not ws or (current and ws.id == current.id))
end)
hl.on("window.move_to_workspace", function(window, destination)
    if busy then return end
    local current = hl.get_active_workspace()
    -- An explicitly moved final window should not be mistaken for a close,
    -- even if it is closed on the destination before the next timer tick.
    local moved_from_active = window and destination and same_observation(current)
        and destination.id ~= current.id and observation.members[window.address]
    remember(current, true)
    if moved_from_active and same_observation(current) then
        observation.members[window.address] = nil
        if current.is_empty or not next(observation.members) then
            observation.occupied = false
            cancel_close()
        end
    end
end)

-- Ensure hotplug immediately followed by a key press uses the current
-- allocation, instead of waiting for the debounce timer.
local function ensure_current()
    if busy then return false end
    local current = policy.allocate(hl.get_monitors({ all = true }), internal_output)
    if not same_owner(current) then topology_dirty = true end
    if pending or topology_dirty then
        cancel_topology()
        if not run_reconcile() then schedule(false); return false end
    end
    return not topology_dirty
end

local function activate(id, move)
    if not ensure_current() then return end
    local target = owner[id]
    if not target then return end
    -- Even reselecting the same empty workspace is an explicit choice.
    reset_observation()
    if move then
        local window = hl.get_active_window()
        if not window then return end
        -- Use the original window explicitly; changing the target monitor's
        -- view must not accidentally move its previously focused window.
        local ws = hl.get_workspace(id)
        if not ws or monitor_name(ws) ~= target then select_on_monitor(target, id) end
        hl.dispatch(hl.dsp.window.move({
            window = window, workspace = id, follow = true,
        }))
    else
        -- Select the target monitor even for an empty/nonexistent workspace.
        select_on_monitor(target, id)
        hl.dispatch(hl.dsp.focus({ monitor = target }))
    end
    remember()
end

for i = 1, policy.count do
    local id, key = i, i % 10
    hl.bind(mainMod .. " + " .. key, function() activate(id, false) end)
    hl.bind(mainMod .. " + SHIFT + " .. key, function() activate(id, true) end)
end

local function cycle(direction, move)
    if not ensure_current() then return end
    local monitor, active = hl.get_active_monitor(), hl.get_active_workspace()
    if not monitor then return end
    local target = policy.cycle(owner, monitor.name, active and active.id,
        hl.get_workspaces(), direction)
    if target and (not active or target ~= active.id) then activate(target, move) end
end

hl.bind(mainMod .. " + N", function() cycle(1, false) end)
hl.bind(mainMod .. " + P", function() cycle(-1, false) end)
hl.bind(mainMod .. " + SHIFT + N", function() cycle(1, true) end)
hl.bind(mainMod .. " + mouse_down", function() cycle(1, false) end)
hl.bind(mainMod .. " + mouse_up", function() cycle(-1, false) end)

-- Close/destroy events trigger a fresh, coalesced one-shot check. The existing
-- 750 ms topology watchdog also checks occupancy when steady, covering a
-- missed event or a delayed animation. No additional repeating timer,
-- process, IPC poll, or idle-time window enumeration is needed.
local auto_return_on_close = true
check_occupancy = function()
    if busy then return end
    local current = hl.get_active_workspace()
    remember(current)
    local previous = observation
    if not auto_return_on_close or not previous or not same_observation(current)
        or not current.is_empty or not previous.occupied then return end
    -- During docking, wait for the established topology reconciliation.
    if pending or topology_dirty or not ensure_current() then
        last_empty_transition = "waiting for topology:" .. previous.id
        return
    end
    current = hl.get_active_workspace()
    if observation ~= previous or not same_observation(current)
        or not current.is_empty or owner[current.id] ~= previous.monitor then return end

    -- A window that still exists and is mapped elsewhere was moved rather
    -- than closed. Do not auto-return due to that relocation. This also
    -- protects silent moves when the native move callback was missed.
    local moved, still_closing = false, false
    for _, window in ipairs(hl.get_windows()) do
        if window.mapped and previous.members[window.address] then
            local location = window.workspace
            if location and location.id ~= current.id then
                moved = true
            else
                -- The workspace may report empty before the window object
                -- leaves the compositor. Wait, rather than misclassifying
                -- a closing animation as a window move.
                still_closing = true
            end
        end
    end
    if still_closing and not moved then
        last_empty_transition = "waiting for closing animation:" .. previous.id
        return
    end
    -- Consume the occupied -> empty edge once, even if there is no suitable
    -- occupied workspace. A later deliberate empty selection is not a close.
    previous.occupied = false
    previous.members = {}
    if moved then
        last_empty_transition = "window moved:" .. previous.id
        return
    end

    local replacement = policy.replacement(ranges[previous.monitor],
        hl.get_workspaces(), history)
    local target = replacement and hl.get_workspace(replacement)
    if target and target.id ~= current.id and not target.is_empty
        and owner[target.id] == previous.monitor
        and monitor_name(target) == previous.monitor then
        last_empty_transition = "return requested:" .. current.id .. "->" .. target.id
        activate(target.id, false)
    else
        last_empty_transition = "no occupied local replacement:" .. previous.id
    end
end

-- Do not rearm an expired one-shot. Coalesce close/destroy bursts while
-- one check is pending; if the animation outlasts the check, a later event
-- or the existing watchdog observes the empty transition.
schedule_close = function()
    if not auto_return_on_close or busy then return end
    local current = hl.get_active_workspace()
    -- Do not dereference a window object that may already be destroyed.
    -- A background close cannot produce an occupied -> empty edge here.
    remember(current, true)
    if not same_observation(current) or not observation.occupied or close_timer then return end
    local candidate = observation
    local handle
    handle = hl.timer(function()
        if close_timer ~= handle then return end
        close_timer = nil
        if observation == candidate then check_occupancy() end
    end, { timeout = 100, type = "oneshot" })
    close_timer = handle
end
hl.on("window.close", schedule_close)
hl.on("window.destroy", schedule_close)

-- Optional, read-only live diagnostic via hyprctl repl. Nothing is written
-- to disk; keep the most recent empty transition available after navigating.
function debianconfigs_workspace_status()
    return string.format("workspace=%s; monitor=%s; occupied=%s; pending=%s; topology_dirty=%s; last=%s; history=%s",
        tostring(observation and observation.id),
        tostring(observation and observation.monitor),
        tostring(observation and observation.occupied), tostring(pending),
        tostring(topology_dirty), last_empty_transition, table.concat(history, " "))
end

-- Covers live config reload even if no monitor event fires. A fresh boot
-- with no available outputs is handled by the subsequent monitor/start events.
remember()
schedule(true)

-- Native workspace gestures and application assignment rules are retained.
-- No special workspace is created.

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
local theme = require("themes.init")
local rgba = theme.rgba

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
-- GROUP BAR APPEARANCE - ACTIVE THEME
-- ==================================================

hl.config({
    group = {
        col = {
            border_active          = rgba("mauve", "ee"),
            border_inactive        = rgba("surface1", "aa"),
            border_locked_active   = rgba("peach", "ee"),
            border_locked_inactive = rgba("surface2", "aa"),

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

            text_color = rgba("crust", "ff"),
            text_color_inactive = rgba("text", "ff"),
            text_color_locked_active = rgba("crust", "ff"),
            text_color_locked_inactive = rgba("text", "ff"),

            scrolling = true,
            middle_click_close = true,
            stacked = false,

            col = {
                active          = rgba("mauve", "ff"),
                inactive        = rgba("surface0", "ff"),
                locked_active   = rgba("peach", "ff"),
                locked_inactive = rgba("surface2", "ff"),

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
-- Select only an allowlisted palette; missing preference falls back to Mocha.
local config = os.getenv("XDG_CONFIG_HOME")
if not config or config == "" then config = os.getenv("HOME") .. "/.config" end
local file = io.open(config .. "/hypr-local/active-theme/name", "r")
local name = file and file:read("*l") or "mocha"
if file then file:close() end
if name ~= "dune" and name ~= "hyprland" then name = "mocha" end
local palette = require("themes." .. name)
local function rgba(key, alpha) return "rgba(" .. palette[key] .. (alpha or "ff") .. ")" end
local border = {rgba("mauve", "ee"), rgba("blue", "ee")}
local inactive = rgba("surface1", "aa")
local rounding = 10
if name == "dune" then
    border = {"rgba(d98c3fee)", "rgba(f0b35eee)", "rgba(3e7fa5ee)"}
    inactive = "rgba(241e19cc)"
    -- rounding = 2 -- Alternative: sharper Dune corners
elseif name == "hyprland" then
    border = {"rgba(33ccffee)", "rgba(00ff99ee)"}
    inactive = "rgba(595959aa)"
end
return {
    name = name, palette = palette, rgba = rgba,
    border = { colors = border, angle = 45 },
    inactive = inactive, rounding = rounding,
    shadow = tonumber("ee" .. palette.crust, 16),
}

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
-- MODULE: themes/dune.lua
--------------------------------------------------
package.preload["themes.dune"] = function(...)
-- dune colour aliases
return {
    rosewater = "f7efe2",
    flamingo = "f0e4d2",
    pink = "b07c67",
    mauve = "d98c3f",
    red = "d15a3e",
    maroon = "b0432a",
    peach = "e09545",
    yellow = "f0b35e",
    green = "88966e",
    teal = "9c8770",
    sky = "5da2cc",
    sapphire = "3e7fa5",
    blue = "3e7fa5",
    lavender = "f0b35e",
    text = "e6d8c3",
    subtext1 = "d1bfa6",
    subtext0 = "bfa88e",
    overlay2 = "a7947c",
    overlay1 = "9c8770",
    overlay0 = "75685b",
    surface2 = "53402c",
    surface1 = "3d3025",
    surface0 = "2f261e",
    base = "14110f",
    mantle = "1d1814",
    crust = "0b0908",
}

end

--------------------------------------------------
-- MODULE: themes/hyprland.lua
--------------------------------------------------
package.preload["themes.hyprland"] = function(...)
-- hyprland colour aliases
return {
    rosewater = "ffffff",
    flamingo = "e0f6f4",
    pink = "a7e6df",
    mauve = "00ccaa",
    red = "ff7777",
    maroon = "e06060",
    peach = "ffbb88",
    yellow = "f2dc85",
    green = "8be898",
    teal = "44dec0",
    sky = "66ddff",
    sapphire = "3399ee",
    blue = "66bbff",
    lavender = "66ddff",
    text = "dadada",
    subtext1 = "c4c4c4",
    subtext0 = "a8a8a8",
    overlay2 = "999999",
    overlay1 = "8a8a8a",
    overlay0 = "707070",
    surface2 = "454545",
    surface1 = "353535",
    surface0 = "272727",
    base = "181818",
    mantle = "202020",
    crust = "101010",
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


