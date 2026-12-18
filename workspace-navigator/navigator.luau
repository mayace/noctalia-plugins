local deck = "/opt/umbriel-deck/bin/umbriel"
local cli = noctalia.commandExists(deck) and deck or "umbriel"
local output = layer.outputName()
local model, hovered, pending = nil, false, nil

-- Keep a fixed input footprint. Large strips use a proportional thumb instead of shrinking the dots.
local function render()
    if not model then
        layer.render(ui.spacer({ flexGrow = 1 }))
        return
    end
    local items = {}
    local dots = model.count <= 10 and noctalia.getConfig("marker_style") ~= "track"
    local accent = noctalia.getConfig("accent")
    if dots then
        for i = 1, model.count do
            local selected = i == model.current
            table.insert(items, ui.box({
                width = selected and 16 or 5, height = hovered and 6 or 4, radius = 3,
                fill = selected and accent or "on_surface/0.45",
            }))
        end
    else
        local offset = math.floor(88 * (model.current - 1) / (model.count - 1))
        if offset > 0 then table.insert(items, ui.spacer({ width = offset })) end
        table.insert(items, ui.box({ width = 16, height = 4, radius = 2, fill = accent }))
        if offset < 88 then table.insert(items, ui.spacer({ width = 88 - offset })) end
    end
    layer.render(ui.row({
        key = "handle", width = 112, height = 8, align = "center", justify = "center",
        gap = dots and 4 or 0, radius = 4, fill = hovered and "surface" or "surface/0.88",
        onClick = "openSelector", onHover = "onHandleHover",
    }, items))
end

function onHandleHover(state)
    hovered = state == "true" and model ~= nil
    if hovered then
        noctalia.layer.configure("count", { output = output })
        noctalia.layer.show("count")
    else
        pending = nil
        noctalia.layer.hide("count")
    end
    render()
end

function openSelector()
    if not model then return end
    pending = nil
    noctalia.layer.hide("count")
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

-- Custom Noctalia delivers unhandled wheel steps. Older hosts still offer hover and click.
function onScroll(axis, steps)
    if not model or axis ~= "vertical" or steps == 0 then return end
    if pending and noctalia.nowMs() > pending.expires then pending = nil end
    local goal = math.clamp((pending and pending.goal or model.current) + steps, 1, model.count)
    if pending then pending.goal = goal else advance(goal) end
end

local function show(value)
    local previous = model
    model = value and value.output == output and value.current and value or nil
    if not model then hovered = false end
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
    render()
end

noctalia.state.watch("position", show)
show(noctalia.state.get("position"))
