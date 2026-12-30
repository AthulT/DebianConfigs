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
  hl.exec_cmd("swayosd-server")
  hl.exec_cmd("hyprpaper")
  hl.exec_cmd("waybar -c ~/.config/waybar/config.jsonc -s ~/.config/waybar/style.css")
  -- NetworkManager system tray and authentication agent
  hl.exec_cmd("nm-applet")

  -- Bluetooth system tray and authentication agent
  hl.exec_cmd("blueman-applet")
end)
