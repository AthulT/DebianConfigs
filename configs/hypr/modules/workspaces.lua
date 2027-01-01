--------------------------------------------------
-- DYNAMIC MULTI-MONITOR WORKSPACE MANAGEMENT
--------------------------------------------------

local mainMod = require("modules.programs").mainMod
local hardware = require("modules.hardware")
local policy = require("modules.workspace_policy")
local internal_output = hardware.get("INTERNAL_OUTPUT", "auto")

-- All state is scoped to this Lua config/session. No daemon, persistent
-- workspaces, generated monitor-specific config or external process.
local owner, ranges, ordered = {}, {}, {}
local rules, enabled_rules = {}, {}
local history, occupied = {}, {}
local busy, topology_dirty = false, true
local pending, attempts = false, 0
local timer, close_timer
local close_candidate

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

local function remember()
    if busy then return end
    local ws = hl.get_active_workspace()
    if not ws or not policy.managed(ws.id) then return end
    for i = #history, 1, -1 do
        if history[i] == ws.id then table.remove(history, i) end
    end
    table.insert(history, 1, ws.id)
    occupied[ws.id] = not ws.is_empty
end

local function refresh_occupancy()
    occupied = {}
    for _, ws in ipairs(hl.get_workspaces()) do
        if policy.managed(ws.id) then occupied[ws.id] = not ws.is_empty end
    end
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

    if moved or changed then restore_focus(focus) end
    refresh_occupancy()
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
    pending = true
    if timer then
        timer:set_enabled(false)
        timer:set_timeout(delay)
        timer:set_enabled(true)
    else
        timer = hl.timer(function()
            pending = false
            if run_reconcile() then
                attempts = 0
            elseif attempts < 3 then
                attempts = attempts + 1
                arm(300)
            else
                print("DebianConfigs: workspace allocation did not settle; reload or retry.")
            end
        end, { timeout = delay, type = "oneshot" })
    end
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
        return
    end
    if (watchdog_failures or 0) >= 3 then return end
    if timer then timer:set_enabled(false) end
    pending = false
    if run_reconcile() then
        watchdog_failures = 0
        attempts = 0
    else
        watchdog_failures = (watchdog_failures or 0) + 1
        topology_dirty = true
    end
end, { timeout = 750, type = "repeat" })

hl.on("workspace.created", function(ws)
    if not ws or not policy.managed(ws.id) then return end
    if not owner[ws.id] or monitor_name(ws) ~= owner[ws.id] then schedule(false) end
end)
hl.on("workspace.move_to_monitor", function(ws, monitor)
    if ws and policy.managed(ws.id) and owner[ws.id]
        and (not monitor or monitor.name ~= owner[ws.id]) then schedule(false) end
end)
hl.on("workspace.active", remember)
hl.on("monitor.focused", remember)
hl.on("window.open", function()
    if not busy then refresh_occupancy(); remember() end
end)
hl.on("window.move_to_workspace", function()
    if not busy then refresh_occupancy(); remember() end
end)

-- Ensure hotplug immediately followed by a key press uses the current
-- allocation, instead of waiting for the debounce timer.
local function ensure_current()
    if busy then return false end
    local current = policy.allocate(hl.get_monitors({ all = true }), internal_output)
    if not same_owner(current) then topology_dirty = true end
    if pending or topology_dirty then
        if timer then timer:set_enabled(false) end
        pending = false
        if not run_reconcile() then schedule(false); return false end
    end
    return not topology_dirty
end

local function activate(id, move)
    if not ensure_current() then return end
    local target = owner[id]
    if not target then return end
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

-- Return to the last occupied workspace when the active one loses its last
-- window, but never jump to another monitor. Selecting an empty workspace
-- intentionally is still possible. Defer until window destruction settles.
local auto_return_on_close = true
hl.on("window.destroy", function()
    if not auto_return_on_close or busy then return end
    local active = hl.get_active_workspace()
    if not active or not policy.managed(active.id) or not occupied[active.id] then
        return
    end
    close_candidate = { id = active.id, monitor = monitor_name(active) }
    local function on_close()
        local candidate = close_candidate
        close_candidate = nil
        local current = hl.get_active_workspace()
        refresh_occupancy()
        if busy or pending or not candidate or not current
            or current.id ~= candidate.id or not current.is_empty
            or monitor_name(current) ~= candidate.monitor then return end
        local local_range = ranges[candidate.monitor]
        local replacement = policy.replacement(local_range, hl.get_workspaces(), history)
        if replacement and replacement ~= current.id and occupied[replacement] then
            activate(replacement, false)
        end
    end
    if close_timer then
        close_timer:set_enabled(false)
        close_timer:set_timeout(50)
        close_timer:set_enabled(true)
    else
        close_timer = hl.timer(on_close, { timeout = 50, type = "oneshot" })
    end
end)

-- Covers live config reload even if no monitor event fires. A fresh boot
-- with no available outputs is handled by the subsequent monitor/start events.
refresh_occupancy()
remember()
schedule(true)

-- Native workspace gestures and application assignment rules are retained.
-- No special workspace is created.
