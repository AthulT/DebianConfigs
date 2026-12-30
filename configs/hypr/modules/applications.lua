--------------------------------------------------
-- AUTOMATIC APPLICATION ASSIGNMENT
--------------------------------------------------

-- true  : Switch to the application's workspace.
-- false : Open application in the background.

local follow_workspace = true

-- Alternative:
-- local follow_workspace = false

--------------------------------------------------
-- Application-to-workspace mapping
--------------------------------------------------

local assignments = {

    -- Workspace 1:  Terminal
    {
        name = "terminals",
        class = "^(kitty|cool-retro-term|Gnome-terminal|gnome-terminal|org[.]gnome[.]Terminal)$",
        workspace = 1,
    },

    -- Workspace 2:  തീക്കുറുക്കൻ
    {
        name = "firefox",
        class = "^(firefox-esr|firefox)$",
        workspace = 2,
    },

    -- Workspace 3:  നമ്മളിടം
    {
        name = "chromium",
        class = "^(Chromium|chromium|chromium-browser|org[.]chromium[.]Chromium)$",
        workspace = 3,
    },

    -- Workspace 4:  സിനിമ പിടിത്തം
    {
        name = "kdenlive",
        class = "^(kdenlive|Kdenlive|org[.]kde[.]kdenlive)$",
        workspace = 4,
    },

    -- Workspace 5:  ഇരുട്ടറ
    {
        name = "tor-browser",
        class = "^(Tor Browser|tor-browser|torbrowser|org[.]torproject[.]torbrowser)$",
        workspace = 5,
    },

    -- Workspace 6:  ഫയലുകൾ
    {
        name = "nemo",
        class = "^(Nemo|nemo|org[.]nemo[.]Nemo)$",
        workspace = 6,
    },

    -- Workspace 7: Unassigned

    -- Workspace 8:  പണി
    {
        name = "vscode",
        class = "^(Code|code|code-oss|VSCodium|codium)$",
        workspace = 8,
    },

    {
        name = "octave",
        class = "^(octave-gui|octave|org[.]octave[.]Octave)$",
        workspace = 8,
    },

    {
        name = "matlab",
        class = "^(MATLAB.*|Matlab.*|matlab.*)$",
        workspace = 8,
    },

    -- Workspace 9: Unassigned
    -- Workspace 10: Unassigned
}

--------------------------------------------------
-- Register application assignment rules
--------------------------------------------------

for _, app in ipairs(assignments) do

    local target = tostring(app.workspace)

    if not follow_workspace then
        target = target .. " silent"
    end

    hl.window_rule({
        name = "assign-" .. app.name,
        match = {
            initial_class = app.class,
        },
        workspace = target,
    })

end
