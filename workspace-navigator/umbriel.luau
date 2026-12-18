-- Project the latest IPC snapshots into one small layer model. Never use array order or screen coordinates.
local function position(state)
    if not state.overview or state.overview.open or not state.windows then return nil end
    local workspace
    for _, ws in ipairs(state.workspaces or {}) do
        if ws.focused and ws.active then workspace = ws; break end
    end
    if not workspace or not workspace.output or workspace.output == "" then return nil end
    if workspace.layout ~= "deck" and workspace.layout ~= "scrolling" then return nil end

    local focused, columns = nil, {}
    for _, window in ipairs(state.windows) do
        if window.workspace == workspace.id and window.output == workspace.output then
            if window.focused then focused = window end
            -- Target a real window ID, not a direction that can leave the output or enter another row.
            -- For stacked columns use the first shown row; off-screen Deck tiles are still navigable.
            local index = window.column
            if index and index >= 0 and not window.tab_hidden and window.id and window.id ~= "" then
                local previous = columns[index]
                if not previous or window.row < previous.row then columns[index] = window end
            end
        end
    end
    if not focused or focused.fullscreen or focused.floating then return nil end
    local index, count = focused.column, focused.column_count
    -- Older Umbriel builds have no column_count. Do not substitute the workspace's total window count.
    if not index or not count or count < 2 or index < 0 or index >= count then return nil end
    -- Keep the focused column near the center, sliding the seven-icon range at either end.
    -- Scrolling's active row can differ from the row we would enter from another column.
    local first = math.max(0, math.min(index - 3, count - 7))
    local apps = {}
    for column = first, math.min(first + 6, count - 1) do
        local window = column == index and focused or columns[column]
        apps[#apps + 1] = window and window.app_id or ""
    end
    return {
        output = workspace.output, workspace = workspace.id,
        apps = apps, selected = index - first + 1,
        mode = workspace.layout == "deck" and "deck" or "spread",
        current = index + 1, count = count,
        previous = columns[index - 1] and columns[index - 1].id,
        next = columns[index + 1] and columns[index + 1].id,
    }
end

return position
