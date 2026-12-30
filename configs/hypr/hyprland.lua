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

