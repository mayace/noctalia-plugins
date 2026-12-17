local apps = require("./apps.luau")
local toolbar = require("./toolbar.luau")

local launchpad = { rowHeight = apps.largeHeight + apps.rowGap }
local PAD = 24
local dock = require("./dock.luau")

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

-- Pass the controller's window handlers to the dock; search only filters the grid.
function launchpad.panel(v, windows)
    local content = { header(v) }
    local strip = dock.panel(v, windows, v.dashboardWidth - 2 * PAD)
    table.insert(content, apps.grid(v, launchpad.gridColumns(v.dashboardWidth)))
    if strip then table.insert(content, strip) end
    local hint = "↑ ↓ Select   ·   Enter Open   ·   Ctrl+Shift+P Pin   ·   Esc Clear"
    if v.controls.dockGroup then
        hint = "Right-click the icon or choose Cancel to close"
    end
    table.insert(content, ui.row({ justify = "center" }, {
        ui.label({
            text = v.failure or hint,
            color = v.failure and "error" or "on_surface_variant", fontSize = 12, maxLines = 1,
        }),
    }))
    return ui.column({
        width = v.dashboardWidth, height = v.dashboardHeight, padding = PAD, gap = 16,
        fill = v.background, radius = v.profile.maximized and 0 or v.dashboardStyle.radius or 20,
    }, content)
end

return launchpad
