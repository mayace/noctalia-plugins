local compositor = require("./compositor.luau")
local usage = require("./usage.luau")
local styles = require("./styles.luau")
local styleName, dashboardStyle
local profile = noctalia.state.get("profile") or usage.restore(nil)
local confirming, choosingStyle = false, false
local BATCH_SIZE = 8
local resultLimit = BATCH_SIZE
local pinRows = 3
local DASH_WIDTH, DASH_HEIGHT = 840, 600
-- The patched host only exposes the connector during layer initialization.
local outputName = layer.outputName()
local passive, visible = false, true
local focusSearch = false
local areas = noctalia.state.get("areas") or {}
local allWindows = noctalia.state.get("openWindows") or {}
local openWindows = allWindows
local scores
local dashboard = false
local dashboardWidth, dashboardHeight = DASH_WIDTH, DASH_HEIGHT
local pins, recent, frequent = {}, {}, {}
local catalog
local byId = {}
local matches = {}
local query = ""
local selected = 1
local searchKey = outputName and noctalia.getConfig("visibility") ~= "focused" and ("search:" .. outputName)
local savedQuery, savedSelection = "", 1
local searchId = 0
local failure
local launching = false
local lastLaunch = 0
local render

-- Resolve both fills from the same bar, even with a custom dashboard opacity.
local function dashboardFills()
    local opacity = noctalia.getConfig("background_opacity") / 100
    local follow = noctalia.getConfig("follow_bar_opacity")
    local capsule = noctalia.getConfig("show_footer_capsule")
    local capsuleOpacity = 1
    if follow or capsule then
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
        if bar then
            if follow then opacity = bar.background_opacity or opacity end
            capsuleOpacity = bar.capsule_opacity or capsuleOpacity
        end
    end
    return "surface/" .. tostring(opacity), capsule and ("surface_container/" .. tostring(capsuleOpacity))
end

local background, footerFill = dashboardFills()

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

local OUTER_PAD, CARD_PAD = 12, 10
local function cardWidth()
    return dashboardWidth - 2 * (OUTER_PAD + CARD_PAD)
end

local function gridColumns(icons)
    return math.floor((cardWidth() + 4) / (icons and 68 or 98))
end

local function filterWindows()
    openWindows = usage.filterWindows(allWindows, scores, function(text)
        return noctalia.fuzzyScore(query, text)
    end)
end

local function filter()
    local icons = profile.appIconsOnly
    resultLimit = dashboard and gridColumns(icons) * math.ceil(dashboardHeight / (icons and 44 or 64)) or BATCH_SIZE
    scores = nil
    if query == "" then openWindows = allWindows end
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
        if noctalia.getConfig("show_all") then
            if dashboard then apps = usage.sortedApps(apps, profile.stats, profile.appSort) end
            section("All applications", apps)
        end
        return
    end

    local results = {}
    scores = {}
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
    if dashboard then filterWindows() end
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

local function pinButton(app, size, tile, active)
    local pinned = table.find(profile.pins, app.id) ~= nil
    -- Only the innermost target gets hover events. Keep the corner target
    -- stable and let it report the same app ID as the surrounding tile.
    local props = {
        width = size, height = size, align = "center", justify = "center",
        key = tile, onHover = tile and "onPinHover" or nil,
    }
    if tile and hoveredPin ~= tile then return ui.row(props, {}) end
    props.tooltip = pinned and "Unpin application" or "Pin application"
    props.onClick = function()
        searchId += 1 -- Return keyboard focus to the query after a pointer action.
        togglePin(app)
    end
    return ui.row(props, {
        ui.glyph({ name = pinned and "pin-filled" or "pin", size = tile and 15 or 18,
            color = active and "on_primary" or (pinned and "primary" or "on_surface_variant") }),
    })
end

-- The grid and both cards share the list's icon lookup budget and cache.
local lookups, pendingIcons
local function appIcon(app, color, size)
    size = size or 28
    if app and app.iconPath == nil then
        -- Leave CPU budget for catalog updates and asynchronous preview renders.
        if lookups < 4 then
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
        resultLimit += dashboard and gridColumns(profile.appIconsOnly) * 2 or BATCH_SIZE
        render()
    end
end

local function toolbar(controls)
    return ui.row({
        key = "toolbar", align = "center", gap = 6, paddingH = 8, paddingV = 5,
        radius = dashboardStyle.radius or 12, fill = dashboardStyle.toolbar, border = dashboardStyle.border, borderWidth = 1,
    }, controls)
end

local showingHelp = false

local function helpLine(glyph, text, active)
    local color = active and "primary" or "on_surface"
    return ui.row({ align = "center", gap = 6, height = 20 }, {
        ui.glyph({ name = glyph, size = 16, color = color }),
        ui.label({ text = text, fontSize = 12, color = color }),
    })
end

local function toolbarGuide()
    local items = {}
    if next(profile.stats) then table.insert(items, helpLine("history-off", "Reset stats")) end
    table.insert(items, helpLine("list", "Compact"))
    table.insert(items, helpLine("palette", "Style"))
    table.insert(items, profile.maximized and helpLine("minimize", "Restore") or helpLine("maximize", "Maximize"))
    table.insert(items, helpLine("settings", "Settings"))
    return ui.row({ flexGrow = 1, gap = 12, align = "center" }, items)
end

local function header(search)
    local controls = {}
    if search then table.insert(controls, search) end
    if dashboard and choosingStyle then
        for _, label in ipairs(styles.names) do
            local name = string.lower(label)
            table.insert(controls, ui.button({
                key = "style-" .. name, text = label, controlSize = "sm",
                variant = name == styleName and "primary" or "ghost",
                onClick = function()
                    choosingStyle = false
                    searchId += 1
                    if name == styleName then
                        render()
                    else
                        noctalia.state.set("overviewPreference", { key = "dashboard_style", value = name })
                    end
                end,
            }))
        end
        return toolbar(controls)
    end
    if confirming or not search then
        table.insert(controls, ui.label({
            text = confirming and "Clear usage statistics?" or "Applications", color = "on_surface", fontSize = 18,
        }))
    end
    if not search then table.insert(controls, ui.spacer({ flexGrow = 1 })) end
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
                showingHelp = false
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
            showingHelp = false
            noctalia.state.set("setLayout", prefersDashboard and "compact" or "dashboard")
        end,
    }))
    if dashboard then
        table.insert(controls, ui.button({
            key = "dashboard-style", glyph = "palette", variant = "ghost", controlSize = "sm",
            tooltip = "Choose dashboard style",
            onClick = function()
                confirming = false
                showingHelp = false
                choosingStyle = true
                render()
            end,
        }))
        table.insert(controls, ui.button({
            key = "maximize", glyph = profile.maximized and "minimize" or "maximize", variant = "ghost", controlSize = "sm",
            tooltip = profile.maximized and "Restore dashboard" or "Maximize dashboard",
            onClick = function()
                searchId += 1
                noctalia.state.set("setMaximized", not profile.maximized)
            end,
        }))
        table.insert(controls, ui.button({
            key = "dashboard-help", glyph = "info-circle", controlSize = "sm",
            variant = showingHelp and "primary" or "ghost",
            tooltip = showingHelp and "Close dashboard help" or "Explain dashboard controls",
            onClick = function()
                confirming = false
                showingHelp = not showingHelp
                render()
            end,
        }))
    end
    table.insert(controls, ui.button({
        key = "settings", glyph = "settings", variant = "ghost", controlSize = "sm",
        tooltip = "Dashboard settings",
        onClick = function() noctalia.openSettings() end,
    }))
    if not dashboard then return ui.row({ align = "center", gap = 6 }, controls) end
    return toolbar(controls)
end

local function sectionCard(key, title, body, width, grow)
    return styles.card(dashboardStyle, key, title, body, CARD_PAD, width, grow)
end

-- Noctalia applies focus only at creation. Keep local focus ready; the host gates real input.
local function searchInput()
    return ui.input({
        key = "search-" .. searchId, value = query, focus = focusSearch, flexGrow = dashboard and 1 or nil,
        placeholder = dashboard and "Search applications and windows…" or "Search applications…",
        onChange = function(text)
            query = text
            filter()
            render()
        end,
        onSubmit = function()
            if matches[selected] then launch(matches[selected].app) end
        end,
    })
end

local function appTile(app, key, icons, active)
    local width, corner = icons and 64 or 94, icons and 18 or 26
    local color = active and "on_primary" or "on_surface"
    local content = {
        ui.row({ width = width, align = "start", justify = "space_between" }, {
            ui.spacer({ width = corner, flexGrow = 0 }), appIcon(app, color), pinButton(app, corner, key, active),
        }),
    }
    if not icons then
        table.insert(content, ui.label({ text = app.name, fontSize = 12, maxLines = 1, maxWidth = 90, color = color }))
    end
    return ui.column({
        key = key, width = width, height = icons and 44 or 64, align = "center", justify = "center", gap = 4,
        radius = dashboardStyle.radius or 10, fill = active and "primary" or "surface/0",
        tooltip = app.name, onHover = "onPinHover", onClick = function() launch(app) end,
    }, content)
end

local function heading(title)
    return ui.label({ text = styles.title(dashboardStyle, title), color = "primary", fontSize = 13 })
end

local function sectionTitle(title, icons, request)
    local controls = { heading(title), styles.rule(dashboardStyle) }
    if request == "setAppIconsOnly" and query == "" then
        local function sortButton(mode, glyph, tooltip)
            table.insert(controls, ui.button({
                key = "sort:" .. mode, glyph = glyph, tooltip = tooltip, controlSize = "sm",
                variant = profile.appSort == mode and "primary" or "ghost",
                onClick = function()
                    searchId += 1
                    noctalia.state.set("setAppSort", mode)
                end,
            }))
        end
        sortButton("name", "sort-ascending-letters", "Alphabetical (A–Z)")
        sortButton("recent", "history", "Recently opened first")
        sortButton("frequent", "chart-bar", "Most opened first")
    end
    if request then
        table.insert(controls, ui.button({
            key = request, glyph = icons and "list-details" or "apps", controlSize = "sm",
            tooltip = icons and "Show icons with names" or "Show icons only", variant = "ghost",
            onClick = function()
                searchId += 1
                noctalia.state.set(request, not icons)
            end,
        }))
    end
    return ui.row({ align = "center", gap = 6 }, controls)
end

local function gridGuide(icons, text)
    return ui.column({}, {
        helpLine("pin", text),
        icons and helpLine("list-details", "Show names under icons") or helpLine("apps", "Hide names and show icons only"),
    })
end

local function appList()
    if showingHelp then
        local title = sectionTitle("All applications", profile.appIconsOnly, "setAppIconsOnly")
        return sectionCard("list", title, gridGuide(profile.appIconsOnly,
            "Click to launch, pin in the corner. Sort by name, last opened or opening count outside search."), nil, 1)
    end
    local rows, cells = {}, {}
    local limit = math.min(resultLimit, #matches)
    local columns = gridColumns(profile.appIconsOnly)
    for index = 1, limit do
        local item = matches[index]
        if dashboard then
            table.insert(cells, appTile(item.app, item.key, profile.appIconsOnly, index == selected))
            if #cells == columns or index == limit then
                table.insert(rows, ui.row({ gap = 4 }, cells))
                cells = {}
            end
        else
            if item.heading then
                table.insert(rows, ui.label({ key = item.heading, text = item.heading, color = "primary", fontSize = 13 }))
            end
            table.insert(rows, resultRow(item, index == selected))
        end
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

    local top = dashboard and sectionTitle("All applications", profile.appIconsOnly, "setAppIconsOnly") or searchInput()
    local results = ui.scroll({
        key = "results", flexGrow = 1, gap = 4, onScroll = scrolled,
        revealKey = matches[selected] and matches[selected].key,
    }, rows)
    if dashboard then return sectionCard("list", top, results, nil, 1) end
    return ui.column({ key = "list", flexGrow = 1, gap = 12 }, { top, results })
end

local function noMatches()
    return ui.label({ text = "No matches", color = "on_surface_variant", fontSize = 13 })
end

local function pinGrid()
    local apps = usage.filterApps(pins, scores)
    if #apps == 0 then return noMatches() end
    local rows, cells = {}, {}
    local icons = profile.pinIconsOnly
    local columns = gridColumns(icons)
    local pinLimit = columns * pinRows
    for index = 1, math.min(pinLimit, #apps) do
        local app = apps[index]
        table.insert(cells, appTile(app, "pin:" .. app.id, icons, false))
        if #cells == columns or index == #apps then
            table.insert(rows, ui.row({ gap = 4 }, cells))
            cells = {}
        end
    end
    local visibleRows = math.min(#rows, dashboardHeight >= 900 and 2 or 1)
    return ui.column({ key = "pins", height = visibleRows * (icons and 44 or 64) }, {
        ui.scroll({
            flexGrow = 1,
            onScroll = function(offset, maximum)
                if pinLimit < #apps and tonumber(maximum) - tonumber(offset) < 60 then
                    pinRows += 2
                    render()
                end
            end,
        }, rows),
    })
end

local movingId

-- Run the action against the card's ID without first changing focus.
local function windowAction(command, action)
    local started = noctalia.runAsync(command, function(result)
        if result.exitCode ~= 0 then
            failure = "Could not " .. action .. " window"
            render()
        end
    end)
    if not started then
        failure = "Could not start window " .. action .. " command"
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

local hoverEnabled = noctalia.getConfig("hover_previews")

local function windowLayout()
    if allWindows[1] then return allWindows[1].layout or "flat" end
    local default = noctalia.getConfig("window_layout")
    if default == "auto" then default = noctalia.getConfig("group_windows") and "workspace" or "flat" end
    return usage.preference(profile, "window_layout", default)
end

local GRIP = 24
local dragType = "dashboard-window"

-- Layer drag support is a custom Noctalia feature without a runtime capability flag.
local function canDrag(group)
    return not passive and not movingId and not showingHelp and group and group.targets and group.targets[1]
        and noctalia.compositor.name() == "umbriel" and noctalia.getConfig("drag_windows")
end

-- Both the chooser and drops resolve workspace IDs again before issuing the move.
local function moveWindow(id, workspace)
    local target = usage.moveDestination(openWindows[1], id, workspace)
    if movingId then
        movingId = nil
        render()
    end
    if target then windowAction(compositor.moveCommand(id, target), "move") end
end

local draggingId

-- Only change the header so the source stays mounted and retains pointer capture.
local function onWindowDragStart(id)
    if not canDrag(openWindows[1]) then return end
    draggingId = id
    render()
end

-- A named handler survives re-renders, including removal of the dragged card.
local function onWindowDragEnd(id)
    if draggingId ~= id then return end
    draggingId = nil
    render()
end

-- During a drag the destinations can use the space normally taken by toolbar buttons.
local function dropTargets(group)
    local zones = {}
    local available = cardWidth() - (draggingId and 160 or 580)
    local width = math.min(draggingId and 280 or 120, math.floor(available / #group.targets) - 4)
    for _, target in ipairs(group.targets) do
        table.insert(zones, ui.dropZone({
            key = target.workspace, accepts = { dragType }, value = target.workspace, onDrop = moveWindow,
            width = width, height = draggingId and 32 or 28, align = "center", justify = "center",
            radius = 7, border = "primary/0.55", borderWidth = 1, fill = "primary/0.08",
        }, { ui.label({ text = target.focused and "Drop here" or target.output,
            maxWidth = width - 6, maxLines = 1, fontSize = 12, color = "primary" }) }))
    end
    return ui.row({ flexGrow = 1, gap = 4, justify = "center" }, zones)
end

-- Build the overview controls and optional help content.
local function overviewHeader(layout)
    local count = 0
    for _, group in ipairs(openWindows) do count += #group.cards end
    local group = openWindows[1]
    local middle = styles.rule(dashboardStyle)
    if canDrag(group) then
        if draggingId then
            return ui.row({ align = "center", gap = 8 }, { heading("Move window"), dropTargets(group) })
        elseif noctalia.getConfig("always_show_drop_targets") then
            middle = dropTargets(group)
        end
    end
    local controls = {}
    local function segment()
        return ui.row({ align = "center", gap = 2, paddingH = 3, radius = 9, fill = dashboardStyle.segment }, controls)
    end
    local help = { window_layout = {}, window_style = {} }
    local function option(key, current, value, glyph, tooltip)
        if showingHelp then
            table.insert(help[key], helpLine(glyph, tooltip, current == value))
        end
        table.insert(controls, ui.button({
            key = key .. ":" .. value, glyph = glyph, tooltip = tooltip, controlSize = "sm",
            variant = current == value and "primary" or "ghost",
            onClick = function()
                noctalia.state.set("overviewPreference", { key = key, value = value })
            end,
        }))
    end
    option("window_layout", layout, "flat", "layout-grid", "Show all windows in one grid")
    option("window_layout", layout, "workspace", "layout-list", "Group by workspace")
    option("window_layout", layout, "columns", "layout-columns", "Show monitors side by side")
    option("window_layout", layout, "rows", "layout-rows", "Stack monitors vertically")
    local layouts = segment()
    controls = {}
    local style = windowStyle()
    option("window_style", style, "auto", "wand", "Use the layout’s default style")
    option("window_style", style, "icons", "apps", "Icons only · Flat labels each icon’s monitor")
    option("window_style", style, "compact", "list", "Show small icons and window titles")
    option("window_style", style, "details", "list-details", "Show titles with location or app details")
    option("window_style", style, "preview", "photo", "Preview window snapshots with grim")
    local header = ui.row({ align = "center", gap = 8 }, {
        windowHeading("Open windows", count), groupingButton({}), middle,
        layouts, segment(),
    })
    if not showingHelp then return header end
    table.insert(help.window_layout, helpLine("photo", hoverEnabled and "Hover a window for a larger preview"
        or "Enable hover previews in Settings", hoverEnabled))
    table.insert(help.window_layout, helpLine("x", "Hover an individual window and click × to close it."))
    local guide = ui.column({ key = "window-guide", padding = 6, radius = 8, fill = dashboardStyle.segment }, {
        ui.row({ gap = 12 }, {
            ui.column({ flexGrow = 1 }, help.window_layout),
            ui.column({ flexGrow = 1 }, help.window_style),
        }),
        helpLine("stack", "Group by application. Right-click a section’s stack to follow the global setting.", groupsApps({})),
    })
    return header, guide
end

local function groupHeader(group)
    return ui.row({ height = 34, gap = 6, align = "center" }, {
        windowHeading(group.label, #group.cards), groupingButton(group),
    })
end

local function outputStickers()
    local names = {}
    for name in pairs(areas) do table.insert(names, name) end
    if #names < 2 then return nil end
    table.sort(names)
    local colors = { "#2159A5", "#16704C", "#A24513", "#7342A8" }
    local stickers = {}
    for i, name in ipairs(names) do
        local short = name:gsub("^HDMI%-A%-", "HDM"):gsub("%-", "")
        if #short > 5 then short = "M" .. i end
        stickers[name] = { text = short, fill = colors[(i - 1) % #colors + 1] }
    end
    return stickers
end

local function stickerIcon(icon, sticker)
    -- Draw the pill last, overlapping only the icon's upper-right corner.
    return ui.row({ align = "start", gap = -10 }, {
        ui.column({ height = 34, justify = "end" }, { icon }),
        ui.row({ height = 14, paddingH = 3, radius = 6, align = "center", fill = sticker.fill }, {
            ui.label({ text = sticker.text, color = "#FFFFFF", fontSize = 9, fontWeight = "bold" }),
        }),
    })
end

local previewPaths, previewIds, requested = {}, {}, ""

local hoverId, hoverDeadline, hoverCard, overClose

-- The card and its corner share a preview, but only the corner highlights red.
function onWindowHover(state, key)
    local close = key:sub(1, 6) == "close:"
    local id = close and key:sub(7) or key
    if state == "true" then
        if passive or not visible or draggingId or (hoverId == id and overClose == close) then return end
        if hoverId ~= id then hoverDeadline = hoverEnabled and (noctalia.nowMs() + 300) or nil end
        hoverId, overClose = id, close
    elseif hoverId == id and overClose == close then
        hoverId, hoverDeadline, overClose = nil, nil, nil
    else
        return
    end
    render()
end

-- Keep the corner outside the drag source and require a direct hover before closing.
local function withCloseButton(body, id, width, height)
    local children = { body }
    if hoverId == id and not draggingId then
        table.insert(children, ui.row({
            key = "close:" .. id, width = 20, height = 20, radius = dashboardStyle.radius or 10,
            align = "center", justify = "center", fill = "surface", tooltip = "Close window",
            onHover = "onWindowHover",
            onClick = function()
                if hoverId ~= id or not overClose or passive or not visible or draggingId then return end
                local command = compositor.closeCommand(id)
                if command then windowAction(command, "close") end
            end,
        }, { ui.glyph({ name = "x", size = 16, color = overClose and "error" or "on_surface" }) }))
    end
    return ui.column({ key = "card:" .. id, width = width, height = height, gap = -height, align = "end" }, children)
end

local hoverSizes = {
    small = { width = 306, height = 164 },
    medium = { width = 420, height = 236 },
    large = { width = 560, height = 315 },
}
local hoverSize = hoverSizes[noctalia.getConfig("hover_preview_size")] or hoverSizes.small
local hoverFooter = 52
local windowGridHeight = 0

local function hoverPanel(window, width, height)
    local imageWidth, imageHeight = width - 14, height - 38
    local path = previewPaths[window.id]
    local app = byId[window.app]
    return ui.column({
        key = "hover-preview", width = width, height = height, padding = 6, gap = 4,
        align = "center", fill = "surface", radius = 12, border = "primary", borderWidth = 1,
    }, {
        ui.row({ width = imageWidth, height = imageHeight, align = "center", justify = "center" }, {
            path and ui.image({ path = path, width = imageWidth, height = imageHeight, fit = "contain" })
                or appIcon(app, "on_surface", 40),
        }),
        ui.label({ text = (window.title or (app and app.name) or window.fallback) .. " · " .. window.location,
            maxLines = 1, maxWidth = width - 16, fontSize = 12, color = "on_surface" }),
    })
end

local function previewCard(window, title, icon, width)
    if #previewIds < 12 and window.id and window.id ~= "" then table.insert(previewIds, window.id) end
    local path = previewPaths[window.id]
    return {
        ui.row({ width = 102, height = 68, radius = 6, fill = dashboardStyle.segment, align = "center", justify = "center" }, {
            path and ui.image({ path = path, width = 102, height = 68, fit = "contain" }) or icon,
        }),
        ui.column({ gap = 4 }, {
            ui.label({ text = title, maxLines = 1, maxWidth = width - 136, color = "on_surface" }),
            ui.label({ text = window.location, fontSize = 12, maxLines = 1, maxWidth = width - 136, color = "on_surface_variant" }),
        }),
    }
end

-- Use the same payload and lifecycle for whole cards and separate handles.
local function windowDragSource(input, children)
    input.dragType = dragType
    input.payload = input.key
    if not noctalia.getConfig("always_show_drop_targets") then
        input.onDragStart = "onWindowDragStart"
        input.onDragEnd = "onWindowDragEnd"
    end
    return ui.dragSource(input, children)
end

-- Build rows of application groups and individual window controls.
local function appendWindowCards(rows, group, columns, width, style, rowHeight)
    local cards = group.cards
    local states
    if groupsApps(group) then
        local key = (group.scope or "flat") .. ":" .. (group.scopeId or "")
        states = expanded[key] or {}
        expanded[key] = states
        cards = usage.applicationCards(cards, states)
    end
    local drag = canDrag(group)
    local handles = drag and noctalia.getConfig("use_drag_handles")
    local stickers = style == "icons" and not group.label and outputStickers()
    if style == "icons" then
        local cellWidth = states and 74 or (stickers and 54 or 40)
        if handles then cellWidth += GRIP end
        columns = math.max(1, math.floor((width + 6) / (cellWidth + 6)))
        width = cellWidth
    end
    local cells = {}
    for index, window in ipairs(cards) do
        local grip = handles and window.movable and not window.members
        local bodyWidth = grip and width - GRIP or width
        local app = byId[window.app]
        local title = window.title or (app and app.name) or window.fallback
        local icon = appIcon(app, "on_surface", style == "compact" and 20 or 28)
        local output = window.output
        if stickers and window.members then
            output = window.members[1].output
            for _, member in ipairs(window.members) do
                if member.output ~= output then
                    output = nil
                    break
                end
            end
        end
        local sticker = stickers and stickers[output]
        local content = { sticker and stickerIcon(icon, sticker) or icon }
        local tooltip
        if window.members then
            local open = states[window.id]
            local count = tostring(#window.members)
            tooltip = (open and "Collapse " or "Expand ") .. title .. " (" .. count .. ")"
            if sticker then tooltip ..= " · " .. output end
            if style ~= "icons" then
                table.insert(content, ui.label({ text = title, color = "on_surface", maxLines = 1, maxWidth = width - 130 }))
                table.insert(content, ui.spacer({ flexGrow = 1 }))
                table.insert(content, ui.glyph({ name = open and "chevron-down" or "chevron-right", size = 16, color = "primary" }))
            end
            table.insert(content, ui.label({ text = count, fontSize = 12, color = "primary" }))
        elseif style == "preview" then
            content = previewCard(window, title, icon, bodyWidth)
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
            local text = { ui.label({ text = caption, maxLines = 1, maxWidth = bodyWidth - 60, color = "on_surface" }) }
            if detail then
                table.insert(text, ui.label({
                    text = detail, maxLines = 1, maxWidth = bodyWidth - 60, fontSize = 12, color = "on_surface_variant",
                }))
            end
            table.insert(content, ui.column({ gap = 2 }, text))
        end
        local canHover = not passive and not window.members and window.id and window.id ~= ""
        if canHover and hoverId == window.id then hoverCard = window end
        local input = {
            key = window.id, width = bodyWidth, height = rowHeight - 4,
            onHover = canHover and "onWindowHover" or nil,
            tooltip = tooltip or (title .. " · " .. window.location),
            onClick = function()
                if window.members then
                    states[window.id] = not states[window.id]
                    render()
                else
                    windowAction(compositor.focusCommand(window.id), "focus")
                end
            end,
        }
        local card = {
            width = bodyWidth, height = rowHeight - 4, gap = 8, align = "center",
            paddingH = style == "icons" and 0 or 10, justify = style == "icons" and "center" or nil,
            radius = dashboardStyle.radius or 10, border = "on_surface/0.15", borderWidth = 1,
        }
        local body
        if not passive and window.movable and not window.members and group.targets and group.targets[1] then
            input.tooltip ..= " · Right-click to move"
            input.onRightClick = function()
                movingId = window.id
                render()
            end
            if drag and not grip then
                -- The source owns all input, including the card's only tab stop.
                input.focusable = true
                input.tooltip ..= " · Drag to move"
                body = windowDragSource(input, { ui.row(card, content) })
            else
                -- Older drag sources cannot handle right-click or hover themselves.
                input.variant = "ghost"
                body = ui.column({ key = window.id, width = bodyWidth, height = input.height, gap = -input.height }, {
                    ui.row(card, content), ui.button(input),
                })
            end
        else
            for key, value in pairs(input) do card[key] = value end
            body = ui.row(card, content)
        end
        if canHover then body = withCloseButton(body, window.id, bodyWidth, input.height) end
        if grip then
            body = ui.row({ key = window.id, width = width, height = input.height }, {
                body, windowDragSource({
                    key = window.id, previewAncestor = 1, width = GRIP, height = input.height,
                    align = "center", justify = "center", onClick = input.onClick,
                    tooltip = "Drag to a destination in Open windows",
                }, { ui.glyph({ name = "menu-2", size = 16, color = "on_surface_variant" }) }),
            })
        end
        table.insert(cells, body)
        if #cells == columns or index == #cards then
            table.insert(rows, ui.row({ gap = 6, height = rowHeight }, cells))
            cells = {}
        end
    end
end

-- Leave room for scroll container padding even when only one row is visible.
local WINDOW_SCROLL_INSET = 8

local function outputColumns(width, style, rowHeight, gridHeight)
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
    windowGridHeight = gridHeight(longest, { 34 })
    return ui.row({ key = "output-columns", height = windowGridHeight, gap = 6 }, columns)
end

-- Replace the grid temporarily so the chooser fits even with one visible row.
local function moveRows(group, window, rowHeight)
    local cells = {
        ui.label({ text = "Move: " .. (window.title or window.fallback), maxLines = 1, maxWidth = 190 }),
        ui.button({ text = "Cancel", controlSize = "sm", onClick = function()
            movingId = nil
            render()
        end }),
    }
    local rows = {}
    for _, target in ipairs(group.targets) do
        if target.workspace ~= window.workspace then
            if #cells == 4 then
                table.insert(rows, ui.row({ height = rowHeight, align = "center", gap = 8 }, cells))
                cells = {}
            end
            table.insert(cells, ui.button({
                key = target.output, text = target.focused and "Move here" or target.output,
                variant = target.focused and "primary" or "outline", controlSize = "sm",
                onClick = function() moveWindow(window.id, target.workspace) end,
            }))
        end
    end
    table.insert(rows, ui.row({ height = rowHeight, align = "center", gap = 8 }, cells))
    return rows
end

-- Size the window grid or move chooser within the dashboard's remaining budget.
local function windowGrid(layout, minimum, budget)
    local rows = {}
    local available = cardWidth() + 6
    local grouped = layout ~= "flat"
    local style = windowStyle()
    local details = style == "details" or (style == "auto" and not grouped)
    local rowHeight = style == "preview" and 84 or (details and 58 or 40)
    local maximum = noctalia.getConfig("window_max_rows")
    local function gridHeight(count, headings)
        return usage.windowGridHeight(count, minimum, maximum, rowHeight, headings,
            budget - WINDOW_SCROLL_INSET) + WINDOW_SCROLL_INSET
    end
    if movingId then
        local group = openWindows[1]
        if group and group.targets then
            for _, window in ipairs(group.cards) do
                if window.id == movingId and window.movable then
                    rows = moveRows(group, window, rowHeight)
                    windowGridHeight = gridHeight(#rows, {})
                    return ui.column({ key = "window-move", height = windowGridHeight }, {
                        ui.scroll({ flexGrow = 1 }, rows),
                    })
                end
            end
        end
        movingId = nil
    end
    if #openWindows == 0 then
        if minimum == 0 then return noMatches() end
        windowGridHeight = gridHeight(0, {})
        local message = #allWindows > 0 and noMatches() or ui.label({ text = "No open windows", color = "on_surface_variant" })
        return ui.column({ key = "empty-windows", height = windowGridHeight }, { message })
    end
    local columns = math.floor(available / 250)
    if layout == "columns" and #openWindows <= columns then
        return outputColumns(math.floor(available / #openWindows) - 6, style, rowHeight, gridHeight)
    end
    local width = style == "icons" and available - 6 or math.floor(available / columns) - 6
    local headings, cardRows = {}, 0
    for _, group in ipairs(openWindows) do
        if group.label then
            headings[cardRows + 1] = 34
            table.insert(rows, groupHeader(group))
        end
        local before = #rows
        appendWindowCards(rows, group, columns, width, style, rowHeight)
        cardRows += #rows - before
    end
    windowGridHeight = gridHeight(cardRows, headings)
    return ui.column({ key = "windows", height = windowGridHeight }, {
        ui.scroll({ flexGrow = 1 }, rows),
    })
end

local function usageCard(title, apps, detail, width)
    if showingHelp then
        local text = detail == lastOpened and "Last opened first, based on tracked launches."
            or "Ranked by the number of tracked launches."
        return sectionCard(title, sectionTitle(title), helpLine("history", text), width)
    end
    apps = usage.filterApps(apps, scores)
    local rows = {}
    if #apps == 0 then table.insert(rows, noMatches()) end
    for _, app in ipairs(apps) do
        table.insert(rows, ui.row({
            key = app.id, height = 36, align = "center", gap = 8, onClick = function() launch(app) end,
        }, {
            appIcon(app, "on_surface"),
            ui.label({ text = app.name, maxLines = 1, maxWidth = width - 176, color = "on_surface" }),
            ui.spacer({ flexGrow = 1 }),
            ui.label({ text = detail(profile.stats[app.id]), fontSize = 12, color = "on_surface_variant" }),
            pinButton(app, 30),
        }))
    end
    return sectionCard(title, sectionTitle(title), ui.scroll({ flexGrow = 1 }, rows), width)
end

-- Keep the footer height fixed so the capsule doesn't move the grid or hover previews.
local function shortcutFooter()
    local items = {}
    local capsule = footerFill and (showingHelp or not failure)
    local function shortcut(keys, action)
        -- Bold keys replace the individual key outlines inside the capsule.
        local keyLabel = ui.label({ text = keys, fontSize = 12, color = "on_surface",
            fontWeight = capsule and "bold" or nil })
        table.insert(items, ui.row({ align = "center", gap = 6 }, {
            capsule and keyLabel or ui.row({ paddingH = 7, height = 22, align = "center", radius = dashboardStyle.radius or 5,
                fill = dashboardStyle.keyFill, border = dashboardStyle.keyBorder, borderWidth = 1 }, { keyLabel }),
            ui.label({ text = action, fontSize = 12, color = capsule and "on_surface" or "on_surface_variant" }),
        }))
    end
    if showingHelp then
        shortcut("Search", "Filter apps and window titles")
        shortcut("Enter", "Launch selected app")
        shortcut("Esc", "Exit help")
    elseif failure then
        table.insert(items, ui.label({ text = failure, color = "error", fontSize = 13 }))
    else
        shortcut("↑ ↓", "Select")
        shortcut("Ctrl+P/N", "Previous/next")
        shortcut("Enter", "Open")
        shortcut("Ctrl+Shift+P", "Pin")
        shortcut("Esc", "Clear")
    end
    if capsule then
        return ui.row({ key = "shortcuts", height = 32, justify = "center", align = "center" }, {
            ui.row({ height = 32, paddingH = 16, gap = 16, align = "center",
                fill = footerFill, radius = dashboardStyle.radius or 16 }, items),
        })
    end
    return ui.row({
        key = "shortcuts", height = 32, align = "center", justify = "center", gap = 16,
        fill = dashboardStyle.toolbar, radius = dashboardStyle.radius or 12, border = dashboardStyle.border, borderWidth = 1,
    }, items)
end

render = function()
    if not visible then
        layer.setNeedsFrameTick(false)
        layer.render(ui.spacer({ flexGrow = 1 }))
        return
    end
    if searchKey and not passive and (savedQuery ~= query or savedSelection ~= selected) then
        savedQuery, savedSelection = query, selected
        noctalia.state.set(searchKey, { query = query, selected = selected })
    end
    lookups, pendingIcons = 0, false
    styleName = usage.preference(profile, "dashboard_style", noctalia.getConfig("dashboard_style"))
    dashboardStyle = styles.get(styleName)
    if not dashboard then showingHelp = false end
    local content = { header(dashboard and (showingHelp and toolbarGuide() or searchInput())) }
    if dashboard and #pins > 0 then
        local title = sectionTitle("Pinned", profile.pinIconsOnly, "setPinIconsOnly")
        local body = showingHelp and gridGuide(profile.pinIconsOnly, "Click a favorite to launch it. Use the corner pin to remove it.") or pinGrid()
        table.insert(content, sectionCard("pinned", title, body))
    end
    local usageRows = math.min(math.max(#recent, #frequent), math.clamp(math.floor((dashboardHeight - 500) / 100), 1, 5))
    local usageHeight = usageRows > 0 and (46 + 36 * usageRows) or 0
    local showApps = not dashboard or noctalia.getConfig("show_all") or query ~= ""
    previewIds, hoverCard, windowGridHeight = {}, nil, 0
    if not dashboard or showingHelp or #allWindows == 0 then movingId = nil end
    local minimum = noctalia.getConfig("window_min_rows")
    local pinSpace = #pins == 0 and 0 or (dashboardHeight >= 900 and 194 or 130)
    local hoverSpace = dashboardHeight - hoverFooter - 130 - pinSpace
    if dashboard and noctalia.getConfig("show_windows") and (#allWindows > 0 or minimum > 0) then
        -- Reserve toolbar, footer, overview heading, gaps and one full app row.
        local gap = dashboardHeight >= 720 and 10 or 5
        local budget = dashboardHeight - 160 - 3 * gap - (showApps and 110 or 0)
        if usageHeight > 0 then budget -= usageHeight + gap end
        if #pins > 0 then
            local pinHeight = (dashboardHeight >= 900 and 2 or 1) * (profile.pinIconsOnly and 44 or 64)
            budget -= 46 + pinHeight + gap
        end
        if hoverEnabled then budget = math.min(budget, hoverSpace - hoverSizes.small.height) end
        local layout = windowLayout()
        local title, guide = overviewHeader(layout)
        table.insert(content, sectionCard("overview", title, guide or windowGrid(layout, minimum, budget)))
    end
    -- Revalidate against the rendered cards after filtering, grouping or entering Help.
    if not hoverCard then hoverId, hoverDeadline, overClose = nil, nil, nil end
    local showHover = hoverEnabled and hoverCard and not hoverDeadline
    if showHover and windowStyle() ~= "preview" then previewIds = { hoverId } end
    -- Only request snapshots for individual cards, never for collapsed groups or Help.
    local signature = table.concat(previewIds, "\n")
    if not passive and requested ~= signature then
        requested = signature
        noctalia.state.set("previewRequest", { output = outputName, ids = previewIds })
    end
    if dashboard and (#recent > 0 or #frequent > 0) then
        local cards = {}
        local width = dashboardWidth - 2 * OUTER_PAD
        if #recent > 0 and #frequent > 0 then width = math.floor((width - 10) / 2) end
        if #recent > 0 then table.insert(cards, usageCard("Recently opened", recent, lastOpened, width)) end
        if #frequent > 0 then table.insert(cards, usageCard("Most opened", frequent, openCount, width)) end
        table.insert(content, ui.row({ key = "columns", height = showingHelp and 82 or usageHeight, gap = 10 }, cards))
    end
    if showApps then
        table.insert(content, appList())
    else
        table.insert(content, ui.spacer({ flexGrow = 1 }))
    end
    table.insert(content, dashboard and shortcutFooter() or ui.label({
        text = failure or "↑ ↓ or Ctrl+P/N select · Enter opens · Ctrl+Shift+P pin · Esc clears",
        color = failure and "error" or "on_surface_variant", fontSize = 13, maxLines = 1, maxWidth = 446,
    }))
    local panel = ui.column({
        width = dashboard and dashboardWidth or 490, height = dashboard and dashboardHeight or 500,
        padding = dashboard and OUTER_PAD or 22, gap = dashboard and (dashboardHeight >= 720 and 10 or 5) or 12,
        fill = background, radius = dashboard and (profile.maximized and 0 or dashboardStyle.radius) or 20,
    }, content)
    if dashboard and hoverEnabled then
        -- Overlap the lower dashboard without moving the grid or replacing its hover targets.
        local children = { panel }
        local available = hoverSpace - windowGridHeight
        local height = math.min(hoverSize.height, math.max(hoverSizes.small.height, available))
        local width = math.floor(hoverSize.width * height / hoverSize.height)
        if showHover then table.insert(children, hoverPanel(hoverCard, width, height)) end
        panel = ui.column({ height = dashboardHeight, gap = -(height + hoverFooter), align = "center" }, children)
    end
    local opacity = passive and noctalia.getConfig("visibility") == "dim"
        and noctalia.getConfig("unfocused_opacity") / 100 or 1
    layer.render(ui.column({ flexGrow = 1, align = "center", justify = "center", opacity = opacity }, { panel }))
    layer.setNeedsFrameTick(pendingIcons or hoverDeadline ~= nil)
end

function onFrameTick()
    if hoverDeadline and noctalia.nowMs() >= hoverDeadline then
        hoverDeadline = nil
        render()
    elseif pendingIcons then
        render()
    end
end

-- Dismiss transient controls before clearing the search.
function onKey(chord, pressed, repeated)
    if not pressed or passive or not visible then return end
    if movingId and chord == "Escape" then
        movingId = nil
        render()
        return
    end
    if showingHelp then
        if chord == "Escape" and not repeated then
            showingHelp, confirming = false, false
            render()
        end
        return
    end
    if chord == "ctrl+shift+p" then
        if not repeated and matches[selected] then togglePin(matches[selected].app) end
        return
    elseif chord == "Escape" then
        if repeated then return end
        if choosingStyle then
            choosingStyle = false
            searchId += 1
            render()
            return
        end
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

local function refresh(resetSelection)
    local current = not resetSelection and matches[selected]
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

-- Refresh appearance and results when plugin settings change.
function onConfigChanged()
    background, footerFill = dashboardFills()
    refresh()
end

noctalia.state.watch("openWindows", function(value)
    allWindows = value
    if dashboard then
        filterWindows()
        render()
    end
end)

noctalia.state.watch("profile", function(value)
    local sortChanged = dashboard and query == "" and profile.appSort ~= value.appSort
    profile = value
    refresh(sortChanged)
end)

noctalia.state.watch("areas", function(value)
    local before, after = areas[outputName] or {}, value[outputName] or {}
    local previous = areas
    areas = value
    if before.width ~= after.width or before.height ~= after.height then return refresh() end
    for name in pairs(previous) do if not areas[name] then return render() end end
    for name in pairs(areas) do if not previous[name] then return render() end end
end)

local function restoreSearch()
    local saved = searchKey and noctalia.state.get(searchKey) or {}
    query = saved.query or ""
    filter()
    selected = math.min(saved.selected or 1, math.max(1, #matches))
    resultLimit = math.max(resultLimit, selected)
    savedQuery, savedSelection = query, selected
end

local function loadCatalog(value)
    catalog = value
    byId = {}
    for _, app in ipairs(catalog and catalog.apps or {}) do byId[app.id] = app end
    updateSections()
    restoreSearch()
    render()
end

-- Only leaving an empty workspace resets its input; focus transfers retain the keyed UI tree.
local function watchPersistentViews()
    local views = noctalia.state.get("persistentViews") or {}
    local workspace = views.workspaces and views.workspaces[outputName]
    if views.workspaces then
        visible, passive = workspace ~= nil, views.active ~= outputName
    end
    noctalia.state.watch("persistentViews", function(nextViews)
        if not nextViews.workspaces then return end -- The service is retiring this layer.
        local id = nextViews.workspaces[outputName]
        local inactive = nextViews.active ~= outputName
        if workspace == id and passive == inactive and visible == (id ~= nil) then return end
        if workspace ~= nil and workspace ~= id then
            query, savedQuery, savedSelection = "", "", 1
            searchId += 1
            showingHelp, choosingStyle, confirming, expanded = false, false, false, {}
            filter()
        end
        if inactive or workspace ~= id then
            movingId, draggingId, hoveredPin = nil, nil, nil
            hoverId, hoverDeadline, overClose, previewPaths, requested = nil, nil, nil, {}, ""
        end
        workspace, passive, visible = id, inactive, id ~= nil
        render()
    end)
end

-- Legacy passive instances stay click-through; the main layer can also switch roles in place.
local function start(isPassive)
    passive = isPassive
    focusSearch = not isPassive
    if passive then
        local workspace = (noctalia.state.get("passiveOutputs") or {})[outputName]
        visible = workspace ~= nil
        noctalia.state.watch("passiveOutputs", function(outputs)
            if outputs[outputName] == workspace then return end
            workspace = outputs[outputName]
            visible = workspace ~= nil
            if visible then restoreSearch() end
            render()
        end)
    else
        if noctalia.layer.supportsInteractiveOutput and compositor.canKeepAlive and searchKey then
            watchPersistentViews()
        end
        noctalia.state.watch("previewPaths", function(value)
            if passive or not visible then return end
            previewPaths = value or {}
            if requested ~= "" then render() end
        end)
    end
    noctalia.state.watch("catalog", loadCatalog)
    loadCatalog(noctalia.state.get("catalog"))
end

return {
    start = start, onFrameTick = onFrameTick, onConfigChanged = onConfigChanged,
    onKey = onKey, onPinHover = onPinHover, onWindowHover = onWindowHover,
    onWindowDragStart = onWindowDragStart, onWindowDragEnd = onWindowDragEnd,
}
