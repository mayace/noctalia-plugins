local navigation = require("./navigation.luau")
local renderIcon = require("./icon.luau")

-- Keep the capsule one control wide on side bars, even for two-digit positions.
local function render(model)
    barWidget.setVisible(model ~= nil)
    if not model then return end
    local vertical = barWidget.isVertical()
    local accent = noctalia.getConfig("accent")
    local items = {}
    if noctalia.getConfig("show_bar_icon") then
        table.insert(items, renderIcon(model.apps[model.selected], 16, accent))
    end
    table.insert(items, ui.label({ text = tostring(model.current), color = accent, fontWeight = "bold" }))
    if vertical then
        table.insert(items, ui.box({ width = 12, height = 1, fill = "on_surface/0.45" }))
    else
        table.insert(items, ui.label({ text = "/", color = "on_surface_variant" }))
    end
    table.insert(items, ui.label({ text = tostring(model.count), color = "on_surface" }))
    local container = vertical and ui.column or ui.row
    barWidget.render(container({ align = "center", gap = vertical and 2 or 4 }, items))
end

onClick = navigation.open
onScroll = navigation.scroll

-- Do not continue an accumulated wheel gesture after leaving this placement.
function onHover(inside)
    if not inside then navigation.cancel() end
end

navigation.watch(barWidget.outputName(), render)
