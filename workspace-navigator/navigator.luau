local navigation = require("./navigation.luau")
local output = layer.outputName()
local model, hovered = nil, false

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
        navigation.cancel()
        noctalia.layer.hide("count")
    end
    render()
end

-- Dismiss the hover label before the compositor opens its selector.
function openSelector()
    if not model then return end
    noctalia.layer.hide("count")
    navigation.open()
end

onScroll = navigation.scroll
navigation.watch(output, function(value)
    model = value
    if not model then hovered = false end
    render()
end)
