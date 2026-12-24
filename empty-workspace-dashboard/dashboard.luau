local compositor = require("./compositor.luau")
local usage = require("./usage.luau")
local styles = require("./styles.luau")
local compact = require("./compact.luau")
local dashboardLayout = require("./dashboard_layout.luau")
local windows = require("./windows.luau")
local dock = require("./dock.luau")
local launchpad = require("./launchpad.luau")
local overview = require("./overview.luau")
local controls = { choosingStyle = false, choosingLayout = false, showingHelp = false }
local profile = noctalia.state.get("profile") or usage.restore(nil)
local BATCH_SIZE = 8
local resultLimit = BATCH_SIZE
local DASH_WIDTH, DASH_HEIGHT = 840, 600
-- The patched host only exposes the connector during layer initialization.
local outputName = layer.outputName()
local passive, visible = false, true
local focusSearch = false
local areas = noctalia.state.get("areas") or {}
local allWindows = noctalia.state.get("openWindows") or {}
local openWindows = allWindows
local scores
local layout = "compact"
local dashboardWidth, dashboardHeight = DASH_WIDTH, DASH_HEIGHT
local pins, recent, frequent = {}, {}, {}
local openingStickers = nil
local catalog
local byId = {}
local matches = {}
local windowMatches, windowIndex, windowFilters
local query = ""
local selected = 1
local sessionKey = outputName and ("search:" .. outputName)
local saved = {}
local searchId = 0
local failure
local launching = false
local lastLaunch = 0
local render
local desktop = require("./desktop.luau").new(function() render() end)

local function showingDesktop()
    return layout == "overview" and controls.overviewTab == "desktop"
end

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

-- Resolve the layout for this output and gather the enabled app sections.
local function updateSections()
    local area = areas[outputName]
    layout = usage.effectiveLayout(profile.layout, area)
    if layout ~= "compact" then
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
    -- Overview uses its own fixed cutoff instead of the Dashboard card limit.
    openingStickers = layout == "overview" and usage.openingStickers(apps, profile.stats) or nil
    frequent = layout ~= "overview" and noctalia.getConfig("show_frequent")
        and usage.ranked(apps, profile.stats, true, noctalia.getConfig("frequent_limit")) or {}
end

local function lastOpened(entry) return relativeTime(entry.lastOpened) end
local function openCount(entry) return entry.count .. "×" end

-- Overview's Apps view shares Launchpad's large tiles and dock.
local function usesDock()
    return layout == "launchpad" or layout == "overview"
end

-- Use the same grid density for rendering and scroll batches.
local function gridColumns(icons)
    if usesDock() then return launchpad.gridColumns(dashboardWidth) end
    return dashboardLayout.gridColumns(dashboardWidth, icons)
end

local function filterWindows()
    openWindows = usage.filterWindows(allWindows, scores, function(text)
        return noctalia.fuzzyScore(query, text)
    end)
end

-- Build the first page and rank matches for the effective layout.
local function filter()
    local icons = profile.appIconsOnly
    local rowHeight = usesDock() and launchpad.rowHeight or (icons and 44 or 64)
    resultLimit = layout == "compact" and BATCH_SIZE or gridColumns(icons) * math.ceil(dashboardHeight / rowHeight)
    scores = nil
    if query == "" then openWindows = allWindows end
    selected = 1
    failure = nil
    matches = {}
    local apps = catalog and catalog.apps or {}
    if query == "" then
        if layout == "compact" then
            section("Pinned", pins)
            section("Recently opened", recent, lastOpened)
            section("Most opened", frequent, openCount)
        end
        if noctalia.getConfig("show_all") then
            if layout ~= "compact" then apps = usage.sortedApps(apps, profile.stats, profile.appSort) end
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
    if layout == "dashboard" or layout == "overview" then filterWindows() end
    section("", results)
end

-- Pass newWindow only for explicit dock requests; normal activation is the default.
local function launch(app, newWindow)
    local now = noctalia.nowMs()
    if not app or launching or now - lastLaunch < 1000 then return end
    launching = true
    failure = nil
    local function failed()
        launching = false
        failure = "Could not open " .. app.name
        render()
    end

    local action = newWindow and "new-window" or "launch"
    local argv = { "/usr/bin/python3", noctalia.pluginDir() .. "/apps.py", action, app.id }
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

-- Request insertion on the indicated side of a visible dock pin, not a page index.
local function movePin(source, anchor, side)
    noctalia.state.set("movePin", { source = source, anchor = anchor, side = side })
end

local hoveredPin
function onPinHover(state, id)
    hoveredPin = state == "true" and id or nil
    render()
end

-- The grid and both cards share the list's icon lookup budget and cache.
local lookups, pendingIcons

-- Reserve time for catalog and preview updates. Nil defers a lookup; false is a miss.
local function lookupIcon(name, size)
    if lookups >= 4 then
        pendingIcons = true
        return nil
    end
    lookups = lookups + 1
    return noctalia.appIconPath(name, size) or false
end

-- Render cached app icons at the resolution required by the current layout.
local function appIcon(app, color, size)
    size = size or 28
    -- Avoid upscaling cached list icons in Launchpad's larger tiles.
    local large = usesDock()
    local cache = large and "largeIconPath" or "iconPath"
    if app and app[cache] == nil then
        app[cache] = lookupIcon(app.icon, large and 64 or 28)
    end
    return app and app[cache] and ui.image({ path = app[cache], width = size, height = size, fit = "contain" })
        or ui.glyph({ name = "apps", size = large and size or math.min(size, 24), color = color })
end

-- Resolve icons in small batches to stay within the Luau callback budget.
local function scrolled(offset, maximum)
    if resultLimit < #matches and tonumber(maximum) - tonumber(offset) < 60 then
        local batch = layout == "compact" and BATCH_SIZE or gridColumns(profile.appIconsOnly) * 2
        resultLimit = resultLimit + batch
        render()
    end
end

-- Noctalia applies focus only at creation. Typing returns from dock actions to grid search.
local function searchInput()
    return ui.input({
        key = "search-" .. searchId, value = query, focus = focusSearch, flexGrow = layout ~= "compact" and 1 or nil,
        placeholder = showingDesktop() and noctalia.tr("desktop.search")
            or (layout == "dashboard" or layout == "overview") and "Search applications and windows…" or "Search applications…",
        onChange = function(text)
            controls.dockGroup, controls.windowId, controls.windowMenu = nil, nil, nil
            query = text
            filter()
            render()
        end,
        onSubmit = function()
            if showingDesktop() then
                desktop.submit()
            elseif windowMatches then
                local card = windowMatches[windowIndex]
                if card then windows.focus(card.id) end
            elseif matches[selected] then
                launch(matches[selected].app)
            end
        end,
    })
end

-- Recreate the input after pointer actions to restore keyboard focus.
local function refocus()
    searchId = searchId + 1
end

-- Recreate the uncontrolled input without resetting the selected Overview scope.
local function clearSearch()
    controls.windowId, controls.dockGroup = nil, nil
    query = ""
    refocus()
    filter()
    render()
end

local function interactive()
    return visible and not passive
end

local function fail(message)
    failure = message
    render()
end

-- Supply one snapshot per render. Input handlers use live layer state via callbacks.
local function view()
    local styleName = usage.preference(profile, "dashboard_style", noctalia.getConfig("dashboard_style"))
    return {
        layout = layout, dashboard = layout == "dashboard", dashboardWidth = dashboardWidth, dashboardHeight = dashboardHeight,
        cardWidth = dashboardLayout.cardWidth(dashboardWidth), background = background, footerFill = footerFill,
        styleName = styleName, dashboardStyle = styles.get(styleName), controls = controls,
        showingHelp = controls.showingHelp, profile = profile, outputName = outputName, areas = areas,
        catalog = catalog, byId = byId, matches = matches, selected = selected, resultLimit = resultLimit,
        query = query, scores = scores, pins = pins, hoveredPin = hoveredPin, recent = recent, frequent = frequent,
        allWindows = allWindows, openWindows = openWindows, failure = failure,
        openingStickers = openingStickers,
        desktop = showingDesktop() and desktop or nil, lookupIcon = lookupIcon,
        largeTiles = usesDock(), windowMatches = windowMatches, windowIndex = windowIndex, windowFilters = windowFilters,
        render = render, interactive = interactive, fail = fail, searchInput = searchInput, refocus = refocus,
        clearSearch = clearSearch,
        appIcon = appIcon, togglePin = togglePin, movePin = movePin, launch = launch, scrolled = scrolled,
        lastOpened = lastOpened, openCount = openCount,
    }
end

-- Native popups can outlive the render that opened them. Resolve against live data.
local function onDockMenuAction(action, key)
    if interactive() and usesDock() then dock.activate(view(), windows, action, key) end
end

-- Only the interactive layer writes session state. Keep queries and window IDs out of profile.json.
local function saveSession()
    if not sessionKey or passive then return end
    local item = matches[selected]
    local appId = item and item.app.id
    local appKey = item and item.key
    if not catalog then appId, appKey = saved.appId, saved.appKey end
    if saved.query == query and saved.appId == appId and saved.appKey == appKey
        and saved.overviewTab == controls.overviewTab and saved.desktopUri == desktop.uri
        and saved.overviewScope == controls.overviewScope
        and saved.windowId == controls.windowId then return end
    saved = {
        query = query, appId = appId, appKey = appKey, overviewTab = controls.overviewTab, desktopUri = desktop.uri,
        overviewScope = controls.overviewScope, windowId = controls.windowId,
    }
    noctalia.state.set(sessionKey, saved)
end

-- Keep the host layer and input lifecycle independent of the selected layout.
render = function()
    desktop.update(visible and showingDesktop(), query)
    if not visible then
        controls.dockClose = nil
        layer.setNeedsFrameTick(false)
        layer.render(ui.spacer({ flexGrow = 1 }))
        return
    end
    lookups, pendingIcons = 0, false
    if layout ~= "dashboard" then controls.showingHelp = false end
    if not usesDock() or controls.choosingLayout or passive then
        controls.dockGroup = nil
    end
    if not controls.dockGroup then controls.dockClose = nil end
    windowMatches, windowIndex, windowFilters = nil, nil, nil
    if layout == "overview" then
        local scope
        windowMatches, windowIndex, windowFilters, scope = usage.overviewSelection(
            allWindows, openWindows, controls.overviewTab ~= "windows", controls.windowId, controls.overviewScope,
            profile.overviewWindowSort, byId, profile.overviewOutputOrder)
        if windowMatches then
            controls.overviewScope = scope
            local card = windowMatches[windowIndex]
            controls.windowId = card and card.id
        end
    end
    if not windowMatches or passive or controls.windowMenu or controls.choosingLayout then
        controls.overviewSorting = false
    end
    saveSession()
    -- Never keep a window menu across focus loss, a different selection or a view change.
    if not windowMatches or controls.windowMenu ~= controls.windowId or passive or controls.dockGroup
        or controls.choosingLayout then
        controls.windowMenu = nil
    end
    local current = view()
    windows.begin(current)
    local panel
    if layout == "overview" then
        panel = overview.panel(current, windows)
    elseif layout == "launchpad" then
        panel = launchpad.panel(current, windows)
    elseif layout == "dashboard" then
        panel = dashboardLayout.panel(current, windows)
    else
        panel = compact(current)
    end
    windows.finish()
    local opacity = passive and noctalia.getConfig("visibility") == "dim"
        and noctalia.getConfig("unfocused_opacity") / 100 or 1
    layer.render(ui.column({ flexGrow = 1, align = "center", justify = "center", opacity = opacity }, { panel }))
    layer.setNeedsFrameTick(pendingIcons or windows.awaitingHover())
end

-- Redraw only when a preview matures or more icons are waiting.
function onFrameTick()
    if windows.hoverReady() or pendingIcons then render() end
end

-- Dismiss transient controls before clearing the search.
function onKey(chord, pressed, repeated)
    if not pressed or passive or not visible then return end
    -- Only Escape may reach the underlying dashboard while a dock modal is open.
    if controls.dockClose and chord ~= "Escape" then return end
    if chord == "Escape" and controls.dockGroup then
        controls.dockGroup, controls.dockClose = nil, nil
        refocus()
        render()
        return
    end
    if chord == "Escape" and controls.overviewSorting then
        controls.overviewSorting = false
        refocus()
        render()
        return
    end
    if chord == "Escape" and windows.cancelChooser() then
        render()
        return
    end
    if controls.showingHelp then
        if chord == "Escape" and not repeated then
            controls.showingHelp = false
            render()
        end
        return
    end
    if chord == "ctrl+shift+p" then
        if not repeated and not showingDesktop() and not windowMatches and matches[selected] then
            togglePin(matches[selected].app)
        end
        return
    elseif chord == "Escape" then
        if repeated then return end
        if controls.choosingStyle or controls.choosingLayout then
            controls.choosingStyle, controls.choosingLayout = false, false
            refocus()
            render()
            return
        end
        clearSearch()
        return
    elseif showingDesktop() then
        desktop.move((chord == "Down" or chord == "ctrl+n") and 1 or -1)
    elseif windowMatches then
        if #windowMatches == 0 then return end
        local forward = chord == "Down" or chord == "ctrl+n"
        local index = math.clamp(windowIndex + (forward and 1 or -1), 1, #windowMatches)
        controls.windowId = windowMatches[index].id
    elseif #matches > 0 then
        local forward = chord == "Down" or chord == "ctrl+n"
        selected = math.clamp(selected + (forward and 1 or -1), 1, #matches)
        if selected > resultLimit then resultLimit = resultLimit + BATCH_SIZE end
    else
        return
    end
    render()
end

-- Preserve the current app across layout changes unless sorting resets selection.
local function refresh(resetSelection)
    local current = not resetSelection and matches[selected]
    local oldIndex, oldLimit = selected, resultLimit
    local previousLayout = layout
    updateSections()
    filter()
    if current then
        selected = math.max(1, math.min(oldIndex, #matches))
        for index, item in ipairs(matches) do
            -- Compact may list the same application under a different section key.
            if item.key == current.key or (previousLayout ~= layout and item.app == current.app) then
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
    if layout == "dashboard" or layout == "overview" then filterWindows() end
    -- The dock always reflects the full snapshot, independent of search.
    if layout ~= "compact" then render() end
end)

noctalia.state.watch("profile", function(value)
    local sortChanged = layout ~= "compact" and query == "" and profile.appSort ~= value.appSort
    if profile.layout ~= value.layout then
        controls.choosingLayout, controls.dockGroup = false, nil
    end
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

-- Restore by identity, not position: ranking and Compact sections can change while hidden.
local function restoreSession()
    saved = sessionKey and noctalia.state.get(sessionKey) or saved
    query = saved.query or ""
    controls.overviewTab = saved.overviewTab or "windows"
    desktop.uri = saved.desktopUri
    controls.overviewScope = saved.overviewScope
    controls.windowId = saved.windowId
    filter()
    if not saved.appId then return end
    local fallback
    for index, item in ipairs(matches) do
        if item.key == saved.appKey then
            fallback = index
            break
        end
        if item.app.id == saved.appId then fallback = fallback or index end
    end
    selected = fallback or 1
    resultLimit = math.max(resultLimit, selected)
end

local function loadCatalog(value)
    catalog = value
    byId = {}
    for _, app in ipairs(catalog and catalog.apps or {}) do byId[app.id] = app end
    updateSections()
    restoreSession()
    render()
end

-- Workspace changes dismiss transient controls, not the monitor's browsing session.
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
            controls.showingHelp, controls.choosingStyle, controls.choosingLayout = false, false, false
        end
        if inactive or workspace ~= id then
            hoveredPin, controls.dockGroup, controls.windowMenu = nil, nil, nil
            windows.reset(workspace ~= id)
        end
        if id and id ~= workspace then
            desktop.update(false)
            restoreSession()
            refocus()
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
            desktop.update(false)
            if visible then restoreSession() end
            render()
        end)
    else
        if noctalia.layer.supportsInteractiveOutput and compositor.canKeepAlive and sessionKey
            and noctalia.getConfig("visibility") ~= "focused" then
            watchPersistentViews()
        end
        noctalia.state.watch("previewPaths", function(value)
            if passive or not visible then return end
            windows.updatePreviews(value)
        end)
    end
    noctalia.state.watch("catalog", loadCatalog)
    loadCatalog(noctalia.state.get("catalog"))
end

return {
    start = start, onFrameTick = onFrameTick, onConfigChanged = onConfigChanged,
    onKey = onKey, onPinHover = onPinHover, onWindowHover = windows.onWindowHover,
    onWindowMenuAction = windows.onMenuAction, onDockMenuAction = onDockMenuAction,
    onWindowDragStart = windows.onWindowDragStart, onWindowDragEnd = windows.onWindowDragEnd,
}
