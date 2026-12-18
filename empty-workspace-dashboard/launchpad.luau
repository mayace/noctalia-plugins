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
    if not v.windowMatches and noctalia.getConfig("show_all") and not wide then apps.addSortButtons(v, sort) end
    return ui.row({ align = "center", gap = 12 }, {
        ui.row({ width = wide and 0 or side, align = "center", gap = 4 }, sort),
        v.searchInput(),
        ui.row({ width = wide and 440 or side, align = "center", justify = "end" }, { toolbar.header(v) }),
    })
end

-- Overview supplies a view switcher and a window grid builder. Without them,
-- Launchpad shows only apps. Build the dock first to prioritize its previews.
function launchpad.panel(v, windows, switcher, windowGrid)
    local content = { header(v) }
    local width = v.dashboardWidth - 2 * PAD
    local strip = dock.panel(v, windows, width)
    if switcher then table.insert(content, switcher) end
    if v.windowMatches then
        table.insert(content, windowGrid(v, windows, width))
    else
        table.insert(content, apps.grid(v, launchpad.gridColumns(v.dashboardWidth)))
    end
    if strip then table.insert(content, strip) end
    local hint = "↑ ↓ Select   ·   Enter Open   ·   Ctrl+Shift+P Pin   ·   Esc Clear"
    if v.controls.windowMenu then
        hint = "Choose an action   ·   Esc Cancel"
    elseif v.windowMatches then
        hint = "↑ ↓ Select   ·   Enter Focus   ·   Right-click Actions   ·   Esc Clear"
    end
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
