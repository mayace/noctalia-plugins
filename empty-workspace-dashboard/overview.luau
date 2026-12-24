local launchpad = require("./launchpad.luau")
local usage = require("./usage.luau")
local sort = require("./window_sort.luau")
local desktopGrid = require("./desktop_grid.luau")
local overview = {}
local GAP, CAPTION, SIDEBAR = 12, 66, 192
local modes = {
    capsules = { label = "Capsules", glyph = "layout-distribute-horizontal", next = "hierarchical" },
    hierarchical = { label = "Hierarchical", glyph = "hierarchy", next = "sidebar" },
    sidebar = { label = "Sidebar", glyph = "layout-sidebar", next = "capsules" },
}

-- Use the saved in-panel choice until the plugin default changes.
local function navigationMode(v)
    local default = noctalia.getConfig("overview_navigation") or "capsules"
    local mode = usage.preference(v.profile, "overview_navigation", default)
    return modes[mode] and mode or "capsules"
end

-- Switch content without replacing the workspace query or the app selection.
local function switcher(v)
    -- Apps is the effective fallback when Windows has no source windows.
    local current = v.desktop and "desktop" or (v.windowMatches and "windows" or "apps")
    local function tab(label, name)
        local active = name == current
        return ui.button({
            key = "overview:" .. name, text = label, controlSize = "sm",
            variant = active and "primary" or "ghost", enabled = name ~= "windows" or #v.allWindows > 0,
            onClick = function()
                v.controls.overviewTab = name
                v.controls.dockGroup = nil
                v.refocus()
                v.render()
            end,
        })
    end
    local actions = {}
    if v.windowMatches then
        local chain = v.profile.overviewWindowSort or "default"
        local button = sort.button(chain, v.controls.overviewSorting, function()
            v.controls.overviewSorting = not v.controls.overviewSorting
            v.refocus()
            v.render()
        end)
        if v.controls.overviewSorting then
            -- Replace the tabs so adding priorities never resizes the grid.
            return ui.row({ height = launchpad.tabHeight, align = "center", justify = "center", gap = 6 }, {
                sort.menu(chain, function(value)
                    v.refocus()
                    noctalia.state.set("setOverviewWindowSort", value)
                end, true),
                button,
            })
        end
        table.insert(actions, button)
    end
    if v.windowMatches and #v.windowFilters > 1 then
        local mode = modes[navigationMode(v)]
        table.insert(actions, ui.button({
            key = "overview:navigation", glyph = mode.glyph, controlSize = "sm", variant = "ghost",
            width = launchpad.tabHeight, height = launchpad.tabHeight,
            tooltip = mode.label .. " · Switch to " .. modes[mode.next].label,
            onClick = function()
                v.refocus()
                noctalia.state.set("overviewPreference", { key = "overview_navigation", value = mode.next })
            end,
        }))
    end
    if v.desktop then table.insert(actions, desktopGrid.folderButton(v.desktop, launchpad.tabHeight)) end
    local icons = v.profile.overviewIconsOnly
    table.insert(actions, ui.button({
        key = "overview:icons-only", glyph = icons and "list-details" or "layout-grid", controlSize = "sm",
        width = launchpad.tabHeight, height = launchpad.tabHeight,
        variant = icons and "primary" or "ghost",
        tooltip = icons and "Show window titles and grid labels" or "Hide window titles and grid labels",
        onClick = function()
            v.refocus()
            noctalia.state.set("setOverviewIconsOnly", not icons)
        end,
    }))
    -- Equal side widths keep the tabs centered even when navigation is hidden.
    local side = #actions * launchpad.tabHeight + (#actions - 1) * 6
    return ui.row({ height = launchpad.tabHeight, align = "center" }, {
        ui.spacer({ width = side, flexGrow = 0 }),
        ui.row({ flexGrow = 1, gap = 6, justify = "center", align = "center" }, {
            tab("Windows", "windows"), tab("Apps", "apps"), tab(noctalia.tr("desktop.tab"), "desktop"),
        }),
        ui.row({ width = side, gap = 6, justify = "end", align = "center" }, actions),
    })
end

-- Change the window scope without resetting the shared query.
local function selectScope(v, key)
    v.controls.overviewScope = key
    v.controls.dockGroup = nil
    v.refocus()
    v.render()
end

-- Noctalia has no success color role for plugin UI elements.
local function markerColor(sticker)
    if noctalia.getConfig("overview_indicator_color") == "green" then return "#22C55E" end
    return sticker and sticker.fill or "primary"
end

-- Keep workspace markers inside the existing hit target and the filter selection behind any tint.
local function markedWorkspace(props, children, sticker)
    local style = noctalia.getConfig("overview_workspace_indicator_style") or "underline"
    if style == "none" then return ui.row(props, children) end
    local color = markerColor(sticker)
    if props.fill == "primary" and color == "primary" then color = "on_primary" end
    if style == "underline" or style == "dot" then
        local dot = style == "dot"
        return ui.column({ width = props.width, height = 32, align = "center", gap = dot and -7 or -5 }, {
            ui.row(props, children),
            ui.row({ width = dot and 5 or props.width - 14, height = dot and 5 or 3,
                radius = dot and 3 or 2, fill = color }, {}),
        })
    end
    if style == "border" or style == "border_tint" then
        props.border, props.borderWidth = color, 2
    end
    if style == "tint" or style == "border_tint" then
        local base = props.fill
        props.fill = color .. (color:sub(1, 1) == "#" and "40" or "/0.25")
        if base then
            return ui.column({ width = props.width, height = 32, radius = props.radius, fill = base }, {
                ui.row(props, children),
            })
        end
    end
    return ui.row(props, children)
end

local outputDragType = "dashboard-overview-output"

-- Overlay insertion markers on the monitor label without changing capsule widths.
-- Sidebar targets are above/below the label instead of left/right.
local function outputButton(v, output, visual, size, tooltip, click, sidebar)
    local function marker(side)
        return ui.dropZone({
            key = side .. ":output:" .. output, accepts = { outputDragType }, value = output,
            width = sidebar and size or 4, height = sidebar and 4 or 32, radius = 2,
            hitSlop = sidebar and 14 or math.ceil(size / 2),
            onDrop = function(source, anchor)
                if not v.interactive() or source == anchor then return end
                v.refocus()
                noctalia.state.set("moveOverviewOutput", { source = source, anchor = anchor, side = side })
            end,
        }, {})
    end
    local markers = sidebar and ui.column or ui.row
    return ui.dragSource({ key = "filter:output:" .. output, dragType = outputDragType, payload = output,
        width = size, height = 32, gap = -size, focusable = true, onClick = click,
        tooltip = tooltip .. " · Drag to reorder monitors and windows" }, {
        visual,
        markers({ width = size, height = 32, gap = (sidebar and 32 or size) - 8 }, {
            marker("before"), marker("after"),
        }),
    })
end

-- A fixed cell width keeps sidebar workspace labels, click targets and drop zones aligned.
-- Other filters size themselves to the label and optional count. Sidebar uses vertical drops.
local function scopeButton(v, windows, filter, stickers, counts, cellWidth, sidebar)
    local space, output = filter.space, filter.output
    local sticker = stickers and stickers[output]
    local active = v.controls.overviewScope == filter.key
    local label, tooltip = "All", "All windows"
    if space then
        label = tostring(space.index)
        tooltip = space.output .. " · WS " .. label
        if space.name and space.name ~= "" then tooltip ..= " · " .. space.name end
    elseif output then
        label, tooltip = sticker and sticker.text or output, "All windows on " .. output
    end
    local color = active and "on_primary" or (sticker and "#FFFFFF" or "on_surface")
    if space and filter.count == 0 and not active then color = "on_surface/0.55" end
    local size = math.min(112, 22 + 9 * #label)
    local children = { ui.label({ text = label, fontSize = 13, fontWeight = "bold",
        maxLines = 1, maxWidth = size - 12, color = color }) }
    if counts and (not space or filter.count > 0) then
        local count = tostring(filter.count)
        size += 14 + 7 * #count
        table.insert(children, ui.row({ height = 16, paddingH = cellWidth and 3 or 4, radius = 8, align = "center",
            fill = active and "on_primary/0.18" or (sticker and "#FFFFFF33" or "on_surface/0.12") }, {
            ui.label({ text = count, fontSize = 10, fontWeight = "bold", color = color }),
        }))
    end
    size = cellWidth or size
    local props = { width = size, height = 32, radius = 10, gap = cellWidth and 2 or 4, align = "center",
        justify = "center", fill = active and "primary" or (sticker and sticker.fill) }
    local visual = space and space.active and markedWorkspace(props, children, stickers and stickers[space.output])
        or ui.row(props, children)
    local function click() selectScope(v, filter.key) end
    if output and noctalia.layer.supportsInteractiveOutput and ui.dragSource and ui.dropZone then
        return outputButton(v, output, visual, size, tooltip, click, sidebar), size
    end
    local reset
    if filter.key == "all" and v.profile.overviewOutputOrder then
        tooltip ..= " · Right-click to reset monitor and grid order"
        reset = function()
            if not v.interactive() then return end
            v.refocus()
            noctalia.state.set("moveOverviewOutput", { reset = true })
        end
    end
    local button = ui.column({ width = size, height = 32, gap = -32 }, {
        visual, ui.button({ key = "filter:" .. filter.key, width = size, height = 32,
            tooltip = tooltip, variant = "ghost", opacity = 0.20, onClick = click, onRightClick = reset }),
    })
    return space and windows.workspaceTarget(space, button, size) or button, size
end

-- Use the grid's mode to pack groups into the top strip or left rail.
-- Oversized groups wrap internally to keep a single scroll target during drags.
local function navigation(v, windows, width, stickers, mode)
    if #v.windowFilters < 2 then return nil, 0, 0 end
    local sidebar = mode == "sidebar"
    local hierarchical = mode == "hierarchical"
    local dragging = windows.dragging()
    local groups = usage.navigationGroups(v.windowFilters, v.controls.overviewScope, mode, dragging)
    local counts = noctalia.getConfig("show_window_counts")
    local available = (sidebar and SIDEBAR or width) - 8
    -- Subtract capsule padding and two gaps before splitting the rail into three columns.
    local innerWidth = available - 12
    local cellWidth = sidebar and math.floor((innerWidth - 2 * 4) / 3) or nil
    local rows, capsules, used, rowHeight = {}, {}, 0, 0
    local lines, buttons, lineWidth, widest = {}, {}, 0, 0
    local gridRow = false
    -- Leave the scrollbar inset free even when a capsule fills the row.
    local function finishRow()
        table.insert(rows, ui.row({ height = rowHeight, align = "center", justify = "center", gap = 8 }, capsules))
        capsules, used, rowHeight = {}, 0, 0
    end
    -- Only workspace rows use the grid; All and monitor headings stay centered.
    local function finishLine()
        table.insert(lines, ui.row({ width = sidebar and innerWidth or nil, height = 32,
            justify = gridRow and "start" or "center", gap = 4 }, buttons))
        widest = math.max(widest, lineWidth - 4)
        buttons, lineWidth = {}, 0
    end
    local function finishCapsule()
        finishLine()
        local size, height = sidebar and available or widest + 12, 36 * #lines + 4
        if used > 0 and (used + size > available or (hierarchical and not dragging)) then finishRow() end
        table.insert(capsules, ui.column({ width = size, height = height, gap = 4, paddingH = 6,
            paddingV = 4, radius = 14, fill = "surface/0.90", border = "on_surface/0.16", borderWidth = 1 }, lines))
        used += size + 8
        rowHeight = math.max(rowHeight, height)
        lines, widest = {}, 0
    end
    for _, group in ipairs(groups) do
        for index, filter in ipairs(group) do
            local button, size = scopeButton(v, windows, filter, stickers, counts, filter.space and cellWidth, sidebar)
            local belowMonitor = sidebar and index == 2 and group[1].output
            if belowMonitor or lineWidth + size > innerWidth then finishLine() end
            gridRow = sidebar and filter.space ~= nil
            table.insert(buttons, button)
            lineWidth += size + 4
        end
        finishCapsule()
    end
    local single = #rows == 0 and rowHeight == 40
    finishRow()
    if sidebar then
        return ui.scroll({ key = "overview-sidebar", width = SIDEBAR, gap = 6 }, rows), 0, SIDEBAR + GAP
    end
    -- Keep the grid stationary when a drag replaces the two tiers with capsules.
    if hierarchical and not dragging and #groups == 1 then
        table.insert(rows, ui.row({ height = 40, align = "center", justify = "center" }, {
            ui.label({ text = "Select a monitor to see its workspaces", color = "on_surface_variant" }),
        }))
    elseif single and not hierarchical then
        return rows[1], 40, 0
    end
    -- Reserve 20 extra pixels for the scrollable strip, on top of the grid's 16 px buffer.
    return ui.scroll({ key = "overview-scopes:" .. mode, height = 84, gap = 4 }, rows), 84 + 20, 0
end

-- Replace the tabs temporarily, leaving the selected card and search visible.
local function menu(v, windows, card)
    local function action(label, kind, variant, workspace)
        return ui.button({
            key = "overview:" .. kind .. ":" .. (workspace or card.id), text = label,
            controlSize = "sm", variant = variant,
            onClick = function() windows.overviewAction(card.id, kind, workspace) end,
        })
    end
    local rows = {
        ui.row({ align = "center", gap = 8, height = 36 }, {
            ui.label({ text = card.title or card.fallback, fontWeight = "bold", maxLines = 1,
                maxWidth = v.dashboardWidth - 460, color = "on_surface" }),
            ui.spacer({ flexGrow = 1 }),
            action("Focus", "focus", "primary"), action("Close window", "close", "destructive"),
            action("Cancel", "cancel", "ghost"),
        }),
    }
    -- Overview receives one flat group. The service omits targets on unsupported builds.
    local group = v.openWindows[1]
    local destinations = {}
    for _, target in ipairs(card.movable and group and group.targets or {}) do
        if target.workspace ~= card.workspace then
            table.insert(destinations, action(target.focused and "Move here" or ("Move to " .. target.output),
                "move", "outline", target.workspace))
            if #destinations == 3 then
                table.insert(rows, ui.row({ align = "center", gap = 8, height = 36 }, destinations))
                destinations = {}
            end
        end
    end
    if #destinations > 0 then
        table.insert(rows, ui.row({ align = "center", gap = 8, height = 36 }, destinations))
    end
    return ui.scroll({ key = "actions:" .. card.id, height = math.min(3, #rows) * 40 + 16,
        padding = 8, gap = 4, radius = v.dashboardStyle.radius or 14, fill = "surface/0.85",
        border = "primary/0.35", borderWidth = 1 }, rows)
end

-- A positive target fits whole rows before scrolling. Zero keeps adaptive sizing.
-- Center the grid inside 4 px side margins plus a permanent right scrollbar gutter.
local GRID_MARGIN, SCROLL_GUTTER = 4, 12

-- Offset cards and connecting strokes together, even when the scrollbar is hidden.
local function gridRow(cells, gap)
    return ui.row({ justify = "center", gap = 0 }, {
        ui.row({ gap = gap }, cells),
        ui.spacer({ width = SCROLL_GUTTER, flexGrow = 0 }),
    })
end

-- Sparse results can use fewer rows and larger previews, up to the same target.
-- gap separates frames; frame reserves stroke plus padding on each side (zero without hints).
local function gridSize(count, width, height, target, gap, frame)
    -- Add back the trailing gap, but budget both sides of every frame.
    local spacing = gap + 2 * frame
    local available = width - 2 * GRID_MARGIN - SCROLL_GUTTER + gap
    local vertical = height - 16 + gap
    local limit = math.min(count, math.max(1, math.floor(available / (236 + spacing))))
    local first, minimum = 1, 80
    if target > 0 and count > 0 then
        minimum = 64 -- keep the fallback app icon inside the preview
        local capacity = math.max(1, math.floor(vertical / (CAPTION + minimum + spacing)))
        local visible = math.min(target, capacity)
        if math.ceil(count / limit) >= visible then
            local rowHeight = math.floor(vertical / visible) - spacing
            local tileWidth = math.min(800, math.floor(available / limit) - spacing)
            return limit, tileWidth, math.max(minimum, rowHeight - CAPTION)
        end
        first = math.ceil(count / visible)
    end
    local columns, tileWidth, imageHeight = 1, 0, 0
    for n = first, limit do
        local rows = math.ceil(count / n)
        local w = math.min(800, math.floor(available / n) - spacing)
        local h = math.min(math.floor((w - 16) * 9 / 16), math.floor(vertical / rows) - spacing - CAPTION)
        if h > imageHeight or (n == limit and imageHeight < minimum) then
            columns, tileWidth, imageHeight = n, w, h
        end
    end
    return columns, tileWidth, math.max(minimum, imageHeight)
end

-- These markers are purely visual; the window and close button own all input.
local function windowMarker(sticker, showText)
    local dot = ui.row({ width = 8, height = 8, radius = 4, fill = markerColor(sticker) }, {})
    if not showText then return dot end
    return ui.row({ height = 20, paddingH = 6, gap = 4, align = "center", radius = 10, fill = "#000000BF" }, {
        dot, ui.label({ text = "Active", fontSize = 11, fontWeight = "bold", color = "#FFFFFF" }),
    })
end

-- Reserve label space for the optional inline marker without changing the card height.
local function badges(v, card, app, sticker, width, marker, showText)
    if marker and showText then width -= 56 end
    local identity = {
        v.appIcon(app, "on_surface", 16),
        ui.label({ text = app and app.name or card.fallback, maxWidth = math.floor(width * 0.4),
            maxLines = 1, fontSize = 12, color = "on_surface" }),
    }
    local children = {
        ui.row({ height = 22, paddingH = 6, gap = 5, radius = 8, align = "center", fill = "surface/0.75" }, identity),
        ui.spacer({ flexGrow = 1 }),
    }
    if sticker then
        table.insert(children, ui.row({ height = 18, paddingH = 5, radius = 6, align = "center", fill = sticker.fill }, {
            ui.label({ text = sticker.text, color = "#FFFFFF", fontWeight = "bold", fontSize = 10 }),
        }))
    end
    if card.workspaceLabel then
        if marker then table.insert(children, marker) end
        table.insert(children, ui.label({ text = "WS " .. card.workspaceLabel, maxLines = 1,
            maxWidth = math.max(44, math.floor(width * 0.6) - 100), fontSize = 12, color = "on_surface_variant" }))
    end
    return ui.row({ align = "center", gap = 4 }, children)
end

-- The visual and the button covering it must have the same dimensions.
local function tile(v, windows, card, width, imageHeight, active, sticker)
    local app = v.byId[card.app]
    local title = card.title or (app and app.name) or card.fallback
    local path = windows.snapshot(card.id)
    width -= windows.overviewGrip(card)
    local imageWidth, height = width - 16, imageHeight + CAPTION
    -- Reuse the 20 px title and 4 px gap without changing the row or hit target.
    if v.profile.overviewIconsOnly then imageHeight += 24 end
    local content = {
        ui.row({ width = imageWidth, height = imageHeight, align = "center", justify = "center",
            radius = v.dashboardStyle.radius or 9, fill = v.dashboardStyle.segment }, {
            path and ui.image({ path = path, width = imageWidth, height = imageHeight, fit = "contain" })
                or v.appIcon(app, "on_surface", 64),
        }),
    }
    local marker, showText
    if card.workspaceActive then
        local position = noctalia.getConfig("overview_indicator_position")
        showText = noctalia.getConfig("overview_indicator_text")
        marker = windowMarker(sticker, showText)
        if position == "top_left" or position == "top_right" then
            -- Keep the marker underneath the hover close button without shifting the preview.
            content[1] = ui.column({ width = imageWidth, height = imageHeight, gap = -imageHeight }, {
                content[1], ui.row({ width = imageWidth, justify = position == "top_right" and "end" or "start" }, { marker }),
            })
            marker = nil
        end
    end
    if not v.profile.overviewIconsOnly then
        table.insert(content, ui.label({ text = title, maxLines = 1, maxWidth = imageWidth, fontSize = 14, color = "on_surface" }))
    end
    table.insert(content, badges(v, card, app, sticker, imageWidth, marker, showText))
    -- Keep the original contrast on dark palettes and hosts without theme detection.
    local light = noctalia.isDarkMode and noctalia.isDarkMode() == false
    local fill = light and "surface/0.28" or "surface/0.60"
    local border = light and "surface/0.40" or "on_surface/0.15"
    if active then
        fill = light and "primary/0.25" or "primary/0.18"
        border = "primary"
    end
    local visual = ui.column({
        width = width, height = height, padding = 8, gap = 4,
        radius = v.dashboardStyle.radius or 14, fill = fill,
        border = border, borderWidth = 1,
    }, content)
    return windows.overviewCard(card, visual, width, height, title .. " · " .. card.location)
end

-- Offer independent resets for scope and search, leaving the other filter intact.
local function emptyState(v, stickers, width)
    local searching = v.query ~= ""
    local glyph, detail = "window-off", "No results for “" .. v.query .. "”"
    local actions = {}
    if v.controls.overviewScope ~= "all" then
        for _, filter in ipairs(v.windowFilters) do
            if filter.key == v.controls.overviewScope then
                local space = filter.space
                local output = filter.output or space.output
                local sticker = stickers and stickers[output]
                local name = sticker and sticker.text or output
                if space then
                    detail = name .. " · Workspace " .. space.index
                else
                    glyph, detail = "device-desktop", "On monitor " .. name
                end
                break
            end
        end
        table.insert(actions, ui.button({
            key = "overview:show-all", text = "Show all windows", variant = "outline", controlSize = "sm",
            onClick = function() selectScope(v, "all") end,
        }))
    end
    if searching then
        table.insert(actions, ui.button({
            key = "overview:clear-search", text = "Clear search", variant = "outline", controlSize = "sm",
            onClick = v.clearSearch,
        }))
    end
    return ui.column({ key = "overview-empty", flexGrow = 1, justify = "center", align = "center", gap = 8 }, {
        ui.glyph({ name = searching and "search-off" or glyph, size = 48, color = "on_surface_variant" }),
        ui.label({ text = searching and "No matching windows" or "No open windows",
            fontSize = 18, fontWeight = "bold", color = "on_surface" }),
        ui.label({ text = detail, maxLines = 1, maxWidth = width - 24, fontSize = 14, color = "on_surface_variant" }),
        ui.row({ gap = 8, justify = "center" }, actions),
    })
end

local HINT_GAP = 6

-- Reverse only rendered nodes, keeping selection and keyboard order logical.
local function reverseNodes(nodes)
    for i = 1, math.floor(#nodes / 2) do
        local j = #nodes - i + 1
        nodes[i], nodes[j] = nodes[j], nodes[i]
    end
end

-- Measure the next row's first group from the edge where it starts.
-- Normal rows are centered; serpentine rows turn at the current row's end.
local function rowJoin(groups, last, columns, pitch, left, right, stroke, serpentine, reversed)
    if groups[last] ~= groups[last + 1] then return nil end
    local count = math.min(columns, #groups - last)
    local run = 1
    while run < count and groups[last + run + 1] == groups[last] do run += 1 end
    local offset = (columns - count) * pitch / 2
    if serpentine then offset = reversed and 0 or (columns - run) * pitch end
    local start = math.max(left, offset)
    local finish = math.min(right, offset + run * pitch - HINT_GAP)
    if finish - start > 2 * stroke then return { left = start, right = finish } end
end

-- Leave an opening between the two vertical strokes of a row connection.
local function hintEdge(left, right, join, color, stroke)
    local function line(width)
        return ui.box({ width = width, height = stroke, fill = color, radius = 0 })
    end
    if not join then return line(right - left) end
    return ui.row({ gap = join.right - join.left - 2 * stroke }, {
        line(join.left - left + stroke), line(right - join.right + stroke),
    })
end

-- Fit both connecting strokes into the existing gap without covering cards.
local function hintBridge(join, width, color, stroke)
    local function side()
        return ui.box({ width = stroke, height = HINT_GAP, fill = color, radius = 0 })
    end
    return gridRow({
        ui.spacer({ width = join.left, flexGrow = 0 }), side(),
        ui.spacer({ width = join.right - join.left - 2 * stroke, flexGrow = 0 }), side(),
        ui.spacer({ width = width - join.right, flexGrow = 0 }),
    }, 0)
end

-- Reserve the same frame (stroke plus inner padding) for rounded and connected segments.
local function groupSegment(cells, color, radius, stroke, frame, height, left, right, above, below)
    -- Keep card centers aligned across rows even where no border separates adjacent cards.
    local cardGap = HINT_GAP + 2 * frame
    if not above and not below then
        return ui.row({ gap = cardGap, padding = frame, radius = (radius or 14) + frame,
            border = color, borderWidth = stroke }, cells)
    end
    local inset = frame - stroke
    local function side()
        return ui.box({ width = stroke, height = height + 2 * inset, fill = color, radius = 0 })
    end
    return ui.column({ gap = 0 }, {
        hintEdge(left, right, above, color, stroke),
        ui.row({ gap = inset, align = "center" }, { side(), ui.row({ gap = cardGap }, cells), side() }),
        hintEdge(left, right, below, color, stroke),
    })
end

-- Subtract navigation from the width and height allocated by Launchpad.
local function grid(v, windows, width, height)
    local cards = v.windowMatches
    local stickers = windows.outputStickers()
    local mode = navigationMode(v)
    local filters, filterHeight, rail = navigation(v, windows, width, stickers, mode)
    local reserved = filterHeight > 0 and (filterHeight + 8) or 0
    local target = noctalia.getConfig("overview_visible_rows") or 3
    local groups, level, borderWidth
    if noctalia.getConfig("overview_group_hints") then
        groups, level = usage.overviewGroups(cards, v.profile.overviewWindowSort, v.byId)
    end
    local gap, frame = GAP, 0
    if groups then
        borderWidth = noctalia.getConfig("overview_group_border_width") or 2
        frame = borderWidth + (noctalia.getConfig("overview_group_inner_padding") or 4)
        gap = HINT_GAP
    end
    local columns, tileWidth, imageHeight = gridSize(#cards, width - rail, height - reserved, target, gap, frame)
    local pitch = tileWidth + 2 * frame + gap
    local serpentine = noctalia.getConfig("overview_serpentine")
    local reversed = false
    local above, bridge
    local rows, cells, segment = {}, {}, {}
    for index, card in ipairs(cards) do
        local sticker = stickers and stickers[card.output]
        local rowEnd = index % columns == 0 or index == #cards
        table.insert(groups and segment or cells, tile(v, windows, card, tileWidth, imageHeight,
            index == v.windowIndex, sticker))
        if groups and (rowEnd or groups[index] ~= groups[index + 1]) then
            local group = groups[index]
            local color = level == "monitor" and sticker and sticker.fill or (group % 2 == 1 and "primary" or "on_surface")
            local column = (index - 1) % columns
            local count = math.min(columns, #cards - index + column + 1)
            local offset = serpentine and 0 or (columns - count) / 2
            local start = offset + column + 1 - #segment
            if reversed then
                start = columns - column - 1
                reverseNodes(segment)
            end
            local left, right = start * pitch, (start + #segment) * pitch - gap
            local below = rowEnd and rowJoin(groups, index, columns, pitch, left, right, borderWidth,
                serpentine, reversed)
            table.insert(cells, groupSegment(segment, color, v.dashboardStyle.radius, borderWidth, frame,
                imageHeight + CAPTION, left, right, above, below))
            if below then bridge = hintBridge(below, columns * pitch - gap, color, borderWidth) end
            above = below
            segment = {}
        end
        if rowEnd then
            -- Fill unused slots before reversing so short rows start at the turn,
            -- even when the centered grid is narrower than the viewport.
            local used = (index - 1) % columns + 1
            if serpentine and used < columns then
                table.insert(cells, ui.spacer({ width = (columns - used) * pitch - gap, flexGrow = 0 }))
            end
            if reversed then reverseNodes(cells) end
            if serpentine then reversed = not reversed end
            table.insert(rows, gridRow(cells, gap))
            if groups and index < #cards then
                table.insert(rows, bridge or ui.spacer({ height = gap, flexGrow = 0 }))
                bridge = nil
            end
            cells = {}
        end
    end
    local selected = cards[v.windowIndex]
    -- Center empty results in the viewport rather than inside scrollable content.
    local results = #cards == 0 and emptyState(v, stickers, width - rail)
        or ui.scroll({ key = "overview-windows:" .. mode, flexGrow = 1, gap = groups and 0 or gap,
            revealKey = selected and ("card:" .. selected.id) }, rows)
    if not filters then return results end
    local container = { key = "overview-grid:" .. mode, flexGrow = 1, gap = rail > 0 and GAP or 8 }
    if rail > 0 then return ui.row(container, { filters, results }) end
    return ui.column(container, { filters, results })
end

-- Reuse Launchpad's search, grid space, dock and footer across tabs.
function overview.panel(v, windows)
    local selected = v.controls.windowMenu and v.windowMatches[v.windowIndex]
    local controls = selected and menu(v, windows, selected) or switcher(v)
    return launchpad.panel(v, windows, controls, grid)
end

return overview
