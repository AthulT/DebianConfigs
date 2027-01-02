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
