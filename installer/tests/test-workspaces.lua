-- Run with Lua 5.4. No live Hyprland, displays or input are modified.
local root = assert(arg[1], "repository root required")
package.path = root .. "/configs/hypr/?.lua;" .. package.path
local policy = require("modules.workspace_policy")
local passes = 0

local function eq(actual, expected, message)
    assert(actual == expected, (message or "comparison") ..
        ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
local function pass(message)
    passes = passes + 1
    print("PASS: " .. message)
end
local function output(name, x, y, enabled, mirror, dpms)
    return { name = name, x = x, y = y or 0, enabled = enabled ~= false,
        is_mirror = mirror == true, dpms_status = dpms ~= false }
end

-- Exhaustive distribution count including more screens than workspaces.
for n = 1, 15 do
    local monitors = { output("eDP-1", 0) }
    for i = 2, n do monitors[i] = output("DP-" .. i, i * 1920) end
    local owner, ranges, ordered = policy.allocate(monitors, "auto")
    eq(#ordered, n)
    eq(ordered[1].name, "eDP-1")
    local next_id = 1
    for i, monitor in ipairs(ordered) do
        local range = ranges[monitor.name]
        eq(#range, 10 // n + (i <= 10 % n and 1 or 0))
        for _, id in ipairs(range) do
            eq(id, next_id); eq(owner[id], monitor.name)
            next_id = next_id + 1
        end
    end
    eq(next_id, 11)
end
pass("balanced contiguous ranges for 1–15 displays (including zero allocations)")

local monitors = {
    output("DP-right", 1920), output("DP-left", -1920),
    output("eDP-1", 0), output("HDMI-tied", -1920, -1080),
    output("disabled", -5000, 0, false), output("mirror", -4000, 0, true, true),
}
local owner, ranges, order = policy.allocate(monitors, "auto")
eq(order[1].name, "eDP-1"); eq(order[2].name, "HDMI-tied")
eq(order[3].name, "DP-left"); eq(order[4].name, "DP-right")
eq(#ranges["eDP-1"], 3); eq(#ranges["HDMI-tied"], 3)
eq(#ranges["DP-left"], 2); eq(#ranges["DP-right"], 2)
eq(ranges.disabled, nil); eq(ranges.mirror, nil)
pass("laptop primary, physical ordering, deterministic tie-breaks, excludes disabled and mirror sinks")

local _, _, external = policy.allocate({ output("eDP-1", 0, 0, false),
    output("DP-2", 100), output("DP-1", -100) }, "eDP-1")
eq(external[1].name, "DP-1")
local _, _, custom = policy.allocate({ output("DP-1", -100),
    output("my-panel", 100) }, "my-panel")
eq(custom[1].name, "my-panel")
local _, _, fallback = policy.allocate({ output("DP-1", -100),
    output("eDP-2", 100) }, "eDP-1")
eq(fallback[1].name, "eDP-2")
local o, r = policy.allocate({ output("eDP-1", 0, 0, true, false, false),
    output("DP-1", 100, 0, true, true) }, "auto")
eq(o[10], "eDP-1"); eq(#r["eDP-1"], 10)
eq(next((policy.allocate({}, "auto"))), nil)
pass("external-only, local hardware override/fallback, mirror, DPMS and no-output handling")

local owned = policy.allocate({ output("eDP-1",0), output("DP-1",100) }, "auto")
local ws_data = { { id=9,is_empty=false }, {id=1,is_empty=false},
    {id=3,is_empty=true}, {id=11,is_empty=false}, {id=5,is_empty=false},
    {id=2,is_empty=false}, {id=-99,is_empty=false}, {id=8,is_empty=false} }
eq(policy.cycle(owned,"eDP-1",2,ws_data,1),5)
eq(policy.cycle(owned,"eDP-1",5,ws_data,1),1)
eq(policy.cycle(owned,"eDP-1",1,ws_data,-1),5)
eq(policy.cycle(owned,"DP-1",8,ws_data,-1),9)
eq(policy.cycle(owned,"missing",1,ws_data,1),nil)
eq(policy.cycle(owned,"eDP-1",3,ws_data,-1),2)
eq(policy.replacement({1,2,3,4,5},ws_data,{9,2,5}),2)
eq(policy.replacement({3,4},{},{9,2}),3)
pass("local numeric cycling wraps, skips empty/unmanaged; replacement honours local history")

-- Fake only the Hyprland boundary, then load the real production module.
-- Model distinct visible/keyboard focus, whole-workspace moves, app rule
-- creation, async events, and initially absent/temporarily disabled outputs.
local events, bindings, timers, registered, moves = {}, {}, {}, {}, {}
local mons, spaces, windows, focused, active_window = {}, {}, {}, nil, nil
local refreshes = 0
local function emit(event, ...)
    for _, cb in ipairs(events[event] or {}) do cb(...) end
end
local function list(map)
    local result = {}
    for _, value in pairs(map) do result[#result+1] = value end
    return result
end
local function define_ws(id, name, count)
    local ws = { id=id, monitor=assert(mons[name]), is_empty=count == 0,
        windows=count or 1, name=tostring(id) }
    spaces[id]=ws
    return ws
end
local function window_for(ws, address)
    local w={address=address,workspace=ws,mapped=true}
    windows[address]=w; ws.last_window=w; return w
end
local function focus(name, ws)
    focused=assert(mons[name])
    if ws then focused.active_workspace=ws end
    active_window=focused.active_workspace and focused.active_workspace.last_window or nil
    emit("monitor.focused",focused); emit("workspace.active",focused.active_workspace)
end
local function move_ws(ws, m)
    if ws.monitor == m then return end
    moves[#moves+1]={id=ws.id,to=m.name}
    if ws.monitor.active_workspace == ws then ws.monitor.active_workspace=nil end
    ws.monitor=m
    emit("workspace.move_to_monitor",ws,m)
end
local function create_monitor(name,x)
    local m=output(name,x)
    function m:set_workspace(id)
        local ws=spaces[id]
        if ws then move_ws(ws,self) else
            ws=define_ws(id,self.name,0)
            emit("workspace.created",ws)
        end
        self.active_workspace=ws
        if focused==self then focus(self.name,ws) end
    end
    mons[name]=m
    return m
end
local function rule_target(id)
    local target
    for _, rule in ipairs(registered) do
        if rule.enabled and tonumber(rule.spec.workspace)==id then
            assert(not target,"two enabled bindings for workspace "..id)
            target=rule.spec.monitor
        end
    end
    return target
end
local function operation(name) return function(spec) return {name=name,spec=spec} end end
hl = {
    get_monitors=function() return list(mons) end,
    get_monitor=function(name) return mons[name] end,
    get_workspace=function(id) return spaces[id] end,
    get_workspaces=function() return list(spaces) end,
    get_windows=function() return list(windows) end,
    get_active_monitor=function() return focused end,
    get_active_workspace=function() return focused and focused.active_workspace end,
    get_active_window=function() return active_window end,
    on=function(event,cb) events[event]=events[event] or {}; table.insert(events[event],cb) end,
    bind=function(key,cb) assert(not bindings[key]); bindings[key]=cb end,
    workspace_rule=function(spec)
        local rule={spec=spec,enabled=true}
        function rule:set_enabled(value) self.enabled=value end
        table.insert(registered,rule)
        return rule
    end,
    exec_scheduled_prop_refresh_immediately=function() refreshes=refreshes+1 end,
    timer=function(cb,opts)
        local t={cb=cb,enabled=true,timeout=opts.timeout,type=opts.type}
        function t:set_enabled(value) self.enabled=value end
        function t:set_timeout(value) self.timeout=value end
        table.insert(timers,t); return t
    end,
    dsp={focus=operation("focus"),workspace={move=operation("move_ws")},
        window={move=operation("move_window")}},
    dispatch=function(op)
        local s=op.spec
        if op.name=="move_ws" then move_ws(assert(spaces[s.workspace]),assert(mons[s.monitor]))
        elseif op.name=="focus" then
            if s.window then
                local w=s.window
                w.workspace.monitor:set_workspace(w.workspace.id)
                focus(w.workspace.monitor.name,w.workspace); active_window=w
            elseif s.monitor then focus(s.monitor)
            else error("unexpected focus shape") end
        elseif op.name=="move_window" then
            local w=assert(s.window)
            local target=assert(rule_target(s.workspace))
            local dest=spaces[s.workspace] or define_ws(s.workspace,target,0)
            eq(dest.monitor.name,target)
            w.workspace.windows=w.workspace.windows-1
            w.workspace.is_empty=w.workspace.windows==0
            if w.workspace.last_window==w then w.workspace.last_window=nil end
            w.workspace=dest; dest.last_window=w
            dest.windows=dest.windows+1; dest.is_empty=false
            if s.follow then focus(target,dest) end
            emit("window.move_to_workspace",w,dest)
        else error("unknown operation") end
    end,
}
local function flush()
    for _=1,10 do
        local ran=false
        for _, timer in ipairs(timers) do
            if timer.enabled and timer.type ~= "repeat" then
                timer.enabled=false; timer.cb(); ran=true
            end
        end
        if not ran then return end
    end
    error("timer/event feedback loop")
end
local function tick()
    for _, timer in ipairs(timers) do
        if timer.enabled and timer.type == "repeat" then timer.cb() end
    end
end
local function press(key) assert(bindings["SUPER + "..key],key)() end
local function assert_assignments()
    local expected=policy.allocate(list(mons),"auto")
    for id=1,10 do
        eq(rule_target(id),expected[id],"workspace rule "..id)
        if spaces[id] then eq(spaces[id].monitor.name,expected[id],"workspace placement "..id) end
    end
end

package.loaded["modules.programs"]={mainMod="SUPER"}
package.loaded["modules.hardware"]={get=function(_,default) return default end}
local laptop=create_monitor("eDP-1",0)
local w2=window_for(define_ws(2,laptop.name,1),"firefox")
local w9=window_for(define_ws(9,laptop.name,1),"private")
local w1=window_for(define_ws(1,laptop.name,1),"kitty")
focus(laptop.name,w2.workspace)
require("modules.workspaces")
flush()
assert_assignments()
eq(#registered,10); eq(refreshes,1)
pass("single-monitor startup binds all ten non-persistent workspaces")

-- Exact monitor/workspace arrangement from Athul's submitted JSON.
local dp=create_monitor("DP-1",1600)
local w3=window_for(define_ws(3,dp.name,1),"terminal")
focus(dp.name,w3.workspace)
emit("monitor.added",dp); emit("monitor.layout_changed"); emit("monitor.layout_changed")
flush()
assert_assignments()
eq(w3.workspace.id,3); eq(w9.workspace.id,9)
eq(w3.workspace.monitor.name,laptop.name); eq(w9.workspace.monitor.name,dp.name)
eq(focused.name,laptop.name); eq(active_window,w3)
eq(dp.active_workspace.id,9)
pass("reported two-display case moves entire workspace 3 and 9, preserves focused window")

local n=#moves; local rule_count=#registered; local old_refreshes=refreshes
focus(dp.name,w9.workspace); focus(laptop.name,w3.workspace)
emit("monitor.layout_changed"); flush()
eq(#moves,n); eq(#registered,rule_count); eq(refreshes,old_refreshes)
pass("mouse monitor changes and repeated layout events do not move workspaces or add rules")

press("6")
eq(focused.name,dp.name); eq(dp.active_workspace.id,6); eq(spaces[6].is_empty,true)
press("N"); eq(focused.name,dp.name); eq(dp.active_workspace.id,9)
press("P"); eq(dp.active_workspace.id,9)
press("2"); eq(focused.name,laptop.name); eq(active_window,w2)
press("SHIFT + 0"); eq(w2.workspace.id,10); eq(w2.workspace.monitor.name,dp.name)
eq(focused.name,dp.name); eq(active_window,w2)
assert_assignments()
pass("numeric and move-follow bindings route missing workspaces, cycle is monitor-local")

-- Application assignment to an uncreated workspace uses the enabled monitor rule.
local app=define_ws(8,assert(rule_target(8)),1)
local w8=window_for(app,"editor")
emit("workspace.created",app); emit("window.open",w8); flush()
eq(w8.workspace.monitor.name,dp.name)
pass("application assignment to a newly created workspace inherits monitor binding")

-- Close on an otherwise occupied monitor; do not jump to the other monitor.
focus(dp.name,app); emit("window.open",w8)
app.windows=0; app.is_empty=true; app.last_window=nil; w8.mapped=false
active_window=nil; emit("window.destroy"); flush()
eq(focused.name,dp.name)
assert(dp.active_workspace.id==9 or dp.active_workspace.id==10)
press("6"); emit("window.destroy"); flush()
eq(dp.active_workspace.id,6)
pass("return-on-close is monitor-local and intentionally empty selection is retained")

-- DPMS is not topology. Mirroring and disable remove logical outputs.
dp.dpms_status=false; emit("monitor.layout_changed"); flush()
assert_assignments(); eq(refreshes,old_refreshes)
dp.dpms_status=true
local third=create_monitor("DP-2",-1800)
third.active_workspace=define_ws(11,third.name,0)
focus(laptop.name,w3.workspace)
emit("monitor.added",third); flush(); assert_assignments()
eq(rule_target(5),third.name); eq(rule_target(8),dp.name)
eq(focused.name,laptop.name); eq(active_window,w3)
pass("third display gets physical left-most secondary range; focused window retained")

-- Simulate compositor unplugging DP-2 and DP-1, moving their workspaces
-- to the surviving screen before the layout event is delivered.
for _, m in ipairs({third,dp}) do
    for _, ws in pairs(spaces) do if ws.monitor==m then move_ws(ws,laptop) end end
    mons[m.name]=nil; emit("monitor.removed",m)
end
emit("monitor.layout_changed"); flush(); assert_assignments()
eq(w2.workspace.id,10); eq(w9.workspace.id,9)
eq(w2.workspace.monitor.name,laptop.name); eq(w9.workspace.monitor.name,laptop.name)
local before_dock=#registered
dp=create_monitor("DP-1",1600)
dp.active_workspace=define_ws(12,dp.name,0)
emit("monitor.added",dp); flush(); assert_assignments()
eq(#registered,before_dock,"reuse old monitor-rule handles")
eq(dp.active_workspace.monitor.name,dp.name)
eq(w9.workspace.id,9); eq(w9.workspace.monitor.name,dp.name)
pass("disconnect/reconnect restores numbered workspaces without duplicate rule handles")

-- Mirror sinks and disabled laptop (external-only projection).
dp.is_mirror=true
for _, ws in pairs(spaces) do if ws.monitor==dp then move_ws(ws,laptop) end end
focus(laptop.name,w3.workspace)
emit("monitor.layout_changed"); flush()
assert_assignments()
eq(rule_target(10),laptop.name)
dp.is_mirror=false
laptop.enabled=false
for _, ws in pairs(spaces) do if ws.monitor==laptop then move_ws(ws,dp) end end
focus(dp.name,w3.workspace)
emit("monitor.layout_changed"); flush()
assert_assignments()
eq(rule_target(1),dp.name); eq(rule_target(10),dp.name)
laptop.enabled=true
emit("monitor.layout_changed"); flush()
assert_assignments()
eq(w3.workspace.monitor.name,laptop.name)
eq(focused.name,laptop.name); eq(active_window,w3)
pass("mirrored and external-only transitions restore full workspace ranges and focus")

-- The live regression: Hyprland changes mirror state WITHOUT a usable monitor
-- event. The timer, not a keyboard action, must restore the correct ownership.
tick() -- establish observed baseline
dp.is_mirror=true
for _, ws in pairs(spaces) do
    if ws.monitor==dp then ws.monitor=laptop end -- no workspace move event
end
dp.active_workspace=nil
focus(laptop.name,w3.workspace)
tick()
assert_assignments()
eq(rule_target(10),laptop.name)
eq(w9.workspace.monitor.name,laptop.name)
dp.is_mirror=false
dp.active_workspace=define_ws(13,dp.name,0)
-- No monitor.layout_changed, config.reloaded, timer flush or keyboard press.
tick()
assert_assignments()
eq(rule_target(6),dp.name)
eq(w9.workspace.monitor.name,dp.name)
eq(w2.workspace.monitor.name,dp.name)
eq(active_window,w3)
eq(focused.name,laptop.name)
pass("silent duplicate-to-extend transition reconciles automatically, without keypress")
local steady_moves, steady_rules, steady_refreshes=#moves,#registered,refreshes
for i=1,5 do tick() end
eq(#moves,steady_moves)
eq(#registered,steady_rules)
eq(refreshes,steady_refreshes)
pass("idle topology watchdog does not move workspaces or churn rules")

-- No output, then resume; managed rules remain safe during transition.
laptop.enabled=false; dp.enabled=false; emit("monitor.layout_changed"); flush()
local before=#moves
press("1"); eq(#moves,before)
laptop.enabled=true; dp.enabled=true; emit("monitor.layout_changed"); flush()
assert_assignments()
pass("transient no-output topology does not move or create workspaces; resume settles")

print("ALL WORKSPACE LUA TESTS PASSED (" .. passes .. ")")
