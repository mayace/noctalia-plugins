-- Each layer or bar instance owns its wheel queue. Only the service subscribes to Umbriel.
local deck = "/opt/umbriel-deck/bin/umbriel"
local cli = noctalia.commandExists(deck) and deck or "umbriel"
local navigation = {}
local model, pending

function navigation.cancel()
    pending = nil
end

function navigation.open()
    if not model then return end
    pending = nil
    noctalia.runAsync({ cli, "msg", "overview-open", model.mode })
end

-- IPC snapshots are paced. Wait for each confirmed step before looking up another neighbor.
local function advance(goal)
    if goal == model.current then return end
    local direction = goal < model.current and -1 or 1
    local id = model.next
    if direction < 0 then id = model.previous end
    if id and noctalia.runAsync({ cli, "msg", "window-focus", id }) then
        pending = { goal = goal, expected = model.current + direction, expires = noctalia.nowMs() + 500 }
    end
end

-- Both entry types receive whole wheel steps. Never wrap or leave the workspace.
function navigation.scroll(axis, steps)
    if not model or axis ~= "vertical" or steps == 0 then return end
    if pending and noctalia.nowMs() > pending.expires then pending = nil end
    local goal = math.clamp((pending and pending.goal or model.current) + steps, 1, model.count)
    if pending then pending.goal = goal else advance(goal) end
end

-- Ignore snapshots for other connectors, including during a focused-output handoff.
function navigation.watch(output, render)
    local function show(value)
        local previous = model
        model = value and value.output == output and value.current and value or nil
        local request = pending
        pending = nil
        if request and model and previous.workspace == model.workspace and previous.mode == model.mode
            and previous.count == model.count and noctalia.nowMs() <= request.expires then
            if model.current == request.expected then
                advance(request.goal)
            elseif model.current == previous.current and previous.next == model.next and previous.previous == model.previous then
                -- An icon-only refresh does not acknowledge or cancel a wheel step.
                pending = request
            end
        end
        render(model)
    end
    noctalia.state.watch("position", show)
    show(noctalia.state.get("position"))
end

return navigation
