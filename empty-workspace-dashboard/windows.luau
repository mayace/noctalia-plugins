local compositor = require("./compositor.luau")
local usage = require("./usage.luau")
local sort = require("./window_sort.luau")
local styles = require("./styles.luau")
local toolbar = require("./toolbar.luau")
local menu = require("./context_menu.luau")

-- Each layer has its own module instance. Named handlers use the latest view,
-- even when a drag outlives the card that started it.
local v
local windows = {}

local movingId, pendingClose
local choosingSort = false

-- Run the action against the card's ID without first changing focus.
local function windowAction(command, action)
    local started = noctalia.runAsync(command, function(result)
        if result.exitCode ~= 0 then
            v.fail("Could not " .. action .. " window")
        end
    end)
    if not started then
        v.fail("Could not start window " .. action .. " command")
    end
end

-- Focus a compositor window by ID without relaunching its application.
function windows.focus(id)
    if v.interactive() then windowAction(compositor.focusCommand(id), "focus") end
end

local expanded = {}

local function windowHeading(label, count)
    if noctalia.getConfig("show_window_counts") then label = label .. " (" .. count .. ")" end
    return styles.heading(v.dashboardStyle, label)
end

local function windowStyle()
    return usage.preference(v.profile, "window_style", noctalia.getConfig("window_style"))
end

local function groupsApps(group)
    return usage.groupingEnabled(v.profile, noctalia.getConfig("group_applications"), group.scope, group.scopeId)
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
    if v.allWindows[1] then return v.allWindows[1].layout or "flat" end
    local default = noctalia.getConfig("window_layout")
    if default == "auto" then default = noctalia.getConfig("group_windows") and "workspace" or "flat" end
    return usage.preference(v.profile, "window_layout", default)
end

local GRIP = 24
local dragType = "dashboard-window"

-- Layer drag support is a custom Noctalia feature without a runtime capability flag.
local function canDrag(group)
    return v.interactive() and not movingId and not v.showingHelp and group and group.targets and group.targets[1]
        and noctalia.compositor.name() == "umbriel" and noctalia.getConfig("drag_windows")
end

-- Both the chooser and drops resolve workspace IDs again before issuing the move.
local function moveWindow(id, workspace)
    local target = usage.moveDestination(v.openWindows[1], id, workspace)
    if movingId then
        movingId = nil
        v.render()
    end
    if target then windowAction(compositor.moveCommand(id, target), "move") end
end

local draggingId, swapTargets

-- Hierarchical navigation exposes all drop destinations during a drag.
function windows.dragging()
    return draggingId ~= nil
end

-- Keep the source mounted while the header and eligible destination cards change.
local function onWindowDragStart(id)
    if not canDrag(v.openWindows[1]) then return end
    draggingId = id
    v.render()
end

-- A named handler survives re-renders, including removal of the dragged card.
local function onWindowDragEnd(id)
    if draggingId ~= id then return end
    draggingId = nil
    v.render()
end

-- During a drag the destinations can use the space normally taken by toolbar buttons.
local function dropTargets(group)
    local zones = {}
    local available = v.cardWidth - (draggingId and 160 or 620)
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

-- Dashboard owns a separate sort preference from Overview.
local function changeSort(chain)
    noctalia.state.set("setWindowSort", chain)
end

-- Build the overview controls and optional help content.
local function overviewHeader(layout)
    local count = 0
    for _, group in ipairs(v.openWindows) do count += #group.cards end
    local group = v.openWindows[1]
    local middle = styles.rule(v.dashboardStyle)
    if canDrag(group) then
        if draggingId then
            return ui.row({ align = "center", gap = 8 }, { styles.heading(v.dashboardStyle, "Move window"), dropTargets(group) })
        elseif noctalia.getConfig("always_show_drop_targets") then
            middle = dropTargets(group)
        end
    end
    local chain = v.profile.windowSort
    local sortButton = sort.button(chain, choosingSort, function()
        choosingSort = not choosingSort
        v.render()
    end)
    if choosingSort then
        return ui.row({ align = "center", gap = 8 }, {
            windowHeading("Open windows", count), groupingButton({}), sortButton,
            styles.rule(v.dashboardStyle), sort.menu(chain, changeSort),
        })
    end
    local controls = {}
    local function segment()
        return ui.row({ align = "center", gap = 2, paddingH = 3, radius = 9, fill = v.dashboardStyle.segment }, controls)
    end
    local help = { window_layout = {}, window_style = {} }
    local function option(key, current, value, glyph, tooltip)
        if v.showingHelp then
            table.insert(help[key], toolbar.helpLine(glyph, tooltip, current == value))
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
        windowHeading("Open windows", count), groupingButton({}), sortButton, middle,
        layouts, segment(),
    })
    if not v.showingHelp then return header end
    table.insert(help.window_layout, toolbar.helpLine("photo", hoverEnabled and "Hover a window for a larger preview"
        or "Enable hover previews in Settings", hoverEnabled))
    table.insert(help.window_layout, toolbar.helpLine("x", "Hover and click × to close a window or confirm closing a group."))
    table.insert(help.window_style, toolbar.helpLine("sort-ascending-letters", "Sort windows · " .. sort.summary(chain), chain ~= "default"))
    local guide = ui.column({ key = "window-guide", padding = 6, radius = 8, fill = v.dashboardStyle.segment }, {
        ui.row({ gap = 12 }, {
            ui.column({ flexGrow = 1 }, help.window_layout),
            ui.column({ flexGrow = 1 }, help.window_style),
        }),
        toolbar.helpLine("stack", "Group by application. Right-click a section’s stack to follow the global setting.", groupsApps({})),
    })
    return header, guide
end

local function groupHeader(group)
    return ui.row({ height = 34, gap = 6, align = "center" }, {
        windowHeading(group.label, #group.cards), groupingButton(group),
    })
end

-- Dashboard and Overview use the same connector abbreviations and colors.
local function outputStickers()
    local names = {}
    for name in pairs(v.areas) do table.insert(names, name) end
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

windows.outputStickers = outputStickers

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

local hoverId, hoverDeadline, hoverCard, hoverKey

-- Share the preview across card actions, but ignore late leave events from a sibling.
local function onWindowHover(state, key)
    local id = key:match("^close:(.+)$") or key:match("^move%-here:(.+)$") or key
    if state == "true" then
        if not v.interactive() or draggingId or hoverKey == key then return end
        if hoverId ~= id then hoverDeadline = v.dashboard and hoverEnabled and (noctalia.nowMs() + 300) or nil end
        hoverId, hoverKey = id, key
    elseif hoverKey == key then
        hoverId, hoverDeadline, hoverKey = nil, nil, nil
    else
        return
    end
    v.render()
end

-- A group request must still match the filtered scope when the user confirms.
local function validClose(request)
    if not v.dashboard or not v.interactive() or v.showingHelp then return false end
    local group = usage.confirmedGroup(v.openWindows, request)
    return group and groupsApps(group)
end

-- Request a normal close so the application can still prompt to save changes.
local function closeWindow(id)
    local command = compositor.closeCommand(id)
    if command then windowAction(command, "close") end
end

-- Callers validate the original membership before dispatching normal close requests.
function windows.closeMembers(members)
    if not v.interactive() then return end
    for _, member in ipairs(members) do closeWindow(member.id) end
end

-- Reject stale clicks if focus moved to a different workspace while hovering.
local function moveHereButton(id, workspace)
    local key = "move-here:" .. id
    return ui.row({
        key = key, width = 20, height = 20, radius = v.dashboardStyle.radius or 10,
        align = "center", justify = "center", fill = "surface", tooltip = "Move here",
        onHover = "onWindowHover",
        onClick = function()
            if hoverKey ~= key or not v.interactive() or draggingId or not v.windowMatches then return end
            if usage.moveHereWorkspace(v.openWindows[1], id) == workspace then moveWindow(id, workspace) end
        end,
    }, { ui.glyph({ name = "arrow-bar-to-down", size = 16, color = hoverKey == key and "primary" or "on_surface" }) })
end

-- Keep actions outside the drag source. Dashboard groups pass a scoped close request.
local function withCardActions(body, id, width, height, request)
    local children = { body }
    if hoverId == id and not draggingId then
        local overClose = hoverKey == "close:" .. id
        local close = ui.row({
            key = "close:" .. id, width = 20, height = 20, radius = v.dashboardStyle.radius or 10,
            align = "center", justify = "center", fill = "surface", tooltip = request and request.prompt or "Close window",
            onHover = "onWindowHover",
            onClick = function()
                if hoverKey ~= "close:" .. id or not v.interactive() or draggingId then return end
                if request then
                    pendingClose = request
                    choosingSort = false
                    v.render()
                else
                    closeWindow(id)
                end
            end,
        }, { ui.glyph({ name = "x", size = 16, color = overClose and "error" or "on_surface" }) })
        local workspace = v.windowMatches and usage.moveHereWorkspace(v.openWindows[1], id)
        if workspace then
            table.insert(children, ui.row({ height = 20, width = 44, gap = 4 }, {
                moveHereButton(id, workspace), close,
            }))
        else
            table.insert(children, close)
        end
    end
    return ui.column({ key = "card:" .. id, width = width, height = height, gap = -height, align = "end" }, children)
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

-- Keep older drag handles separate from the card's click and hover targets.
local function withGrip(body, input, tooltip)
    return ui.row({ key = input.key, width = input.width + GRIP, height = input.height }, {
        body, windowDragSource({
            key = input.key, previewAncestor = 1, width = GRIP, height = input.height,
            align = "center", justify = "center", onClick = input.onClick, tooltip = tooltip,
        }, { ui.glyph({ name = "menu-2", size = 16, color = "on_surface_variant" }) }),
    })
end

-- Overview exposes inactive workspace destinations only to opted-in Umbriel drags.
local function overviewDrag()
    local group = v.openWindows[1]
    return v.windowMatches and not v.controls.windowMenu and group and group.spaces and canDrag(group)
end

function windows.overviewGrip(card)
    return card.movable and overviewDrag() and noctalia.getConfig("use_drag_handles") and GRIP or 0
end

-- A drop may arrive after search, monitor or workspace changes. Reject hidden
-- sources and resolve the destination's current output and index from its ID.
local function workspaceDrop(id, workspace)
    if not overviewDrag() then return end
    for _, card in ipairs(v.windowMatches) do
        if card.id == id then
            local target = usage.moveDestination(v.openWindows[1], id, workspace, true)
            if target then windowAction(compositor.moveCommand(id, target), "move") end
            return
        end
    end
end

-- Keep the filter button clickable; only drag hit-testing uses its wrapper.
function windows.workspaceTarget(space, button, width)
    if not overviewDrag() then return button end
    return ui.dropZone({
        key = "drop:" .. space.workspace, accepts = { dragType }, value = space.workspace,
        width = width, height = 32, radius = 8, onDrop = workspaceDrop,
    }, { button })
end

-- Only act on the original window. Move destinations are rechecked by moveWindow.
function windows.onMenuAction(action, id)
    if not v.interactive() or v.showingHelp then return end
    if v.windowMatches then
        local selected = v.windowMatches[v.windowIndex]
        if not selected or selected.id ~= id then return end
        if action == "focus" then return windows.focus(id) end
        if action == "close" then return closeWindow(id) end
    elseif not v.dashboard then
        return
    end
    local workspace = action:match("^move:(.+)$")
    if workspace then moveWindow(id, workspace) end
end

-- Recheck both visible tiles and the required compositor action at release.
local function swapDrop(id, target)
    if not overviewDrag() or not v.openWindows[1].swaps or id ~= draggingId or id == target then return end
    local scope = usage.swapTargets(v.windowMatches, id, v.openWindows[1].swaps)[target]
    if scope then
        windowAction(compositor.swapCommand(id, target, scope), "swap")
    end
end

-- Replace only destination cards during a drag. The host highlights the hovered zone.
local function swapTarget(card, visual, width, height)
    return ui.dropZone({
        key = "swap:" .. card.id, accepts = { dragType }, value = card.id, onDrop = swapDrop,
        width = width, height = height, radius = v.dashboardStyle.radius or 14,
    }, { ui.column({ width = width, height = height, gap = -height }, {
        visual, ui.row({ width = width, height = height, align = "center", justify = "center" }, {
            ui.row({ width = 36, height = 36, radius = 18, fill = "primary", align = "center", justify = "center" }, {
                ui.glyph({ name = "arrows-exchange", size = 22, color = "on_primary" }),
            }),
        }),
    }) })
end

-- Overlay one focusable button because layout containers don't receive right-clicks.
-- Keep the close corner outside that button, as in Dashboard's non-drag cards.
function windows.overviewCard(card, visual, width, height, tooltip)
    local id = card.id
    if not v.interactive() then return visual end
    if hoverId == id then hoverCard = card end
    local input = {
        key = id, width = width, height = height, onHover = "onWindowHover",
        tooltip = tooltip .. " · Right-click for actions",
        onClick = function() windows.focus(id) end,
        onRightClick = function()
            if not v.interactive() or not v.windowMatches then return end
            v.controls.dockGroup = nil
            v.controls.windowId = id
            if v.controls.windowMenu == id or menu.window(card, v.openWindows[1], true, outputStickers()) then
                -- Native dismissal has no callback. Restore search behind the popup.
                v.refocus()
                v.controls.windowMenu = nil
            else
                v.controls.windowMenu = id
            end
            v.render()
        end,
    }
    local grip = windows.overviewGrip(card) > 0
    local swaps = card.movable and card.tiled and overviewDrag() and v.openWindows[1].swaps
        and not noctalia.getConfig("always_show_drop_targets")
    if swaps and swapTargets and swapTargets[id] then
        return swapTarget(card, visual, width + (grip and GRIP or 0), height)
    end
    local hint = swaps and "Drag to a workspace or swap with another tile" or "Drag to a workspace"
    local body
    if card.movable and overviewDrag() and not grip then
        input.focusable = true
        input.tooltip ..= " · " .. hint
        body = windowDragSource(input, { visual })
    else
        input.variant = "ghost"
        body = ui.column({ width = width, height = height, gap = -height }, { visual, ui.button(input) })
    end
    body = withCardActions(body, id, width, height)
    if grip then return withGrip(body, input, hint) end
    return body
end

-- Recheck the current selection before accepting callbacks from a previous render.
-- A move also resolves its destination against the latest compositor snapshot.
function windows.overviewAction(id, action, workspace)
    local selected = v.windowMatches and v.windowMatches[v.windowIndex]
    if not v.interactive() or not selected or selected.id ~= id or v.controls.windowMenu ~= id then return end
    v.controls.windowMenu = nil
    v.refocus()
    if action == "move" then moveWindow(id, workspace)
    elseif action == "close" then closeWindow(id)
    elseif action == "focus" then windows.focus(id) end
    v.render()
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
    local app = v.byId[window.app]
    return ui.column({
        key = "hover-preview", width = width, height = height, padding = 6, gap = 4,
        align = "center", fill = "surface", radius = 12, border = "primary", borderWidth = 1,
    }, {
        ui.row({ width = imageWidth, height = imageHeight, align = "center", justify = "center" }, {
            path and ui.image({ path = path, width = imageWidth, height = imageHeight, fit = "contain" })
                or v.appIcon(app, "on_surface", 40),
        }),
        ui.label({ text = (window.title or (app and app.name) or window.fallback) .. " · " .. window.location,
            maxLines = 1, maxWidth = width - 16, fontSize = 12, color = "on_surface" }),
    })
end

-- The dock and Overview can show the same window. Share the existing opt-in
-- batch and never expose a previous capture to a passive output.
function windows.snapshot(id)
    if not v.interactive() or windowStyle() ~= "preview" or not id or id == "" then return nil end
    if not table.find(previewIds, id) then
        if #previewIds >= 12 then return nil end
        table.insert(previewIds, id)
    end
    return previewPaths[id]
end

-- Compose the compact inline preview used by Dashboard and the dock.
local function previewCard(window, title, icon, width)
    local path = windows.snapshot(window.id)
    return {
        ui.row({ width = 102, height = 68, radius = 6, fill = v.dashboardStyle.segment, align = "center", justify = "center" }, {
            path and ui.image({ path = path, width = 102, height = 68, fit = "contain" }) or icon,
        }),
        ui.column({ gap = 4 }, {
            ui.label({ text = title, maxLines = 1, maxWidth = width - 136, color = "on_surface" }),
            ui.label({ text = window.location, fontSize = 12, maxLines = 1, maxWidth = width - 136, color = "on_surface_variant" }),
        }),
    }
end

-- Use the row's 4 px gutter for the rear outline without shifting the icon or hit target.
local function stackedGroup(card, content)
    local offset = 3
    local rear = ui.box({
        width = card.width - 6, height = card.height, radius = card.radius,
        border = "primary/0.65", borderWidth = 1,
    })
    local stack = ui.column({ width = card.width, height = card.height + offset, justify = "end", align = "center" }, { rear })
    return ui.column({ width = card.width, height = card.height, gap = -(card.height + offset) }, {
        stack, ui.row(card, content),
    })
end

-- A focus-only picker lists individual windows without regrouping or destructive actions.
-- Normal Dashboard sections omit focusOnly and retain their full controls.
local function appendWindowCards(rows, group, columns, width, style, rowHeight, focusOnly)
    -- Group after sorting so expanded members follow the same order.
    local cards = focusOnly and group.cards or usage.sortedWindows(group.cards, v.profile.windowSort, v.byId)
    local states
    if not focusOnly and groupsApps(group) then
        local key = (group.scope or "flat") .. ":" .. (group.scopeId or "")
        states = expanded[key] or {}
        expanded[key] = states
        cards = usage.applicationCards(cards, states)
    end
    local drag = not focusOnly and canDrag(group)
    local handles = drag and noctalia.getConfig("use_drag_handles")
    local stickers = style == "icons" and not group.label and outputStickers()
    if style == "icons" then
        -- The count overlays the icon, so grouping needs no extra space.
        local cellWidth = stickers and 54 or 40
        if handles then cellWidth += GRIP end
        columns = math.max(1, math.floor((width + 6) / (cellWidth + 6)))
        width = cellWidth
    end
    local cells = {}
    for index, window in ipairs(cards) do
        local grip = handles and window.movable and not window.members
        local bodyWidth = grip and width - GRIP or width
        local app = v.byId[window.app]
        local title = window.title or (app and app.name) or window.fallback
        local size = style == "compact" and 20 or 28
        local icon = v.appIcon(app, "on_surface", size)
        if window.members then icon = styles.countedIcon(icon, size, #window.members) end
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
        local tooltip, request, open
        local cardId = window.id
        if window.members then
            -- The same application can have separate close targets on several monitors.
            cardId = (group.scope or "flat") .. ":" .. (group.scopeId or "") .. ":" .. window.id
            request = {
                scope = group.scope, scopeId = group.scopeId, id = window.id, members = window.members,
                prompt = "Close all " .. #window.members .. " " .. title .. " windows",
            }
            open = states[window.id]
            local count = tostring(#window.members)
            tooltip = (open and "Collapse " or "Expand ") .. title .. " (" .. count .. ")"
            if sticker then tooltip ..= " · " .. output end
            if style ~= "icons" then
                table.insert(content, ui.label({ text = title, color = "on_surface", maxLines = 1, maxWidth = width - 130 }))
                table.insert(content, ui.spacer({ flexGrow = 1 }))
                table.insert(content, ui.glyph({ name = open and "chevron-down" or "chevron-right", size = 16, color = "primary" }))
            end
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
        local canHover = not focusOnly and v.interactive() and cardId and cardId ~= ""
        if canHover and hoverId == cardId then hoverCard = window end
        local input = {
            key = cardId, width = bodyWidth, height = rowHeight - 4,
            onHover = canHover and "onWindowHover" or nil,
            tooltip = tooltip or (title .. " · " .. window.location),
            onClick = function()
                if window.members then
                    states[window.id] = not states[window.id]
                    v.render()
                else
                    windows.focus(window.id)
                end
            end,
        }
        local card = {
            width = bodyWidth, height = rowHeight - 4, gap = 8, align = "center",
            paddingH = style == "icons" and 0 or 10, justify = style == "icons" and "center" or nil,
            radius = v.dashboardStyle.radius or 10, border = "on_surface/0.15", borderWidth = 1,
        }
        -- Highlight only the group toggle, leaving its expanded windows unchanged.
        if window.members then
            card.border = open and "primary" or "primary/0.65"
            -- Mask the rear outline behind the collapsed card's contents.
            card.fill = open and "primary/0.18" or "surface/0.95"
        end
        local body
        if not focusOnly and v.interactive() and window.movable and not window.members and group.targets and group.targets[1] then
            input.tooltip ..= " · Right-click to move"
            input.onRightClick = function()
                if not v.interactive() then return end
                if menu.window(window, group, false, outputStickers()) then
                    v.refocus()
                else
                    movingId = window.id
                end
                v.render()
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
            body = window.members and not open and stackedGroup(card, content) or ui.row(card, content)
        end
        if canHover then body = withCardActions(body, cardId, bodyWidth, input.height, request) end
        if grip then body = withGrip(body, input, "Drag to a destination in Open windows") end
        table.insert(cells, body)
        if #cells == columns or index == #cards then
            table.insert(rows, ui.row({ gap = 6, height = rowHeight }, cells))
            cells = {}
        end
    end
end

-- Keep the dock picker compact while allowing full Dashboard rows to fit without scrolling.
local DOCK_SCROLL_INSET = 8
local WINDOW_SCROLL_INSET = 16
-- Reserve space even when the scrollbar is hidden so cards don't shift as results change.
local SCROLLBAR_GUTTER = 16

-- The dock chooser uses the same opt-in snapshots and fallback icons as Dashboard.
-- Limit its footprint to two rows so the launcher stays usable above it.
function windows.picker(cards, width)
    local preview = windowStyle() == "preview"
    local rowHeight = preview and 84 or 58
    local columns = math.min(#cards, math.max(1, math.floor(width / 340)))
    local rows = {}
    appendWindowCards(rows, { cards = cards }, columns, math.floor((width - DOCK_SCROLL_INSET) / columns) - 6,
        preview and "preview" or "details", rowHeight, true)
    local height = math.min(2, #rows) * rowHeight + DOCK_SCROLL_INSET
    return ui.scroll({ key = "dock-windows", height = height }, rows)
end

-- Each monitor has its own scrollbar inside the full column width.
local function outputColumns(width, style, rowHeight, gridHeight)
    local columns, longest = {}, 0
    for _, group in ipairs(v.openWindows) do
        local rows = {}
        appendWindowCards(rows, group, 1, width - SCROLLBAR_GUTTER, style, rowHeight)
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
            v.render()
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

-- Replace the grid with one confirmation row, even in the smallest window layout.
local function closeChooser(request)
    return ui.row({ key = "window-close-group", height = windowGridHeight, align = "center", gap = 8 }, {
        ui.label({ text = request.prompt .. "?", maxLines = 1, maxWidth = v.cardWidth - 230 }),
        ui.button({ text = "Cancel", controlSize = "sm", onClick = function()
            pendingClose = nil
            v.render()
        end }),
        ui.button({ text = "Close all", controlSize = "sm", onClick = function()
            if pendingClose ~= request then return end
            pendingClose = nil
            if validClose(request) then
                windows.closeMembers(request.members)
            end
            v.render()
        end }),
    })
end

-- Size the window grid or inline chooser within the dashboard's remaining budget.
local function windowGrid(layout, minimum, budget)
    local rows = {}
    local available = v.cardWidth + 6
    local grouped = layout ~= "flat"
    local style = windowStyle()
    local details = style == "details" or (style == "auto" and not grouped)
    local rowHeight = style == "preview" and 84 or (details and 58 or 40)
    local maximum = noctalia.getConfig("window_max_rows")
    local function gridHeight(count, headings)
        return usage.windowGridHeight(count, minimum, maximum, rowHeight, headings,
            budget - WINDOW_SCROLL_INSET) + WINDOW_SCROLL_INSET
    end
    if pendingClose then
        windowGridHeight = gridHeight(1, {})
        return closeChooser(pendingClose)
    end
    if movingId then
        local group = v.openWindows[1]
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
    if #v.openWindows == 0 then
        if minimum == 0 then return styles.noMatches() end
        windowGridHeight = gridHeight(0, {})
        local message = #v.allWindows > 0 and styles.noMatches() or ui.label({ text = "No open windows", color = "on_surface_variant" })
        return ui.column({ key = "empty-windows", height = windowGridHeight }, { message })
    end
    if layout == "columns" and #v.openWindows <= math.floor(available / 250) then
        return outputColumns(math.floor(available / #v.openWindows) - 6, style, rowHeight, gridHeight)
    end
    local gridWidth = available - SCROLLBAR_GUTTER
    local columns = math.max(1, math.floor(gridWidth / 250))
    local width = style == "icons" and gridWidth - 6 or math.floor(gridWidth / columns) - 6
    local headings, cardRows = {}, 0
    for _, group in ipairs(v.openWindows) do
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

-- Clear per-frame capture candidates before either layout renders.
function windows.begin(view)
    v = view
    -- Build once per frame, including after a window or filter changes mid-drag.
    local scope = draggingId and v.windowMatches and v.openWindows[1] and v.openWindows[1].swaps
    swapTargets = scope and usage.swapTargets(v.windowMatches, draggingId, scope)
    previewIds, hoverCard, windowGridHeight = {}, nil, 0
    if not v.dashboard or v.showingHelp or #v.allWindows == 0 then movingId = nil end
    if pendingClose and not validClose(pendingClose) then pendingClose = nil end
    if not v.dashboard or movingId or draggingId then choosingSort = false end
end

-- Return the heading and body within the height left by the other cards.
function windows.section(minimum, budget, hoverSpace)
    if hoverEnabled then budget = math.min(budget, hoverSpace - hoverSizes.small.height) end
    local layout = windowLayout()
    local title, guide = overviewHeader(layout)
    return title, guide or windowGrid(layout, minimum, budget)
end

-- Release old captures on layout changes, even if no window section was built.
function windows.finish()
    -- Revalidate against the rendered cards after filtering, grouping or entering Help.
    if not hoverCard then hoverId, hoverDeadline, hoverKey = nil, nil, nil end
    local showHover = v.dashboard and hoverEnabled and hoverCard and not hoverCard.members and not hoverDeadline
    if showHover and windowStyle() ~= "preview" then previewIds = { hoverId } end
    -- Only request snapshots for individual cards, never for collapsed groups or Help.
    local signature = table.concat(previewIds, "\n")
    if v.interactive() and requested ~= signature then
        requested = signature
        noctalia.state.set("previewRequest", { output = v.outputName, ids = previewIds })
    end
end

-- Overlap the lower dashboard without moving the grid or its hover targets.
function windows.overlay(panel, hoverSpace)
    if not hoverEnabled then return panel end
    local children = { panel }
    local available = hoverSpace - windowGridHeight
    local height = math.min(hoverSize.height, math.max(hoverSizes.small.height, available))
    local width = math.floor(hoverSize.width * height / hoverSize.height)
    if hoverCard and not hoverCard.members and not hoverDeadline then table.insert(children, hoverPanel(hoverCard, width, height)) end
    return ui.column({ height = v.dashboardHeight, gap = -(height + hoverFooter), align = "center" }, children)
end

windows.hoverFooter = hoverFooter
windows.onWindowHover = onWindowHover
windows.onWindowDragStart = onWindowDragStart
windows.onWindowDragEnd = onWindowDragEnd

-- Escape dismisses the active inline window chooser before closing the dashboard.
function windows.cancelChooser()
    if v.controls.windowMenu then
        v.controls.windowMenu = nil
        v.refocus()
        return true
    end
    if pendingClose then
        pendingClose = nil
        return true
    end
    if choosingSort then
        choosingSort = false
        return true
    end
    if not movingId then return false end
    movingId = nil
    return true
end

function windows.awaitingHover()
    return hoverDeadline ~= nil
end

-- Consume the timer once so later frames don't redraw an unchanged preview.
function windows.hoverReady()
    if not hoverDeadline or noctalia.nowMs() < hoverDeadline then return false end
    hoverDeadline = nil
    return true
end

function windows.updatePreviews(paths)
    previewPaths = paths or {}
    if requested ~= "" then v.render() end
end

-- Focus loss clears pointer state; leaving a workspace also clears expansion.
function windows.reset(workspaceChanged)
    if workspaceChanged then expanded = {} end
    movingId, draggingId, pendingClose, choosingSort = nil, nil, nil, false
    hoverId, hoverDeadline, hoverKey, previewPaths, requested = nil, nil, nil, {}, ""
end

return windows
