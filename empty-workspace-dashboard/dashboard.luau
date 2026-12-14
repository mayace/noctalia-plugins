local usage = require("./usage.luau")
local profile = noctalia.state.get("profile") or usage.restore(nil)
local confirming = false
local BATCH_SIZE = 8
local resultLimit = BATCH_SIZE
local pinRows = 3
-- 446px list + 14px gap + 336px cards + 44px padding.
local DASH_WIDTH, DASH_HEIGHT = 840, 600
-- The patched host only exposes the connector during layer initialization.
local outputName = layer.outputName()
local areas = noctalia.state.get("areas") or {}
local openWindows = noctalia.state.get("openWindows") or {}
local dashboard = false
local dashboardWidth, dashboardHeight = DASH_WIDTH, DASH_HEIGHT
local pins, recent, frequent = {}, {}, {}
local catalog
local byId = {}
local matches = {}
local query = ""
local selected = 1
local searchId = 0
local failure
local launching = false
local lastLaunch = 0
local render

local function backgroundFill()
    local opacity = noctalia.getConfig("background_opacity") / 100
    if noctalia.getConfig("follow_bar_opacity") then
        local bars = noctalia.getSetting("bar") or {}
        local bar = bars.default
        for _, name in ipairs(bars.order or {}) do
            local candidate = bars[name]
            bar = bar or candidate
            if candidate and candidate.position == "top" then
                bar = candidate
                break
            end
        end
        if bar then opacity = bar.background_opacity or opacity end
    end
    return "surface/" .. tostring(opacity)
end

local background = backgroundFill()

local function relativeTime(timestamp)
    local seconds = (noctalia.nowMs() - timestamp) / 1000
    if seconds < 60 then return "Just now" end
    if seconds < 3600 then return math.floor(seconds / 60) .. "m ago" end
    if seconds < 86400 then return math.floor(seconds / 3600) .. "h ago" end
    return math.floor(seconds / 86400) .. "d ago"
end

-- Headings are presentation only: each selectable item has a section-specific key.
local function section(title, apps, formatDetail)
    for index, app in ipairs(apps) do
        table.insert(matches, {
            app = app, key = title .. ":" .. app.id,
            heading = index == 1 and title ~= "" and title or nil,
            detail = formatDetail and formatDetail(profile.stats[app.id]),
        })
    end
end

local function updateSections()
    local area = areas[outputName]
    dashboard = profile.layout == "dashboard" and area ~= nil
        and area.width >= DASH_WIDTH + 16 and area.height >= DASH_HEIGHT + 16
    if dashboard then
        dashboardWidth = profile.maximized and area.width or DASH_WIDTH
        dashboardHeight = profile.maximized and area.height or math.clamp(area.height - 32, DASH_HEIGHT, 800)
    end
    local apps = catalog and catalog.apps or {}
    pins = {}
    if noctalia.getConfig("show_pinned") then
        for _, id in ipairs(profile.pins) do
            if byId[id] then table.insert(pins, byId[id]) end
        end
    end
    recent = noctalia.getConfig("show_recent")
        and usage.ranked(apps, profile.stats, false, noctalia.getConfig("recent_limit")) or {}
    frequent = noctalia.getConfig("show_frequent")
        and usage.ranked(apps, profile.stats, true, noctalia.getConfig("frequent_limit")) or {}
end

local function lastOpened(entry) return relativeTime(entry.lastOpened) end
local function openCount(entry) return entry.count .. "×" end

local function filter()
    -- Keep enough rows to scroll even on tall maximized outputs.
    resultLimit = dashboard and math.max(BATCH_SIZE * 2, math.ceil(dashboardHeight / 44)) or BATCH_SIZE
    selected = 1
    failure = nil
    matches = {}
    local apps = catalog and catalog.apps or {}
    if query == "" then
        if not dashboard then
            section("Pinned", pins)
            section("Recently opened", recent, lastOpened)
            section("Most opened", frequent, openCount)
        end
        if noctalia.getConfig("show_all") then section("All applications", apps) end
        return
    end

    local results = {}
    local scores = {}
    for index, app in ipairs(apps) do
        local score = noctalia.fuzzyScore(query, app.name)
        if score then
            scores[app.id] = { score = score, order = index }
            table.insert(results, app)
        end
    end
    table.sort(results, function(a, b)
        local left, right = scores[a.id], scores[b.id]
        if left.score == right.score then return left.order < right.order end
        return left.score > right.score
    end)
    section("", results)
end

local function launch(app)
    local now = noctalia.nowMs()
    if not app or launching or now - lastLaunch < 1000 then return end
    launching = true
    failure = nil
    local function failed()
        launching = false
        failure = "Could not open " .. app.name
        render()
    end

    local argv = { "/usr/bin/python3", noctalia.pluginDir() .. "/apps.py", "launch", app.id }
    if not noctalia.runAsync(argv, function(result)
        if result.exitCode ~= 0 or result.timedOut then
            failed()
            return
        end
        -- Only the workspace watcher hides the dashboard when a window maps.
        lastLaunch = noctalia.nowMs()
        launching = false
    end) then
        failed()
    end
end

local function togglePin(app)
    noctalia.state.set("togglePin", app.id)
end

local hoveredPin
function onPinHover(state, id)
    hoveredPin = state == "true" and id or nil
    render()
end

local function pinButton(app, size, tile)
    local pinned = tile or table.find(profile.pins, app.id) ~= nil
    -- Only the innermost target gets hover events. Keep the corner target
    -- stable and let it report the same app ID as the surrounding tile.
    local props = {
        width = size, height = size, align = "center", justify = "center",
        key = tile and app.id or nil, onHover = tile and "onPinHover" or nil,
    }
    if tile and hoveredPin ~= app.id then return ui.row(props, {}) end
    props.tooltip = pinned and "Unpin application" or "Pin application"
    props.onClick = function()
        searchId += 1 -- Return keyboard focus to the query after a pointer action.
        togglePin(app)
    end
    return ui.row(props, {
        ui.glyph({ name = pinned and "pin-filled" or "pin", size = tile and 15 or 18,
            color = pinned and "primary" or "on_surface_variant" }),
    })
end

-- The grid and both cards share the list's icon lookup budget and cache.
local lookups, pendingIcons
local function appIcon(app, color, size)
    size = size or 28
    if app and app.iconPath == nil then
        if lookups < BATCH_SIZE then
            lookups += 1
            app.iconPath = noctalia.appIconPath(app.icon, 28) or false
        else
            pendingIcons = true
        end
    end
    return app and app.iconPath and ui.image({ path = app.iconPath, width = size, height = size, fit = "contain" })
        or ui.glyph({ name = "apps", size = math.min(size, 24), color = color })
end

local function resultRow(item, active)
    local app = item.app
    local color = active and "on_primary" or "on_surface"
    local content = {
        appIcon(app, color),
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
            onClick = function() launch(app) end,
        }, content),
        pinButton(app, 40),
    })
end

-- Resolve icons in small batches to stay within the Luau callback budget.
local function scrolled(offset, maximum)
    if resultLimit < #matches and tonumber(maximum) - tonumber(offset) < 60 then
        resultLimit += BATCH_SIZE
        render()
    end
end

local function header()
    local controls = {
        ui.label({ text = confirming and "Clear usage statistics?" or "Applications", color = "on_surface", fontSize = 18 }),
        ui.spacer({ flexGrow = 1 }),
    }
    if confirming then
        table.insert(controls, ui.button({ text = "Cancel", controlSize = "sm", onClick = function()
            confirming = false
            searchId += 1
            render()
        end }))
        table.insert(controls, ui.button({ text = "Clear", variant = "destructive", controlSize = "sm", onClick = function()
            confirming = false
            searchId += 1
            noctalia.state.set("resetUsage", true)
        end }))
    elseif next(profile.stats) then
        table.insert(controls, ui.button({
            key = "reset", glyph = "history-off", variant = "ghost", controlSize = "sm",
            tooltip = "Reset statistics",
            onClick = function()
                confirming = true
                render()
            end,
        }))
    end
    local prefersDashboard = profile.layout == "dashboard"
    local tooltip = prefersDashboard and "Switch to compact layout" or "Switch to dashboard layout"
    if prefersDashboard and not dashboard then
        tooltip = "Keep compact layout (not enough space for dashboard here)"
    end
    table.insert(controls, ui.button({
        key = "layout", glyph = prefersDashboard and "list" or "layout-grid", variant = "ghost", controlSize = "sm",
        tooltip = tooltip,
        onClick = function()
            searchId += 1
            noctalia.state.set("setLayout", prefersDashboard and "compact" or "dashboard")
        end,
    }))
    if dashboard then
        table.insert(controls, ui.button({
            key = "maximize", glyph = profile.maximized and "minimize" or "maximize", variant = "ghost", controlSize = "sm",
            tooltip = profile.maximized and "Restore dashboard" or "Maximize dashboard",
            onClick = function()
                searchId += 1
                noctalia.state.set("setMaximized", not profile.maximized)
            end,
        }))
    end
    table.insert(controls, ui.button({
        key = "settings", glyph = "settings", variant = "ghost", controlSize = "sm",
        tooltip = "Dashboard settings",
        onClick = function() noctalia.openSettings() end,
    }))
    return ui.row({ align = "center", gap = 6 }, controls)
end

local function appList()
    local rows = {}
    for index = 1, math.min(resultLimit, #matches) do
        local item = matches[index]
        if item.heading then
            table.insert(rows, ui.label({ key = item.heading, text = item.heading, color = "primary", fontSize = 13 }))
        end
        table.insert(rows, resultRow(item, index == selected))
    end
    if #rows == 0 then
        local message = query == "" and "Type to search applications" or "No matching applications"
        if not catalog then
            message = "Loading applications…"
        elseif catalog.failed then
            message = "Could not load applications. Check the Noctalia log."
        elseif #catalog.apps == 0 then
            message = "No visible applications installed"
        end
        table.insert(rows, ui.label({ text = message, color = "on_surface_variant" }))
    end

    return ui.column({ key = "list", flexGrow = 1, gap = 12 }, {
        ui.input({
            key = "search-" .. searchId, value = query, focus = true, placeholder = "Search applications…",
            onChange = function(text)
                query = text
                filter()
                render()
            end,
            onSubmit = function()
                if matches[selected] then launch(matches[selected].app) end
            end,
        }),
        ui.scroll({
            key = "results", flexGrow = 1, gap = 4, onScroll = scrolled,
            revealKey = matches[selected] and matches[selected].key,
        }, rows),
    })
end

local function heading(title)
    return ui.label({ text = title, color = "primary", fontSize = 13 })
end

local function pinGrid()
    local rows, cells = {}, {}
    local columns = math.floor((dashboardWidth - 44 + 4) / (94 + 4))
    local pinLimit = columns * pinRows
    for index = 1, math.min(pinLimit, #pins) do
        local app = pins[index]
        table.insert(cells, ui.column({
            key = app.id, width = 94, height = 64, align = "center", justify = "center", gap = 4,
            tooltip = app.name, onHover = "onPinHover", onClick = function() launch(app) end,
        }, {
            ui.row({ width = 94, align = "start", justify = "space_between" }, {
                ui.spacer({ width = 26, flexGrow = 0 }), appIcon(app, "on_surface"), pinButton(app, 26, true),
            }),
            ui.label({ text = app.name, fontSize = 12, maxLines = 1, maxWidth = 90, color = "on_surface" }),
        }))
        if #cells == columns or index == #pins then
            table.insert(rows, ui.row({ gap = 4 }, cells))
            cells = {}
        end
    end
    return ui.column({ key = "pins", height = math.min(#rows, 2) * 64 }, {
        ui.scroll({
            flexGrow = 1,
            onScroll = function(offset, maximum)
                if pinLimit < #pins and tonumber(maximum) - tonumber(offset) < 60 then
                    pinRows += 2
                    render()
                end
            end,
        }, rows),
    })
end

local function focusWindow(id)
    local started = noctalia.runAsync({ "umbriel", "msg", "window-focus", id }, function(result)
        if result.exitCode ~= 0 then
            failure = "Could not focus window"
            render()
        end
    end)
    if not started then
        failure = "Could not start Umbriel"
        render()
    end
end

local expanded = {}

local function windowHeading(label, count)
    if noctalia.getConfig("show_window_counts") then label = label .. " (" .. count .. ")" end
    return heading(label)
end

local function windowStyle()
    return usage.preference(profile, "window_style", noctalia.getConfig("window_style"))
end

local function groupsApps(group)
    return usage.groupingEnabled(profile, noctalia.getConfig("group_applications"), group.scope, group.scopeId)
end

local function groupingButton(group)
    local enabled = groupsApps(group)
    local function setGrouping(value)
        noctalia.state.set("overviewPreference", {
            key = "grouping", scope = group.scope, scopeId = group.scopeId, value = value,
        })
    end
    local tooltip = enabled and "Show individual windows" or "Group by application"
    if group.scope then
        tooltip ..= " · Right-click to follow global setting"
    else
        tooltip ..= " · Global default"
    end
    return ui.button({
        key = "group:" .. (group.scopeId or "global"), glyph = "stack", controlSize = "sm",
        variant = enabled and "primary" or "ghost", tooltip = tooltip,
        onClick = function() setGrouping(not enabled) end,
        onRightClick = group.scope and function() setGrouping(groupsApps({})) end or nil,
    })
end

local function overviewHeader()
    local count = 0
    for _, group in ipairs(openWindows) do count += #group.cards end
    local controls = { windowHeading("Open windows", count), groupingButton({}), ui.spacer({ flexGrow = 1 }) }
    local function option(key, current, value, glyph, tooltip)
        table.insert(controls, ui.button({
            key = key .. ":" .. value, glyph = glyph, tooltip = tooltip, controlSize = "sm",
            variant = current == value and "primary" or "ghost",
            onClick = function()
                noctalia.state.set("overviewPreference", { key = key, value = value })
            end,
        }))
    end
    local layout = openWindows[1].layout or "flat"
    option("window_layout", layout, "flat", "layout-grid", "Flat layout")
    option("window_layout", layout, "workspace", "layout-list", "Group by workspace")
    option("window_layout", layout, "columns", "layout-columns", "Output columns")
    option("window_layout", layout, "rows", "layout-rows", "Output rows")
    table.insert(controls, ui.spacer({ width = 12 }))
    local style = windowStyle()
    option("window_style", style, "auto", "wand", "Layout default style")
    option("window_style", style, "icons", "apps", "Icons only")
    option("window_style", style, "compact", "list", "Compact style")
    option("window_style", style, "details", "list-details", "Details")
    return ui.row({ align = "center", gap = 4 }, controls)
end

local function groupHeader(group)
    return ui.row({ height = 34, gap = 6, align = "center" }, {
        windowHeading(group.label, #group.cards), groupingButton(group),
    })
end

local function appendWindowCards(rows, group, columns, width, style, rowHeight)
    local cards = group.cards
    local states
    if groupsApps(group) then
        local key = (group.scope or "flat") .. ":" .. (group.scopeId or "")
        states = expanded[key] or {}
        expanded[key] = states
        cards = usage.applicationCards(cards, states)
    end
    if style == "icons" then
        local cellWidth = states and 74 or 40
        columns = math.max(1, math.floor((width + 6) / (cellWidth + 6)))
        width = cellWidth
    end
    local cells = {}
    for index, window in ipairs(cards) do
        local app = byId[window.app]
        local title = window.title or (app and app.name) or window.fallback
        local content = { appIcon(app, "on_surface", style == "compact" and 20 or 28) }
        local tooltip
        if window.members then
            local open = states[window.id]
            local count = tostring(#window.members)
            tooltip = (open and "Collapse " or "Expand ") .. title .. " (" .. count .. ")"
            if style ~= "icons" then
                table.insert(content, ui.label({ text = title, color = "on_surface", maxLines = 1, maxWidth = width - 130 }))
                table.insert(content, ui.spacer({ flexGrow = 1 }))
                table.insert(content, ui.glyph({ name = open and "chevron-down" or "chevron-right", size = 16, color = "primary" }))
            end
            table.insert(content, ui.label({ text = count, fontSize = 12, color = "primary" }))
        elseif style ~= "icons" then
            local caption, detail = title, nil
            local workspace = window.workspaceLabel and ("WS " .. window.workspaceLabel)
            if style == "auto" and group.label then
                if group.layout ~= "workspace" and workspace then caption = workspace .. " · " .. title end
            elseif style ~= "compact" then
                if not group.label then
                    detail = window.location
                elseif group.layout ~= "workspace" and workspace then
                    detail = workspace
                else
                    detail = (app and app.name) or window.fallback
                    if detail == title then detail = nil end
                end
            end
            local text = { ui.label({ text = caption, maxLines = 1, maxWidth = width - 60, color = "on_surface" }) }
            if detail then
                table.insert(text, ui.label({
                    text = detail, maxLines = 1, maxWidth = width - 60, fontSize = 12, color = "on_surface_variant",
                }))
            end
            table.insert(content, ui.column({ gap = 2 }, text))
        end
        table.insert(cells, ui.row({
            key = window.id, width = width, height = rowHeight - 4, gap = 8, align = "center",
            paddingH = style == "icons" and 0 or 10, justify = style == "icons" and "center" or nil,
            radius = 10, border = "on_surface/0.15", borderWidth = 1,
            tooltip = tooltip or (title .. " · " .. window.location),
            onClick = function()
                if window.members then
                    states[window.id] = not states[window.id]
                    render()
                else
                    focusWindow(window.id)
                end
            end,
        }, content))
        if #cells == columns or index == #cards then
            table.insert(rows, ui.row({ gap = 6, height = rowHeight }, cells))
            cells = {}
        end
    end
end

-- Leave room for scroll container padding even when only one row is visible.
local WINDOW_SCROLL_INSET = 8

local function outputColumns(width, style, rowHeight)
    local columns, longest = {}, 0
    for _, group in ipairs(openWindows) do
        local rows = {}
        appendWindowCards(rows, group, 1, width, style, rowHeight)
        longest = math.max(longest, #rows)
        table.insert(columns, ui.column({ key = group.label, width = width }, {
            groupHeader(group),
            ui.scroll({ key = group.label, flexGrow = 1 }, rows),
        }))
    end
    local visible = math.min(longest, dashboardHeight >= 720 and math.floor(120 / rowHeight) or 1)
    return ui.row({ key = "output-columns", height = 34 + visible * rowHeight + WINDOW_SCROLL_INSET, gap = 6 }, columns)
end

local function windowGrid()
    local rows = {}
    local available = dashboardWidth - 44 + 6
    local grouped = openWindows[1].label ~= nil
    local style = windowStyle()
    local details = style == "details" or (style == "auto" and not grouped)
    local rowHeight = details and 58 or 40
    local columns = math.floor(available / 250)
    if openWindows[1].layout == "columns" and #openWindows <= columns then
        return outputColumns(math.floor(available / #openWindows) - 6, style, rowHeight)
    end
    local width = style == "icons" and available - 6 or math.floor(available / columns) - 6
    local headerHeight = 34
    for _, group in ipairs(openWindows) do
        if group.label then table.insert(rows, groupHeader(group)) end
        appendWindowCards(rows, group, columns, width, style, rowHeight)
    end
    local headings = grouped and #openWindows or 0
    local height = headings * headerHeight + (#rows - headings) * rowHeight
    local limit = (dashboardHeight >= 720 and 2 or 1) * (rowHeight + (grouped and headerHeight or 0))
    return ui.column({ key = "windows", height = math.min(height, limit) + WINDOW_SCROLL_INSET }, {
        ui.scroll({ flexGrow = 1 }, rows),
    })
end

local function usageCard(title, apps, detail)
    local rows = {}
    for _, app in ipairs(apps) do
        table.insert(rows, ui.row({
            key = app.id, height = 36, align = "center", gap = 8, onClick = function() launch(app) end,
        }, {
            appIcon(app, "on_surface"),
            ui.label({ text = app.name, maxLines = 1, maxWidth = 136, color = "on_surface" }),
            ui.spacer({ flexGrow = 1 }),
            ui.label({ text = detail(profile.stats[app.id]), fontSize = 12, color = "on_surface_variant" }),
            pinButton(app, 30),
        }))
    end
    return ui.column({
        key = title, flexGrow = 1, padding = 10, gap = 6, radius = 12,
        border = "on_surface/0.15", borderWidth = 1,
    }, {
        heading(title), ui.scroll({ flexGrow = 1 }, rows),
    })
end

render = function()
    lookups, pendingIcons = 0, false
    local content = { header() }
    if dashboard and #pins > 0 then
        table.insert(content, heading("Pinned"))
        table.insert(content, pinGrid())
    end
    if dashboard and #openWindows > 0 then
        table.insert(content, overviewHeader())
        table.insert(content, windowGrid())
    end
    local list = appList()
    if dashboard and (#recent > 0 or #frequent > 0) then
        local cards = {}
        if #recent > 0 then table.insert(cards, usageCard("Recently opened", recent, lastOpened)) end
        if #frequent > 0 then table.insert(cards, usageCard("Most opened", frequent, openCount)) end
        table.insert(content, ui.row({ key = "columns", flexGrow = 1, gap = 14 }, {
            list, ui.column({ width = 336, gap = 12 }, cards),
        }))
    else
        table.insert(content, list)
    end
    table.insert(content, ui.label({
        text = failure or "↑ ↓ or Ctrl+P/N select · Enter opens · Ctrl+Shift+P pin · Esc clears",
        color = failure and "error" or "on_surface_variant", fontSize = 13, maxLines = 1, maxWidth = 446,
    }))
    layer.render(ui.column({ flexGrow = 1, align = "center", justify = "center" }, {
        ui.column({
            width = dashboard and dashboardWidth or 490, height = dashboard and dashboardHeight or 500,
            padding = 22, gap = 12, fill = background, radius = dashboard and profile.maximized and 0 or 20,
        }, content),
    }))
    layer.setNeedsFrameTick(pendingIcons)
end

function onFrameTick()
    if pendingIcons then render() end
end

function onKey(chord, pressed, repeated)
    if not pressed then return end
    if chord == "ctrl+shift+p" then
        if not repeated and matches[selected] then togglePin(matches[selected].app) end
        return
    elseif chord == "Escape" then
        if repeated then return end
        confirming = false
        query = ""
        searchId += 1 -- Recreate the uncontrolled input to clear and refocus it.
        filter()
    elseif #matches > 0 then
        local forward = chord == "Down" or chord == "ctrl+n"
        selected = math.clamp(selected + (forward and 1 or -1), 1, #matches)
        if selected > resultLimit then resultLimit += BATCH_SIZE end
    else
        return
    end
    render()
end

local function refresh()
    local current = matches[selected]
    local oldIndex, oldLimit = selected, resultLimit
    local wasDashboard = dashboard
    updateSections()
    filter()
    if current then
        selected = math.max(1, math.min(oldIndex, #matches))
        for index, item in ipairs(matches) do
            -- A compact-only section can disappear when switching to the dashboard.
            if item.key == current.key or (not wasDashboard and dashboard and item.app == current.app) then
                selected = index
                break
            end
        end
        resultLimit = math.max(resultLimit, oldLimit, selected)
    end
    render()
end

function onConfigChanged()
    background = backgroundFill()
    refresh()
end

noctalia.state.watch("openWindows", function(value)
    openWindows = value
    if dashboard then render() end
end)

noctalia.state.watch("profile", function(value)
    profile = value
    refresh()
end)

noctalia.state.watch("areas", function(value)
    local before, after = areas[outputName] or {}, value[outputName] or {}
    areas = value
    if before.width ~= after.width or before.height ~= after.height then refresh() end
end)

local function loadCatalog(value)
    catalog = value
    byId = {}
    for _, app in ipairs(catalog and catalog.apps or {}) do byId[app.id] = app end
    updateSections()
    filter()
    render()
end

noctalia.state.watch("catalog", loadCatalog)
loadCatalog(noctalia.state.get("catalog"))
