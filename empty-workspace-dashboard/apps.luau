-- Shared app controls. The layer supplies the icon cache and owns selection.
local apps = {}

function apps.pinButton(v, app, size, tile, active)
    local pinned = table.find(v.profile.pins, app.id) ~= nil
    -- Only the innermost target gets hover events. Keep the corner target
    -- stable and let it report the same app ID as the surrounding tile.
    local props = {
        width = size, height = size, align = "center", justify = "center",
        key = tile, onHover = tile and "onPinHover" or nil,
    }
    if tile and v.hoveredPin ~= tile then return ui.row(props, {}) end
    props.tooltip = pinned and "Unpin application" or "Pin application"
    props.onClick = function()
        v.refocus() -- Return keyboard focus to the query after a pointer action.
        v.togglePin(app)
    end
    return ui.row(props, {
        ui.glyph({ name = pinned and "pin-filled" or "pin", size = tile and 15 or 18,
            color = active and "on_primary" or (pinned and "primary" or "on_surface_variant") }),
    })
end


function apps.tile(v, app, key, icons, active)
    local width, corner = icons and 64 or 94, icons and 18 or 26
    local color = active and "on_primary" or "on_surface"
    local content = {
        ui.row({ width = width, align = "start", justify = "space_between" }, {
            ui.spacer({ width = corner, flexGrow = 0 }), v.appIcon(app, color), apps.pinButton(v, app, corner, key, active),
        }),
    }
    if not icons then
        table.insert(content, ui.label({ text = app.name, fontSize = 12, maxLines = 1, maxWidth = 90, color = color }))
    end
    return ui.column({
        key = key, width = width, height = icons and 44 or 64, align = "center", justify = "center", gap = 4,
        radius = v.dashboardStyle.radius or 10, fill = active and "primary" or "surface/0",
        tooltip = app.name, onHover = "onPinHover", onClick = function() v.launch(app) end,
    }, content)
end

-- Share empty states, selection reveal and incremental scrolling across layouts.
function apps.results(v, rows)
    local catalog, query, matches, selected = v.catalog, v.query, v.matches, v.selected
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

    return ui.scroll({
        key = "results", flexGrow = 1, gap = 4, onScroll = v.scrolled,
        revealKey = matches[selected] and matches[selected].key,
    }, rows)
end

return apps
