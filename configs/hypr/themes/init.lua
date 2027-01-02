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
