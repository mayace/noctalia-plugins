local BATCH_SIZE = 12
local resultLimit = BATCH_SIZE
local catalog
local matches = {}
local query = ""
local selected = 1
local searchId = 0
local failure
local launching = false
local lastLaunch = 0
local render

local function filter()
    resultLimit = BATCH_SIZE
    selected = 1
    failure = nil
    local apps = catalog and catalog.apps or {}
    if query == "" then
        matches = apps -- Already sorted by display name, then desktop ID.
        return
    end

    matches = {}
    local scores = {}
    for index, app in ipairs(apps) do
        local score = noctalia.fuzzyScore(query, app.name)
        if score then
            scores[app.id] = { score = score, order = index }
            table.insert(matches, app)
        end
    end
    table.sort(matches, function(a, b)
        local left, right = scores[a.id], scores[b.id]
        if left.score == right.score then return left.order < right.order end
        return left.score > right.score
    end)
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

local function resultRow(app, active)
    if app.iconPath == nil then
        app.iconPath = noctalia.appIconPath(app.icon, 28) or false
    end
    local color = active and "on_primary" or "on_surface"
    local icon = app.iconPath and ui.image({ path = app.iconPath, width = 28, height = 28, fit = "contain" })
        or ui.glyph({ name = "apps", size = 24, color = color })
    return ui.row({
        key = app.id, height = 44, paddingH = 12, align = "center", gap = 12, radius = 10,
        fill = active and "primary" or "surface/0",
        onClick = function() launch(app) end,
    }, {
        icon,
        ui.label({ text = app.name, color = color, maxLines = 1, maxWidth = 330 }),
    })
end

-- Resolve icons in small batches to stay within the Luau callback budget.
local function scrolled(offset, maximum)
    if resultLimit < #matches and tonumber(maximum) - tonumber(offset) < 60 then
        resultLimit += BATCH_SIZE
        render()
    end
end

render = function()
    local rows = {}
    for index = 1, math.min(resultLimit, #matches) do
        table.insert(rows, resultRow(matches[index], index == selected))
    end
    if #rows == 0 then
        local message = "No matching applications"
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
        ui.column({ width = 460, height = 460, padding = 22, gap = 12, fill = "surface/0.94", radius = 20 }, {
            ui.label({ text = "Applications", color = "on_surface", fontSize = 20 }),
            ui.input({
                key = "search-" .. searchId, focus = true, placeholder = "Search applications…",
                onChange = function(text)
                    query = text
                    filter()
                    render()
                end,
                onSubmit = function() launch(matches[selected]) end,
            }),
            ui.scroll({
                key = "results", flexGrow = 1, gap = 4, onScroll = scrolled,
                revealKey = matches[selected] and matches[selected].id,
            }, rows),
            ui.label({
                text = failure or "↑ ↓ select · Enter opens · Esc clears",
                color = failure and "error" or "on_surface_variant", maxLines = 1, maxWidth = 410,
            }),
        }),
    }))
end

function onKey(chord, pressed, repeated)
    if not pressed then return end
    if chord == "Escape" then
        if repeated then return end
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

local function loadCatalog(value)
    catalog = value
    filter()
    render()
end

noctalia.state.watch("catalog", loadCatalog)
loadCatalog(noctalia.state.get("catalog"))
