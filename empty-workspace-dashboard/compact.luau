local apps = require("./apps.luau")
local toolbar = require("./toolbar.luau")

local function resultRow(v, item, active)
    local app = item.app
    local color = active and "on_primary" or "on_surface"
    local content = {
        v.appIcon(app, color),
        ui.label({ text = app.name, color = color, maxLines = 1, maxWidth = item.detail and 230 or 300 }),
    }
    if item.detail then
        table.insert(content, ui.spacer({ flexGrow = 1 }))
        table.insert(content, ui.label({ text = item.detail, color = color, fontSize = 12 }))
    end
    return ui.row({ key = item.key, align = "center", gap = 6 }, {
        ui.row({
            height = 44, flexGrow = 1, paddingH = 10, align = "center", gap = 10, radius = 10,
            fill = active and "primary" or "surface/0",
            onClick = function() v.launch(app) end,
        }, content),
        apps.pinButton(v, app, 40),
    })
end

-- Compose the single scrolling list with its own search field and shortcut hint.
return function(v)
    local rows = {}
    for index = 1, math.min(v.resultLimit, #v.matches) do
        local item = v.matches[index]
        if item.heading then
            table.insert(rows, ui.label({ key = item.heading, text = item.heading, color = "primary", fontSize = 13 }))
        end
        table.insert(rows, resultRow(v, item, index == v.selected))
    end
    return ui.column({ width = 490, height = 500, padding = 22, gap = 12, fill = v.background, radius = 20 }, {
        toolbar.header(v),
        ui.column({ key = "list", flexGrow = 1, gap = 12 }, { v.searchInput(), apps.results(v, rows) }),
        ui.label({
            text = v.failure or "↑ ↓ or Ctrl+P/N select · Enter opens · Ctrl+Shift+P pin · Esc clears",
            color = v.failure and "error" or "on_surface_variant", fontSize = 13, maxLines = 1, maxWidth = 446,
        }),
    })
end
