local adapter = {}

function adapter.focusCommand(id)
    return { "umbriel", "msg", "window-focus", id }
end

local moveAction = "window-move-to-workspace-silent"

-- Probe the installed CLI without sending a move to the compositor.
function adapter.checkMoves(enable)
    noctalia.runAsync({ "umbriel", "complete", "--", "msg", moveAction, "--window" }, function(result)
        if result.exitCode == 0 and result.stdout:match("^%-%-window%s") then enable() end
    end)
end

-- Umbriel uses the active workspace's output-local, one-based index.
function adapter.moveCommand(id, target)
    return { "umbriel", "msg", moveAction, "--index", tostring(target.index),
        "--output", target.output, "--window", id }
end

function adapter.subscribe(update)
    local state = {}
    local events = { "workspaces", "windows", "layers", "outputs" }
    noctalia.compositor.subscribe({ events = events }, function(event, data)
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
