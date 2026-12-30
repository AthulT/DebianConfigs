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
