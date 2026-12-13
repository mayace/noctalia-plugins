if noctalia.compositor.name() ~= "umbriel" then
    return
end

-- The layer is recreated on each workspace change; keep one catalog per service run.
local function catalogError(reason)
    noctalia.log("Application catalog failed: " .. reason)
    noctalia.state.set("catalog", { failed = true })
end

local started = noctalia.runAsync({ "/usr/bin/python3", noctalia.pluginDir() .. "/apps.py", "list" }, function(result)
    if result.exitCode ~= 0 or result.timedOut or result.stdoutTruncated then
        catalogError(result.stderr ~= "" and result.stderr or "incomplete helper output")
        return
    end
    local apps, err = noctalia.json.decode(result.stdout)
    if type(apps) ~= "table" then
        catalogError(err or "invalid catalog")
        return
    end
    noctalia.state.set("catalog", { apps = apps })
end)
if not started then catalogError("could not start apps.py") end

local workspaces, windows, layers
local shown

local function target()
    if not workspaces or not windows or not layers then return nil end

    -- Both surfaces use the bottom layer. Yield even when the editor lacks focus.
    for _, surface in ipairs(layers) do
        if surface.namespace == "noctalia-desktop-widgets-editor" and surface.mapped then
            return nil
        end
    end

    for _, ws in ipairs(workspaces) do
        if ws.active and ws.focused and ws.output and ws.output ~= ""
            and ws.occupied == false and ws.window_count == 0 then
            -- Pinned and scratchpad windows can be visible without counting as members.
            for _, window in ipairs(windows) do
                if window.output == ws.output and window.visible then return nil end
            end
            return ws
        end
    end
    return nil
end

local function reconcile()
    local nextWorkspace = target()
    if shown and nextWorkspace and shown.id == nextWorkspace.id
        and shown.output == nextWorkspace.output then return end

    -- Recreate the input on workspace changes, not on unrelated snapshots.
    if shown then noctalia.layer.hide("dashboard") end
    shown = nextWorkspace
    if shown then
        noctalia.layer.configure("dashboard", { output = shown.output })
        noctalia.layer.show("dashboard")
    end
end

noctalia.compositor.subscribe({ events = { "workspaces", "windows", "layers" } }, function(event, data)
    if event == "reset" then
        workspaces, windows, layers = nil, nil, nil
    elseif event == "workspaces" then
        workspaces = data
    elseif event == "windows" then
        windows = data
    elseif event == "layers" then
        layers = data
    else
        return
    end
    reconcile()
end)
