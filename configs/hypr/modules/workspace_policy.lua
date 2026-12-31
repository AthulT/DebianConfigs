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
