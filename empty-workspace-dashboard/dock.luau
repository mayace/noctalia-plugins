local usage = require("./usage.luau")
local dock = {}
local page = 1

-- Keep the count inside the icon footprint so running and idle pins align.
local function icon(v, app, count)
    local image = v.appIcon(app, "on_surface", 42)
    if count < 2 then return image end
    return ui.column({ width = 42, height = 42, gap = -16, align = "end" }, {
        image,
        ui.row({ height = 16, paddingH = 5, radius = 8, fill = "primary", align = "center" }, {
            ui.label({ text = tostring(count), color = "on_primary", fontSize = 11 }),
        }),
    })
end

-- Launch idle pins, switch to one running window, or toggle its app's chooser.
local function item(v, windows, entry)
    local app = v.byId[entry.app]
    local count = #entry.windows
    local name = app and app.name or entry.fallback
    local tooltip = name
    if count == 1 then
        tooltip = name .. " · " .. entry.windows[1].location
    elseif count > 1 then
        tooltip = name .. " · " .. count .. " windows"
    end
    return ui.column({
        key = "dock:" .. entry.key, width = 50, height = 54, align = "center", justify = "center", gap = 3,
        radius = v.dashboardStyle.radius or 10,
        fill = count > 1 and entry.key == v.controls.dockGroup and "primary/0.20" or "surface/0",
        tooltip = tooltip,
        onClick = function()
            if not v.interactive() then return end
            if count > 1 then
                if v.controls.dockGroup == entry.key then
                    v.controls.dockGroup = nil
                else
                    v.controls.dockGroup = entry.key
                end
                v.render()
            elseif count == 1 then
                windows.focus(entry.windows[1].id)
            else
                v.launch(app)
            end
        end,
        onRightClick = entry.pinned and function()
            if not v.interactive() then return end
            v.refocus()
            v.togglePin(app)
        end or nil,
    }, {
        icon(v, app, count),
        ui.box({ width = 5, height = 5, radius = 3, fill = count > 0 and "primary" or "surface/0" }),
    })
end

-- Build one page within the layout's available width. Keep picker state keyed by
-- application, not index: windows can change while the launcher is visible.
function dock.panel(v, windows, width)
    local entries = usage.dockEntries(v.pins, v.allWindows)
    if #entries == 0 then
        page, v.controls.dockGroup = 1, nil
        return nil
    end
    local available = width - 24 - 8 -- padding and divider
    local capacity = math.max(1, math.floor(available / 56))
    if #entries > capacity then capacity = math.max(1, math.floor((available - 96) / 56)) end
    local pages = math.ceil(#entries / capacity)
    page = math.min(page, pages)
    local items = {}
    local function arrow(delta, glyph, tooltip)
        table.insert(items, ui.button({
            glyph = glyph, tooltip = tooltip, variant = "ghost", controlSize = "sm",
            onClick = function()
                page = (page - 1 + delta) % pages + 1
                v.controls.dockGroup = nil
                v.render()
            end,
        }))
    end
    if pages > 1 then arrow(-1, "chevron-left", "Previous dock apps") end
    local first = (page - 1) * capacity + 1
    local selected
    for index = first, math.min(#entries, first + capacity - 1) do
        local entry = entries[index]
        if index > first and entries[index - 1].pinned and not entry.pinned then
            table.insert(items, ui.box({ width = 1, height = 36, fill = "on_surface/0.35" }))
        end
        if entry.key == v.controls.dockGroup and #entry.windows > 1 then selected = entry end
        table.insert(items, item(v, windows, entry))
    end
    if pages > 1 then arrow(1, "chevron-right", "Next dock apps") end
    if not selected then v.controls.dockGroup = nil end
    local strip = ui.row({ justify = "center", align = "center" }, {
        ui.row({ key = "dock", paddingH = 12, paddingV = 6, gap = 6, align = "center",
            fill = v.dashboardStyle.toolbar, radius = v.dashboardStyle.radius or 22,
            border = v.dashboardStyle.border, borderWidth = 1 }, items),
    })
    if not selected then return strip end
    return ui.column({ key = "picker:" .. selected.key, gap = 8 }, { windows.picker(selected.windows, width), strip })
end

return dock
