local adapter = { previews = false, passive = false }

function adapter.focusCommand(id)
    return { "niri", "msg", "action", "focus-window", "--id", tostring(id) }
end

local function windowInfo(window)
    return {
        id = tostring(window.id), workspace = window.workspace_id and tostring(window.workspace_id),
        title = window.title or "", app_id = window.app_id or "",
    }
end

-- Niri sends independent workspace and window snapshots, then deltas by ID.
-- Keep window order stable for the keyboard selection when titles change.
function adapter.subscribe(update)
    local spaces, windows
    local byId = {}
    local function publish(event)
        if not spaces or not windows then return end
        for _, ws in ipairs(spaces) do ws.window_count = 0 end
        for _, window in ipairs(windows) do
            local ws = byId[window.workspace]
            if ws then ws.window_count = ws.window_count + 1 end
        end
        for _, ws in ipairs(spaces) do
            -- The active-window change can precede the corresponding window event.
            ws.occupied = ws.hasActiveWindow or ws.window_count > 0
        end
        -- No layer snapshots in Niri's stream; editor detection is unavailable.
        update({ workspaces = spaces, windows = windows, layers = {} }, event)
    end

    return noctalia.compositor.subscribe({}, function(event, data)
        if event == "reset" then
            spaces, windows, byId = nil, nil, {}
            update({ areas = {} }, "reset")
        elseif event == "WorkspacesChanged" then
            spaces, byId = {}, {}
            for _, item in ipairs(data.workspaces) do
                local ws = {
                    id = tostring(item.id), index = item.idx, name = item.name or "", output = item.output,
                    active = item.is_active, focused = item.is_focused,
                    hasActiveWindow = item.active_window_id ~= nil,
                }
                table.insert(spaces, ws)
                byId[ws.id] = ws
            end
            -- Logical monitor bounds are an estimate, not a usable-area report.
            local areas = {}
            for _, output in ipairs(noctalia.outputs()) do
                areas[output.name] = { width = output.width, height = output.height }
            end
            update({ areas = areas }, "outputs")
            publish("workspaces")
        elseif event == "WorkspaceActivated" then
            local target = byId[tostring(data.id)]
            if not target then return end
            for _, ws in ipairs(spaces) do
                if ws.output == target.output then ws.active = ws == target end
                if data.focused then ws.focused = ws == target end
            end
            publish("workspaces")
        elseif event == "WorkspaceActiveWindowChanged" then
            local ws = byId[tostring(data.workspace_id)]
            if not ws then return end
            ws.hasActiveWindow = data.active_window_id ~= nil
            publish("workspaces")
        elseif event == "WindowsChanged" then
            windows = {}
            for _, window in ipairs(data.windows) do table.insert(windows, windowInfo(window)) end
            publish("windows")
        elseif windows and event == "WindowOpenedOrChanged" then
            local card = windowInfo(data.window)
            local index = #windows + 1
            for i, window in ipairs(windows) do
                if window.id == card.id then index = i; break end
            end
            windows[index] = card
            publish("windows")
        elseif windows and event == "WindowClosed" then
            for i, window in ipairs(windows) do
                if window.id == tostring(data.id) then
                    table.remove(windows, i)
                    publish("windows")
                    break
                end
            end
        end
    end)
end

return adapter
