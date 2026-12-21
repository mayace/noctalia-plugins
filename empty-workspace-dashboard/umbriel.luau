local adapter = {}

-- The Deck session may still put the stock CLI first on PATH.
local deck = "/opt/umbriel-deck/bin/umbriel"
local cli = noctalia.commandExists(deck) and deck or "umbriel"

-- Focus by ID using the same CLI that was probed for moves.
function adapter.focusCommand(id)
    return { cli, "msg", "window-focus", id }
end

-- Never let a missing card ID default to closing the focused window.
function adapter.closeCommand(id)
    if not id or id == "" then return nil end
    return { cli, "msg", "window-close", tostring(id) }
end

-- Report whether cross-workspace swaps are supported alongside the original pair action.
function adapter.checkSwaps(enable)
    noctalia.runAsync({ cli, "complete", "--", "msg", "window-swap" }, function(result)
        if result.exitCode ~= 0 then return end
        local actions = "\n" .. result.stdout
        if actions:find("\nwindow-swap\t", 1, true) then
            enable(actions:find("\nwindow-swap-across\t", 1, true) ~= nil)
        end
    end)
end

-- The scope selects an explicit action so a late workspace change cannot change the operation.
function adapter.swapCommand(source, target, scope)
    return { cli, "msg", scope == "across" and "window-swap-across" or "window-swap", source, target }
end

local moveAction = "window-move-to-workspace-silent"

-- Probe the installed CLI without sending a move to the compositor.
function adapter.checkMoves(enable)
    noctalia.runAsync({ cli, "complete", "--", "msg", moveAction, "--window" }, function(result)
        if result.exitCode == 0 and result.stdout:match("^%-%-window%s") then enable() end
    end)
end

-- Umbriel uses the active workspace's output-local, one-based index.
function adapter.moveCommand(id, target)
    return { cli, "msg", moveAction, "--index", tostring(target.index),
        "--output", target.output, "--window", id }
end

-- Check the resolved rule on our actual surfaces, not the installed CLI version.
function adapter.canKeepAlive(layers)
    local found = false
    for _, surface in ipairs(layers or {}) do
        if surface.mapped and surface.namespace == "noctalia-plugin:cesar/empty-workspace-dashboard:dashboard" then
            if surface.focus_on_enable ~= true then return false end
            found = true
        end
    end
    return found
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
