--------------------------------------------------
-- WORKSPACE MANAGEMENT
--------------------------------------------------

local mainMod = require("modules.programs").mainMod

--------------------------------------------------
-- Workspace mapping
--------------------------------------------------

--  1 :  Terminal
--  2 :   തീക്കുറു
--  3 :   നമ്മളിടം
--  4 :  സിനിമ പിടിത്തം
--  5 :  ഇരുട്ടറ
--  6 :  ഫയലുകൾ
--  7 : 7
--  8 :   പണി
--  9 : 9
-- 10 : 10

-- Workspace names and icons are rendered by Waybar.
-- Numerical IDs are used internally by Hyprland.

--------------------------------------------------
-- Numerical workspace navigation
--------------------------------------------------

for i = 1, 10 do
    local key = i % 10

    -- Switch to workspace
    hl.bind(
        mainMod .. " + " .. key,
        hl.dsp.focus({ workspace = i })
    )

    -- Move window and follow it
    hl.bind(
        mainMod .. " + SHIFT + " .. key,
        hl.dsp.window.move({
            workspace = i,
            follow = true,
        })
    )

    -- Alternative: move silently without following
    -- Replace follow = true with follow = false.
end

--------------------------------------------------
-- Cycle through existing workspaces
--------------------------------------------------

hl.bind(
    mainMod .. " + N",
    hl.dsp.focus({ workspace = "e+1" })
)

hl.bind(
    mainMod .. " + P",
    hl.dsp.focus({ workspace = "e-1" })
)

--------------------------------------------------
-- Move window to next existing workspace
--------------------------------------------------

hl.bind(
    mainMod .. " + SHIFT + N",
    hl.dsp.window.move({
        workspace = "e+1",
        follow = true,
    })
)

--------------------------------------------------
-- Mouse wheel workspace navigation
--------------------------------------------------

hl.bind(
    mainMod .. " + mouse_down",
    hl.dsp.focus({ workspace = "e+1" })
)

hl.bind(
    mainMod .. " + mouse_up",
    hl.dsp.focus({ workspace = "e-1" })
)

--------------------------------------------------
-- Special workspaces
--------------------------------------------------

-- Scratchpad intentionally disabled.


--------------------------------------------------
-- RETURN TO LAST OCCUPIED WORKSPACE ON CLOSE
--------------------------------------------------

local auto_return_on_close = true
local workspace_history = {}
local occupied = {}

--------------------------------------------------
-- Track workspace history
--------------------------------------------------

local function remember_workspace(ws)
    if not ws or ws.id < 1 then
        return
    end

    for i = #workspace_history, 1, -1 do
        if workspace_history[i] == ws.id then
            table.remove(workspace_history, i)
        end
    end

    table.insert(workspace_history, 1, ws.id)
    occupied[ws.id] = not ws.is_empty
end

--------------------------------------------------
-- Initialize workspace occupancy
--------------------------------------------------

for _, ws in ipairs(hl.get_workspaces()) do
    occupied[ws.id] = not ws.is_empty
end

remember_workspace(hl.get_active_workspace())

--------------------------------------------------
-- Track workspace changes
--------------------------------------------------

hl.on("workspace.active", function(ws)
    remember_workspace(ws)
end)

--------------------------------------------------
-- Track newly opened windows
--------------------------------------------------

hl.on("window.open", function()
    local ws = hl.get_active_workspace()

    if ws then
        occupied[ws.id] = not ws.is_empty
    end
end)

--------------------------------------------------
-- Return when the active workspace becomes empty
--------------------------------------------------

hl.on("window.destroy", function()

    if not auto_return_on_close then
        return
    end

    local active = hl.get_active_workspace()

    if not active or active.id < 1 then
        return
    end

    local id = active.id
    local was_occupied = occupied[id]
    local is_empty = active.is_empty

    occupied[id] = not is_empty

    -- Only act on an occupied-to-empty transition.
    if not was_occupied or not is_empty then
        return
    end

    local workspaces = hl.get_workspaces()
    local available = {}

    for _, ws in ipairs(workspaces) do
        if ws.id > 0 and not ws.is_empty then
            available[ws.id] = true
        end
    end

    -- Prefer the most recently visited workspace.
    for _, previous_id in ipairs(workspace_history) do
        if previous_id ~= id and available[previous_id] then
            hl.dispatch(
                hl.dsp.focus({ workspace = previous_id })
            )
            return
        end
    end

    -- Fallback to an occupied workspace.
    for _, ws in ipairs(workspaces) do
        if available[ws.id] and ws.id ~= id then
            hl.dispatch(
                hl.dsp.focus({ workspace = ws.id })
            )
            return
        end
    end
end)
