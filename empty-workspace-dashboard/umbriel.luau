local adapter = { previews = true, passive = true }

function adapter.focusCommand(id)
    return { "umbriel", "msg", "window-focus", id }
end

function adapter.subscribe(update)
    local state = {}
    local events = { "workspaces", "windows", "layers", "outputs" }
    return noctalia.compositor.subscribe({ events = events }, function(event, data)
        if event == "reset" then
            state = { areas = {} }
        elseif event == "outputs" then
            -- Umbriel already removes exclusive zones from these logical bounds.
            state.areas = {}
            for _, output in ipairs(data) do state.areas[output.name] = output.usable_area end
        elseif event == "workspaces" or event == "windows" or event == "layers" then
            state[event] = data
        else
            return
        end
        update(state, event)
    end)
end

return adapter
