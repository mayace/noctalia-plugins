local apps = { "Kitty", "Foot" }
local query = ""
local failure
local lastLaunch = 0
local render

local function launch(app)
    local now = noctalia.nowMs()
    if not app or now - lastLaunch < 1000 then return end

    local command = string.lower(app)
    if noctalia.commandExists(command) and noctalia.runAsync({ command }) then
        -- Suppress repeated Enter while the window maps. Only occupancy hides us.
        lastLaunch = now
    else
        failure = "Could not start " .. app
        render()
    end
end

render = function()
    local matches = {}
    for _, app in ipairs(apps) do
        if string.find(string.lower(app), string.lower(query), 1, true) then
            table.insert(matches, app)
        end
    end

    local controls = {
        ui.label({ text = "Open a terminal", color = "on_surface", fontSize = 20 }),
        ui.input({
            key = "search", focus = true, placeholder = "Search terminals…",
            onChange = function(text)
                query = text
                failure = nil
                render()
            end,
            onSubmit = function() launch(matches[1]) end,
        }),
    }
    for index, app in ipairs(matches) do
        table.insert(controls, ui.button({
            key = app, text = app, variant = index == 1 and "primary" or "outline",
            onClick = function() launch(app) end,
        }))
    end
    table.insert(controls, ui.label({
        text = failure or (#matches == 0 and "No matching terminal" or "Enter opens the first match"),
        color = failure and "error" or "on_surface_variant",
    }))

    layer.render(ui.column({ flexGrow = 1, align = "center", justify = "center" }, {
        ui.column({
            width = 380, padding = 24, gap = 12, align = "stretch",
            fill = "surface/0.90", radius = 20,
        }, controls),
    }))
end

render()
