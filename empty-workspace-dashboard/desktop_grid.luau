-- Reusable Desktop controls and grid; the host supplies sizing and icon lookup.
local grid = {}
local orders = {
    { "name", "sort-ascending-letters" }, { "type", "file" },
    { "size", "sort-descending-numbers" }, { "modified", "history" },
}

-- Return header controls independently so layers can place them around search.
function grid.sortButtons(model, refocus)
    local buttons = {}
    for _, spec in ipairs(orders) do
        local order = spec[1]
        table.insert(buttons, ui.button({
            key = "desktop-sort:" .. order, glyph = spec[2], controlSize = "sm",
            tooltip = noctalia.tr("desktop.sort." .. order),
            variant = order == model.order and "primary" or "ghost",
            onClick = function()
                refocus()
                model.sort(order)
            end,
        }))
    end
    return buttons
end

function grid.folderButton(model, size)
    return ui.button({
        key = "desktop-folder", glyph = "folder", controlSize = "sm", variant = "ghost",
        width = size, height = size, tooltip = noctalia.tr("desktop.openFolder"),
        enabled = not model.status, onClick = function() model.open() end,
    })
end

-- A host can defer lookup (nil) to share its frame budget with other grids.
-- Cache misses (false) separately so the next themed candidate can be tried.
local paths = {}
local function icon(item, color, lookup)
    for _, name in ipairs(item.icons) do
        if paths[name] == nil then
            if lookup then
                paths[name] = lookup(name, 64)
            else
                paths[name] = noctalia.appIconPath(name, 64) or false
            end
        end
        if paths[name] == nil then break end
        if paths[name] then
            return ui.image({ path = paths[name], width = 60, height = 60, fit = "contain" })
        end
    end
    return ui.glyph({ name = item.folder and "folder" or "file", size = 60, color = color })
end

-- Options describe tile geometry, label mode and an optional budgeted icon lookup.
function grid.render(model, options)
    local rows, cells = {}, {}
    -- Keep the same scroll viewport mounted while the asynchronous listing loads.
    if #model.matches == 0 then
        local status = model.status or (model.query == "" and "empty" or "noMatches")
        table.insert(rows, ui.label({ text = noctalia.tr("desktop." .. status), color = "on_surface_variant" }))
    end
    local limit = math.min(#model.matches, model.limit)
    for index = 1, limit do
        local item = model.matches[index]
        local active = index == model.index
        local color = active and "on_primary" or "on_surface"
        local children = { icon(item, color, options.lookup) }
        if not options.iconsOnly then
            table.insert(children, ui.label({ text = item.name, color = color, maxLines = 1,
                fontSize = 13, maxWidth = options.width - 4 }))
        end
        table.insert(cells, ui.column({
            key = "desktop-item:" .. index, width = options.width, height = options.height,
            align = "center", justify = "center", gap = 8, radius = options.radius or 10,
            fill = active and "primary" or "surface/0", tooltip = item.name,
            onClick = function()
                if model.matches[index] == item then model.open(index) end
            end,
        }, children))
        if #cells == options.columns or index == limit then
            table.insert(rows, ui.row({ gap = options.gap, justify = "center" }, cells))
            cells = {}
        end
    end
    return ui.scroll({ key = "desktop-grid", flexGrow = 1, gap = 4, onScroll = model.scrolled,
        revealKey = model.matches[model.index] and ("desktop-item:" .. model.index) }, rows)
end

return grid
