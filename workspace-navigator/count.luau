-- This surface draws above windows, but never takes pointer or keyboard input.
local icons = {}

-- App IDs come from clients. Pass names, never arbitrary file paths, to the theme resolver.
local function appIcon(id, selected, accent)
    if icons[id] == nil then
        icons[id] = id ~= "" and not id:find("/", 1, true) and noctalia.appIconPath(id, 24) or false
    end
    local icon = icons[id] and ui.image({ path = icons[id], width = 20, height = 20, fit = "contain" })
        or ui.glyph({ name = "apps", size = 18, color = selected and accent or "on_surface_variant" })
    return ui.row({ width = 30, height = 30, radius = 9, align = "center", justify = "center",
        fill = selected and accent .. "/0.22" or nil, border = selected and accent or nil,
        borderWidth = selected and 1 or 0, opacity = selected and 1 or 0.75 }, { icon })
end

local function render(position)
    if not position or not position.current or position.output ~= layer.outputName() then
        layer.render(ui.spacer({ flexGrow = 1 }))
        return
    end
    local items = {}
    local showIcons = noctalia.getConfig("show_icons") and position.apps and #position.apps > 0
    if showIcons then
        local accent = noctalia.getConfig("accent")
        for i, id in ipairs(position.apps) do
            table.insert(items, appIcon(id, i == position.selected, accent))
        end
        table.insert(items, ui.box({ width = 1, height = 18, fill = "on_surface/0.25" }))
    end
    table.insert(items, ui.label({ text = string.format("%d / %d", position.current, position.count),
        fontSize = 13, color = "on_surface" }))
    layer.render(ui.row({ height = showIcons and 40 or 24, paddingH = 10, gap = 5, align = "center",
        justify = "center", fill = "surface/0.95", radius = 12 }, items))
end

noctalia.state.watch("position", render)
render(noctalia.state.get("position"))
