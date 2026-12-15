-- Return the interactive workspace and the connectors that need a passive view.
return function(workspaces, windows, layers, mode)
    local active, passive = nil, {}
    if not workspaces or not windows or not layers then return nil, passive end
    for _, surface in ipairs(layers) do
        if surface.namespace == "noctalia-desktop-widgets-editor" and surface.mapped then
            return nil, passive
        end
    end

    -- Pinned and scratchpad windows may be visible without counting as members.
    local blocked = {}
    for _, window in ipairs(windows) do
        if window.visible and window.output then blocked[window.output] = true end
    end
    for _, ws in ipairs(workspaces) do
        if ws.active and ws.output and ws.output ~= "" and not blocked[ws.output]
            and ws.occupied == false and ws.window_count == 0 then
            if ws.focused then
                active = ws
            elseif mode == "always" or mode == "dim" then
                passive[ws.output] = ws.id
            end
        end
    end
    return active, passive
end
