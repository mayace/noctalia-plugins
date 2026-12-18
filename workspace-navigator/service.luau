if noctalia.compositor.name() ~= "umbriel" then return end
local position = require("./umbriel.luau")
local state, shown = {}, nil

-- An application can set its ID after mapping or switch tabs without moving columns.
local function sameApps(a, b)
    if #a ~= #b then return false end
    for i, id in ipairs(a) do
        if id ~= b[i] then return false end
    end
    return true
end

-- Geometry and animation updates do not require a new render or layer remap.
local function refresh()
    -- Unmapping a desktop layer can dismiss an open selector. Keep its surface, but remove its content and input.
    if state.overview and state.overview.open then
        if shown and not shown.suspended then
            shown.suspended = true
            noctalia.layer.hide("count")
            noctalia.layer.configure("navigator", { clickThrough = true })
            noctalia.state.set("position", {})
        end
        return
    end
    if shown and shown.suspended then
        noctalia.layer.configure("navigator", { clickThrough = false })
    end
    local model = position(state)
    if not model then
        if shown then
            noctalia.state.set("position", {})
            noctalia.layer.hide("count")
            noctalia.layer.hide("navigator")
            shown = nil
        end
        return
    end
    if shown and not shown.suspended and shown.workspace == model.workspace
        and shown.output == model.output and shown.mode == model.mode
        and shown.current == model.current and shown.count == model.count
        and shown.previous == model.previous and shown.next == model.next
        and sameApps(shown.apps, model.apps) then return end

    noctalia.state.set("position", model)
    if not shown or shown.output ~= model.output then
        if shown then noctalia.layer.hide("count") end
        noctalia.layer.configure("navigator", { output = model.output })
        noctalia.layer.show("navigator")
    end
    shown = model
end

-- Noctalia replaces the layer definitions on settings changes but keeps the service running.
function onConfigChanged()
    shown = nil
    refresh()
end

noctalia.compositor.subscribe({ events = { "windows", "workspaces", "overview" } }, function(event, data)
    if event == "reset" then state = {} else state[event] = data end
    refresh()
end)
