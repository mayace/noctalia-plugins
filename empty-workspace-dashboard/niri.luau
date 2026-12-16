local adapter = {}

-- Niri lists layer namespaces but not exclusive zones. Match only mapped
-- Noctalia bars to their settings, in the same logical units as outputs().
local function layout(surfaces)
    local areas, layers = {}, {}
    for _, output in ipairs(noctalia.outputs()) do
        areas[output.name] = { width = output.width, height = output.height }
    end
    local bars = noctalia.getSetting("bar") or {}
    for _, surface in ipairs(surfaces) do
        local name = surface.namespace or ""
        if name == "noctalia-desktop-widgets-editor" then
            layers[1] = { namespace = name, mapped = true }
        end
        local area = areas[surface.output]
        local bar = bars[name:match("^noctalia%-bar%-(.+)$")]
        if area and bar then
            local override = {}
            for _, config in pairs(bar.monitor or {}) do
                if config.match == surface.output then override = config; break end
            end
            local reserve = override.reserve_space
            if reserve == nil then reserve = bar.reserve_space end
            if reserve then
                local edge = override.position or bar.position
                local axis = (edge == "left" or edge == "right") and "width" or "height"
                local size = (override.thickness or bar.thickness or 0)
                    + (override.margin_edge or bar.margin_edge or 0)
                    + math.max(0, override.margin_opposite_edge or bar.margin_opposite_edge or 0)
                area[axis] = math.max(0, area[axis] - size)
            end
        end
    end
    return areas, layers
end

local function sameAreas(previous, current)
    for name, area in pairs(current) do
        local old = previous[name]
        if not old or old.width ~= area.width or old.height ~= area.height then return false end
    end
    for name in pairs(previous) do if not current[name] then return false end end
    return true
end

function adapter.focusCommand(id)
    return { "niri", "msg", "action", "focus-window", "--id", tostring(id) }
end

-- Niri targets the monitor's active workspace, even for a same-monitor move.
function adapter.moveCommand(id, output)
    return { "niri", "msg", "action", "move-window-to-monitor", "--id", tostring(id), output }
end

-- Include empty outputs, which have no cards of their own.
function adapter.moveTargets(workspaces)
    local targets = {}
    for _, ws in ipairs(workspaces) do
        if ws.active and ws.output and ws.output ~= "" then
            table.insert(targets, { output = ws.output, workspace = ws.id, focused = ws.focused })
        end
    end
    table.sort(targets, function(a, b)
        if a.focused ~= b.focused then return a.focused end
        return a.output < b.output
    end)
    return targets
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
    local spaces, windows, layers, pending
    local byId, areas = {}, {}
    local watching = false

    -- The event stream omits layer changes and output resizes. Check once per
    -- service tick only while an empty workspace could display a dashboard.
    local function poll()
        if not watching or pending then return end
        local request = {}
        pending = request
        local function finish(result)
            if pending ~= request then return end
            pending = nil
            local surfaces = result and result.exitCode == 0 and not result.stdoutTruncated
                and noctalia.json.decode(result.stdout)
            if type(surfaces) ~= "table" and layers then return end
            local bounds, current = layout(surfaces or {})
            if not sameAreas(areas, bounds) then
                areas = bounds
                update({ areas = areas }, "outputs")
            end
            if not layers or #layers ~= #current then
                layers = current
                update({ workspaces = spaces, windows = windows, layers = layers }, "layers")
            end
        end
        if not noctalia.runAsync({ "niri", "msg", "-j", "layers" }, finish) then finish(nil) end
    end

    local function publish(event)
        if not spaces or not windows then return end
        for _, ws in ipairs(spaces) do ws.window_count = 0 end
        for _, window in ipairs(windows) do
            local ws = byId[window.workspace]
            if ws then ws.window_count = ws.window_count + 1 end
        end
        watching = false
        local multi = noctalia.getConfig("visibility") ~= "focused"
        for _, ws in ipairs(spaces) do
            -- The active-window change can precede the corresponding window event.
            ws.occupied = ws.hasActiveWindow or ws.window_count > 0
            if ws.active and ws.output and not ws.occupied and (ws.focused or multi) then watching = true end
        end
        if not watching then layers, pending = nil, nil end
        update({ workspaces = spaces, windows = windows, layers = layers }, event)
        if not layers then poll() end
    end

    noctalia.compositor.subscribe({}, function(event, data)
        if event == "reset" then
            spaces, windows, layers, pending = nil, nil, nil, nil
            byId, areas, watching = {}, {}, false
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
    return poll, function() publish("workspaces") end
end

return adapter
