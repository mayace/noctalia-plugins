local apps = require("./apps.luau")
local toolbar = require("./toolbar.luau")

local launchpad = { rowHeight = apps.largeHeight + apps.rowGap }
local PAD = 24
local dockPage = 1

-- Match the large tile width and leave space for the scroll inset.
function launchpad.gridColumns(width)
    local available = width - 2 * PAD - 8
    return math.max(1, math.floor((available + apps.largeGap) / (apps.largeWidth + apps.largeGap)))
end

-- Equal side slots keep search centered as sort buttons appear and disappear.
local function header(v)
    local wide = v.controls.choosingLayout or v.controls.confirming
    local side = math.max(180, math.floor((v.dashboardWidth - 2 * PAD - 440) / 2))
    local sort = {}
    if noctalia.getConfig("show_all") and not wide then apps.addSortButtons(v, sort) end
    return ui.row({ align = "center", gap = 12 }, {
        ui.row({ width = wide and 0 or side, align = "center", gap = 4 }, sort),
        v.searchInput(),
        ui.row({ width = wide and 440 or side, align = "center", justify = "end" }, { toolbar.header(v) }),
    })
end

-- Page long pin lists instead of wrapping the dock or shrinking its icons.
local function dock(v)
    local width = v.dashboardWidth - 2 * PAD - 24
    local capacity = math.floor(width / 56)
    if #v.pins > capacity then capacity = math.floor((width - 96) / 56) end
    local pages = math.ceil(#v.pins / capacity)
    dockPage = math.min(dockPage, pages)
    local items = {}
    local function arrow(delta, glyph, tooltip)
        table.insert(items, ui.button({
            glyph = glyph, tooltip = tooltip, variant = "ghost", controlSize = "sm",
            onClick = function()
                dockPage = (dockPage - 1 + delta) % pages + 1
                v.render()
            end,
        }))
    end
    if pages > 1 then arrow(-1, "chevron-left", "Previous pins") end
    local first = (dockPage - 1) * capacity + 1
    for index = first, math.min(#v.pins, first + capacity - 1) do
        local app = v.pins[index]
        table.insert(items, ui.row({
            key = "dock:" .. app.id, width = 50, height = 50, justify = "center", align = "center",
            tooltip = app.name, onClick = function() v.launch(app) end,
            onRightClick = function()
                v.refocus()
                v.togglePin(app)
            end,
        }, { v.appIcon(app, "on_surface", 42) }))
    end
    if pages > 1 then arrow(1, "chevron-right", "Next pins") end
    return ui.row({ justify = "center", align = "center" }, {
        ui.row({ key = "dock", paddingH = 12, paddingV = 6, gap = 6, align = "center",
            fill = v.dashboardStyle.toolbar, radius = v.dashboardStyle.radius or 22,
            border = v.dashboardStyle.border, borderWidth = 1 }, items),
    })
end

-- Keep pins available while search filters the grid, including with All apps hidden.
function launchpad.panel(v)
    local content = { header(v) }
    local pinned = #v.pins > 0 and dock(v)
    table.insert(content, apps.grid(v, launchpad.gridColumns(v.dashboardWidth)))
    if pinned then table.insert(content, pinned) end
    table.insert(content, ui.row({ justify = "center" }, {
        ui.label({
            text = v.failure or "↑ ↓ Select   ·   Enter Open   ·   Ctrl+Shift+P Pin   ·   Esc Clear",
            color = v.failure and "error" or "on_surface_variant", fontSize = 12, maxLines = 1,
        }),
    }))
    return ui.column({
        width = v.dashboardWidth, height = v.dashboardHeight, padding = PAD, gap = 16,
        fill = v.background, radius = v.profile.maximized and 0 or v.dashboardStyle.radius or 20,
    }, content)
end

return launchpad
