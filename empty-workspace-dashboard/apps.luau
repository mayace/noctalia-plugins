-- Shared app controls. The layer supplies the icon cache and owns selection.
local apps = { largeWidth = 116, largeHeight = 104, largeGap = 12, rowGap = 4 }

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

-- Large tiles keep the same hover target and pin behavior as Dashboard.
function apps.tile(v, app, key, icons, active)
    local large = v.largeTiles
    local width, corner = large and apps.largeWidth or (icons and 64 or 94), icons and 18 or 26
    local color = active and "on_primary" or "on_surface"
    -- Reuse the left spacer so the icon and pin stay in place.
    local left = ui.spacer({ width = corner, flexGrow = 0 })
    local tooltip = app.name
    local count = v.openingStickers and v.openingStickers[app.id]
    if count then
        tooltip = app.name .. " · Opened " .. count .. (count == 1 and " time" or " times")
        left = ui.row({ width = corner, height = 17, radius = 9, align = "center", justify = "center",
            fill = active and "on_primary" or "primary" }, {
            ui.label({ text = count > 9999 and "9999+" or tostring(count), fontSize = count >= 1000 and 8 or 10,
                fontWeight = "bold", color = active and "primary" or "on_primary" }),
        })
    end
    local content = {
        ui.row({ width = width, align = "start", justify = "space_between" }, {
            left, v.appIcon(app, color, large and 60 or 28), apps.pinButton(v, app, corner, key, active),
        }),
    }
    -- Keep the large tile and pin targets unchanged when Overview hides names.
    if not icons and not (v.layout == "overview" and v.profile.overviewIconsOnly) then
        table.insert(content, ui.label({ text = app.name, fontSize = large and 13 or 12, maxLines = 1, maxWidth = width - 4, color = color }))
    end
    return ui.column({
        key = key, width = width, height = large and apps.largeHeight or (icons and 44 or 64),
        align = "center", justify = "center", gap = large and 8 or 4,
        radius = v.dashboardStyle.radius or 10, fill = active and "primary" or "surface/0",
        tooltip = tooltip, onHover = "onPinHover", onClick = function() v.launch(app) end,
    }, content)
end

-- Both grids use the saved sort outside search; fuzzy relevance takes precedence.
function apps.addSortButtons(v, controls)
    if v.query ~= "" then return end
    local function sortButton(mode, glyph, tooltip)
        table.insert(controls, ui.button({
            key = "sort:" .. mode, glyph = glyph, tooltip = tooltip, controlSize = "sm",
            variant = v.profile.appSort == mode and "primary" or "ghost",
            onClick = function()
                v.refocus()
                noctalia.state.set("setAppSort", mode)
            end,
        }))
    end
    sortButton("name", "sort-ascending-letters", "Alphabetical (A–Z)")
    sortButton("recent", "history", "Recently opened first")
    sortButton("frequent", "chart-bar", "Most opened first")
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
        key = "results", flexGrow = 1, gap = apps.rowGap, onScroll = v.scrolled,
        revealKey = matches[selected] and matches[selected].key,
    }, rows)
end

-- Use the layout's measured column count for both partial rows and scroll batches.
function apps.grid(v, columns)
    local large = v.largeTiles
    local icons = not large and v.profile.appIconsOnly
    local rows, cells = {}, {}
    local limit = math.min(v.resultLimit, #v.matches)
    for index = 1, limit do
        local item = v.matches[index]
        table.insert(cells, apps.tile(v, item.app, item.key, icons, index == v.selected))
        if #cells == columns or index == limit then
            table.insert(rows, ui.row({
                gap = large and apps.largeGap or 4, justify = large and "center" or nil,
            }, cells))
            cells = {}
        end
    end
    return apps.results(v, rows)
end

return apps
