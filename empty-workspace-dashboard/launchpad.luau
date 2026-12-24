local apps = require("./apps.luau")
local toolbar = require("./toolbar.luau")
local desktopGrid = require("./desktop_grid.luau")

local launchpad = { rowHeight = apps.largeHeight + apps.rowGap, tabHeight = 32 }
local PAD, GAP = 24, 16
local HEADER, FOOTER = 38, 18
local dock = require("./dock.luau")
local confirmation = require("./confirmation.luau")

-- Match the large tile width and leave space for the scroll inset.
function launchpad.gridColumns(width)
    local available = width - 2 * PAD - 8
    return math.max(1, math.floor((available + apps.largeGap) / (apps.largeWidth + apps.largeGap)))
end

-- Equal side slots keep search centered as sort buttons appear and disappear.
local function header(v)
    local wide = v.controls.choosingLayout
    local side = math.max(180, math.floor((v.dashboardWidth - 2 * PAD - 440) / 2))
    local sort = {}
    if not wide and v.desktop then
        sort = desktopGrid.sortButtons(v.desktop, v.refocus)
    elseif not wide and not v.windowMatches and noctalia.getConfig("show_all") then
        apps.addSortButtons(v, sort)
    end
    return ui.row({ height = v.windowMatches and HEADER or nil, align = "center", gap = 12 }, {
        ui.row({ width = wide and 0 or side, align = "center", gap = 4 }, sort),
        v.searchInput(),
        ui.row({ width = wide and 440 or side, align = "center", justify = "end" }, { toolbar.header(v) }),
    })
end

-- Overview's windowGrid receives the space left by the normal controls. Temporary
-- menus shrink the scroll viewport without resizing cards under the pointer.
function launchpad.panel(v, windows, switcher, windowGrid)
    local width = v.dashboardWidth - 2 * PAD
    local strip = dock.panel(v, windows, width)
    local content = { header(v) }
    if switcher then table.insert(content, switcher) end
    if v.windowMatches then
        local height = v.dashboardHeight - 2 * PAD - HEADER - launchpad.tabHeight - FOOTER - 3 * GAP
        if strip then height = height - dock.stripHeight - GAP end
        table.insert(content, windowGrid(v, windows, width, height))
    elseif v.desktop then
        table.insert(content, desktopGrid.render(v.desktop, {
            columns = launchpad.gridColumns(v.dashboardWidth), width = apps.largeWidth, height = apps.largeHeight,
            gap = apps.largeGap, radius = v.dashboardStyle.radius, iconsOnly = v.profile.overviewIconsOnly,
            lookup = v.lookupIcon,
        }))
    else
        table.insert(content, apps.grid(v, launchpad.gridColumns(v.dashboardWidth)))
    end
    if strip then table.insert(content, strip) end
    local hint = "↑ ↓ Select   ·   Enter Open   ·   Ctrl+Shift+P Pin   ·   Esc Clear"
    if v.desktop then
        hint = noctalia.tr("desktop.hint")
    elseif v.controls.windowMenu then
        hint = "Choose an action   ·   Esc Cancel"
    elseif v.windowMatches then
        hint = "↑ ↓ Select   ·   Enter Focus   ·   Right-click Actions   ·   Esc Clear"
    end
    if v.controls.dockGroup and not v.controls.dockClose then
        hint = "Right-click the icon or choose Cancel to close"
    end
    local failure = (v.desktop and v.desktop.failure) or v.failure
    table.insert(content, ui.row({ height = v.windowMatches and FOOTER or nil, align = "center", justify = "center" }, {
        ui.label({
            text = failure or hint,
            color = failure and "error" or "on_surface_variant", fontSize = 12, maxLines = 1,
        }),
    }))
    local panel = ui.column({
        width = v.dashboardWidth, height = v.dashboardHeight, padding = PAD, gap = GAP,
        fill = v.background, radius = v.profile.maximized and 0 or v.dashboardStyle.radius or 20,
    }, content)
    return confirmation.wrap(panel, v.areas[v.outputName], dock.confirmation(v, windows))
end

return launchpad
