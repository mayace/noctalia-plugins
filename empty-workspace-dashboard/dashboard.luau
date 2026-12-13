local usage = require("./usage.luau")
local profile = noctalia.state.get("profile") or usage.restore(nil)
local confirming = false
local BATCH_SIZE = 8
local resultLimit = BATCH_SIZE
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

local function filter()
    resultLimit = BATCH_SIZE
    selected = 1
    failure = nil
    matches = {}
    local apps = catalog and catalog.apps or {}
    if query == "" then
        if noctalia.getConfig("show_pinned") then
            local pins = {}
            for _, id in ipairs(profile.pins) do
                if byId[id] then table.insert(pins, byId[id]) end
            end
            section("Pinned", pins)
        end
        if noctalia.getConfig("show_recent") then
            local recent = usage.ranked(apps, profile.stats, false, noctalia.getConfig("recent_limit"))
            section("Recently opened", recent, function(entry) return relativeTime(entry.lastOpened) end)
        end
        if noctalia.getConfig("show_frequent") then
            local frequent = usage.ranked(apps, profile.stats, true, noctalia.getConfig("frequent_limit"))
            section("Most opened", frequent, function(entry) return entry.count .. "×" end)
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

local function togglePin(item)
    if item then noctalia.state.set("togglePin", item.app.id) end
end

local function resultRow(item, active)
    local app = item.app
    if app.iconPath == nil then
        app.iconPath = noctalia.appIconPath(app.icon, 28) or false
    end
    local color = active and "on_primary" or "on_surface"
    local icon = app.iconPath and ui.image({ path = app.iconPath, width = 28, height = 28, fit = "contain" })
        or ui.glyph({ name = "apps", size = 24, color = color })
    local content = {
        icon,
        ui.label({ text = app.name, color = color, maxLines = 1, maxWidth = item.detail and 190 or 260 }),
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
        ui.button({
            text = table.find(profile.pins, app.id) and "Unpin" or "Pin",
            width = 84, variant = "ghost", controlSize = "sm",
            onClick = function()
                searchId += 1 -- Return keyboard focus to the query after a pointer action.
                togglePin(item)
            end,
        }),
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
        table.insert(controls, ui.button({ text = "Reset stats", variant = "ghost", controlSize = "sm", onClick = function()
            confirming = true
            render()
        end }))
    end
    table.insert(controls, ui.button({
        key = "settings", glyph = "settings", variant = "ghost", controlSize = "sm",
        tooltip = "Dashboard settings",
        onClick = function() noctalia.openSettings() end,
    }))
    return ui.row({ align = "center", gap = 6 }, controls)
end

render = function()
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

    layer.render(ui.column({ flexGrow = 1, align = "center", justify = "center" }, {
        ui.column({ width = 490, height = 500, padding = 22, gap = 12, fill = background, radius = 20 }, {
            header(),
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
            ui.label({
                text = failure or "↑ ↓ select · Enter opens · Ctrl+P pin · Esc clears",
                color = failure and "error" or "on_surface_variant", maxLines = 1, maxWidth = 410,
            }),
        }),
    }))
end

function onKey(chord, pressed, repeated)
    if not pressed then return end
    if chord == "ctrl+p" then
        if not repeated then togglePin(matches[selected]) end
        return
    elseif chord == "Escape" then
        if repeated then return end
        confirming = false
        query = ""
        searchId += 1 -- Recreate the uncontrolled input to clear and refocus it.
        filter()
    elseif #matches > 0 then
        selected = math.clamp(selected + (chord == "Down" and 1 or -1), 1, #matches)
        if selected > resultLimit then resultLimit += BATCH_SIZE end
    else
        return
    end
    render()
end

local function refresh()
    local current = matches[selected]
    local oldIndex, oldLimit = selected, resultLimit
    filter()
    if current then
        selected = math.max(1, math.min(oldIndex, #matches))
        for index, item in ipairs(matches) do
            if item.key == current.key then selected = index; break end
        end
        resultLimit = math.max(oldLimit, selected)
    end
    render()
end

function onConfigChanged()
    background = backgroundFill()
    refresh()
end

noctalia.state.watch("profile", function(value)
    profile = value
    refresh()
end)

local function loadCatalog(value)
    catalog = value
    byId = {}
    for _, app in ipairs(catalog and catalog.apps or {}) do byId[app.id] = app end
    filter()
    render()
end

noctalia.state.watch("catalog", loadCatalog)
loadCatalog(noctalia.state.get("catalog"))
