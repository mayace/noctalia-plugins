local launchpad = require("./launchpad.luau")
local overview = {}

-- Switch content without replacing the workspace query or the app selection.
local function switcher(v)
    local function tab(label, apps)
        local active = apps == (v.windowMatches == nil)
        return ui.button({
            key = "overview:" .. label, text = label, controlSize = "sm",
            variant = active and "primary" or "ghost", enabled = apps or #v.allWindows > 0,
            onClick = function()
                v.controls.overviewApps = apps
                v.controls.dockGroup = nil
                v.refocus()
                v.render()
            end,
        })
    end
    return ui.row({ gap = 6, justify = "center", align = "center" }, {
        tab("Windows", false), tab("Apps", true),
    })
end

-- Window IDs, not app IDs, distinguish multiple windows of the same application.
-- The grid supplies a shared image height to keep titles aligned within each row.
local function tile(v, windows, card, width, imageHeight, active)
    local app = v.byId[card.app]
    local title = card.title or (app and app.name) or card.fallback
    local path = windows.snapshot(card.id)
    local imageWidth = width - 16
    return ui.column({
        key = "window:" .. card.id, width = width, padding = 8, gap = 6,
        radius = v.dashboardStyle.radius or 14, fill = active and "primary/0.18" or "surface/0.60",
        border = active and "primary" or "on_surface/0.15", borderWidth = 1,
        tooltip = title .. " · " .. card.location,
        onClick = function() windows.focus(card.id) end,
    }, {
        ui.row({ width = imageWidth, height = imageHeight, align = "center", justify = "center",
            radius = v.dashboardStyle.radius or 9, fill = v.dashboardStyle.segment }, {
            path and ui.image({ path = path, width = imageWidth, height = imageHeight, fit = "contain" })
                or v.appIcon(app, "on_surface", 64),
        }),
        ui.row({ gap = 8, align = "center" }, {
            v.appIcon(app, "on_surface", 26),
            ui.column({ gap = 2 }, {
                ui.label({ text = title, maxLines = 1, maxWidth = imageWidth - 36, color = "on_surface" }),
                ui.label({ text = card.location, maxLines = 1, maxWidth = imageWidth - 36,
                    fontSize = 12, color = "on_surface_variant" }),
            }),
        }),
    })
end

-- Reserve the scroll inset and center an incomplete final row, including a lone window.
local function grid(v, windows, width)
    local cards = v.windowMatches
    local gap = 12
    local available = width - 8 + gap
    local columns = math.max(1, math.floor(available / (340 + gap)))
    local tileWidth = math.min(440, math.floor(available / columns) - gap)
    local imageHeight = math.floor((tileWidth - 16) / 2)
    if #cards > columns then
        -- Leave room for the header, tabs, dock and two rows of titles on short outputs.
        local twoRows = math.floor((v.dashboardHeight - 440) / 2)
        imageHeight = math.min(imageHeight, math.max(80, twoRows))
    end
    local rows, cells = {}, {}
    for index, card in ipairs(cards) do
        table.insert(cells, tile(v, windows, card, tileWidth, imageHeight, index == v.windowIndex))
        if #cells == columns or index == #cards then
            table.insert(rows, ui.row({ gap = gap, justify = "center" }, cells))
            cells = {}
        end
    end
    if #cards == 0 then
        table.insert(rows, ui.label({ text = "No matching windows", color = "on_surface_variant" }))
    end
    local selected = cards[v.windowIndex]
    return ui.scroll({ key = "overview-windows", flexGrow = 1, gap = gap,
        revealKey = selected and ("window:" .. selected.id) }, rows)
end

-- Reuse Launchpad's search, app grid, dock and footer in both views.
function overview.panel(v, windows)
    return launchpad.panel(v, windows, switcher(v), grid)
end

return overview
