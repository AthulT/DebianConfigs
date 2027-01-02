-- Evaluate consolidated configuration in a separate, restricted Lua VM.
-- This is a preflight model, NOT Hyprland's native parser. No compositor
-- object, event handler, timer callback or command can run in this VM.
local candidate = assert(arg[1], "candidate configuration required")
local config_home = assert(arg[2], "configuration home required")
local home = assert(arg[3], "home required")
local options, preload, loaded = {}, {}, {}
local env = {
    assert=assert, error=error, ipairs=ipairs, pairs=pairs, next=next,
    pcall=pcall, xpcall=xpcall, select=select, tonumber=tonumber,
    tostring=tostring, type=type, math=math, string=string, table=table,
    utf8=utf8, print=function() end,
    package={preload=preload},
    os={getenv=function(key)
        if key == "HOME" then return home end
        if key == "XDG_CONFIG_HOME" then return config_home end
    end},
    io={open=function(path, mode)
        assert(mode == nil or mode == "r", "offline check permits only reads")
        assert(path == config_home.."/hypr-local/hardware.conf"
            or path == config_home.."/hypr-local/active-theme/name",
            "offline check refuses file access: "..tostring(path))
        return io.open(path, "r")
    end},
}
env.require = function(name)
    if loaded[name] ~= nil then return loaded[name] end
    assert(type(preload[name]) == "function", "unknown consolidated module: "..tostring(name))
    loaded[name] = true
    local result = preload[name](name)
    if result ~= nil then loaded[name] = result end
    return loaded[name]
end

local function nonempty(value, label)
    assert(type(value) == "string" and #value > 0, label.." must be a nonempty string")
end
local function tbl(value, label)
    assert(type(value) == "table", label.." must be a table")
end
local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end
local function handle()
    return {set_enabled=function() end, set_timeout=function() end}
end
local function option(name, value)
    assert(name:match("^[%w_%.]+$"), "invalid option name: "..name)
    local kind = type(value)
    if kind == "table" then
        if value.colors ~= nil then
            tbl(value.colors, name..".colors")
            assert(#value.colors > 0, name.." has no gradient colors")
            for _, c in ipairs(value.colors) do
                assert(type(c) == "string" or finite(c), name.." contains an invalid color")
            end
            assert(value.angle == nil or finite(value.angle), name.." has invalid angle")
            kind = "table"
        elseif #value > 0 or value.x ~= nil or value.y ~= nil then
            kind = "table"
        else
            for key, sub in pairs(value) do
                nonempty(key, "option key")
                option(name.."."..key, sub)
            end
            return
        end
    else
        assert(kind == "boolean" or kind == "string" or finite(value),
            "unsupported option value: "..name)
    end
    -- Types and numeric values are compared to metadata from the live
    -- compositor by the Python caller. Never evaluate output as commands.
    options[#options+1] = {name, kind, kind == "number" and tostring(value) or ""}
end
local dsp = {}
local dispatchers = {
    "exec_cmd", "focus", "layout", "submap", "group.lock", "group.next",
    "group.prev", "group.toggle", "window.close", "window.drag",
    "window.float", "window.fullscreen", "window.move", "window.resize",
    "workspace.move",
}
for _, name in ipairs(dispatchers) do
    local group, member = name:match("^(%w+)%.(%w+)$")
    local fn = function() return function() error("dispatcher executed during offline check") end end
    if group then
        dsp[group] = dsp[group] or {}
        dsp[group][member] = fn
    else
        dsp[name] = fn
    end
end

env.hl = {
    dsp=dsp,
    config=function(t)
        tbl(t, "hl.config")
        for key, value in pairs(t) do
            nonempty(key, "option key")
            option(key, value)
        end
    end,
    bind=function(key, callback, flags)
        nonempty(key, "binding key")
        assert(type(callback) == "function", "invalid binding action: "..key)
        if flags ~= nil then tbl(flags, "binding flags") end
        return handle()
    end,
    define_submap=function(name, callback)
        nonempty(name, "submap")
        assert(type(callback) == "function", "invalid submap callback")
        callback() -- register only the mocked binds, never press them
    end,
    on=function(event, callback)
        nonempty(event, "event")
        assert(type(callback) == "function", "invalid event callback")
        return handle() -- never invoke
    end,
    timer=function(callback, settings)
        assert(type(callback) == "function", "invalid timer callback")
        tbl(settings, "timer settings")
        assert(finite(settings.timeout) and settings.timeout >= 0, "invalid timer timeout")
        return handle() -- never start
    end,
    env=function(key, value)
        nonempty(key, "environment name")
        assert(type(value) == "string", "invalid environment value")
    end,
    curve=function(name, settings)
        nonempty(name, "curve"); tbl(settings, "curve settings")
    end,
    animation=function(t) tbl(t, "animation"); nonempty(t.leaf, "animation leaf") end,
    monitor=function(t) tbl(t, "monitor"); assert(type(t.output) == "string", "invalid output") end,
    device=function(t) tbl(t, "device"); nonempty(t.name, "device name") end,
    gesture=function(t) tbl(t, "gesture"); assert(finite(t.fingers), "invalid gesture fingers") end,
    permission=function(a,b,c) nonempty(a,"permission target"); nonempty(b,"permission type"); nonempty(c,"permission mode") end,
    window_rule=function(t) tbl(t,"window rule"); return handle() end,
    layer_rule=function(t) tbl(t,"layer rule"); return handle() end,
    workspace_rule=function(t) tbl(t,"workspace rule"); return handle() end,
    get_workspaces=function() return {} end,
    get_windows=function() return {} end,
    get_monitors=function() return {} end,
    get_active_workspace=function() return nil end,
    get_active_monitor=function() return nil end,
    get_active_window=function() return nil end,
    get_workspace=function() return nil end,
    get_monitor=function() return nil end,
    exec_cmd=function() error("command execution prohibited during offline check") end,
    dispatch=function() error("live dispatch prohibited during offline check") end,
    exec_scheduled_prop_refresh_immediately=function() error("live refresh prohibited during offline check") end,
}
-- Only the restricted environment above is available to loaded modules.
assert(loadfile(candidate, "t", env))()
assert(#options > 0, "no Hyprland options evaluated")
for _, entry in ipairs(options) do
    io.write(table.concat(entry, "\t"), "\n")
end
