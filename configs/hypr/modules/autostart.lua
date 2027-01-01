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
