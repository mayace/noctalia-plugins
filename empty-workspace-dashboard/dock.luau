local usage = require("./usage.luau")
local styles = require("./styles.luau")
local menu = require("./context_menu.luau")
local dock = { stripHeight = 54 + 2 * 6 } -- icon hit area plus vertical padding
local page = 1

-- Left-click keeps the preview picker; stock right-click uses it too.
local function toggle(v, entry)
    v.controls.dockClose = nil
    if v.controls.dockGroup == entry.key then
        v.controls.dockGroup = nil
    else
        v.controls.dockGroup = entry.key
    end
    v.render()
end

-- Return keyboard input to search after a dock action.
local function dismiss(v)
    v.controls.dockGroup, v.controls.dockClose = nil, nil
    v.refocus()
    v.render()
end

-- Share the explicit desktop action between the menu and middle-click shortcut.
local function newWindow(v, app)
    if not v.interactive() then return end
    if v.controls.dockGroup then dismiss(v) end
    v.launch(app, true)
end

-- The inline picker supplies its original entry; native menus deliver only a key.
-- Never substitute a newly opened window for one shown when the menu opened.
function dock.activate(v, windows, action, key, original)
    original = original or v.controls.dockMenuEntry
    v.controls.dockMenuEntry = nil
    for _, entry in ipairs(usage.dockEntries(v.pins, v.allWindows)) do
        if entry.key == key then
            if action == "close" then
                if not v.interactive() or not original or original.key ~= key
                    or not usage.sameWindowMembers(original.windows, entry.windows) then return end
                if #entry.windows == 1 then
                    dismiss(v)
                    windows.closeMembers(entry.windows)
                else
                    v.controls.dockGroup, v.controls.dockClose = key, entry
                    v.render()
                end
                return
            end
            local app = v.byId[entry.app]
            if app and action == "new" then return newWindow(v, app) end
            if app and (action == "pin" or action == "unpin") then
                local pinned = table.find(v.profile.pins, app.id) ~= nil
                if pinned == (action == "unpin") then v.togglePin(app) end
                return
            end
            for _, card in ipairs(entry.windows) do
                if action == "focus:" .. card.id then return windows.focus(card.id) end
            end
            return
        end
    end
end

-- Confirm only the exact set presented for this app, across all workspaces.
function dock.confirmClose(v, windows, request)
    if not v.interactive() or v.controls.dockClose ~= request or v.controls.dockGroup ~= request.key then return end
    dismiss(v)
    for _, entry in ipairs(usage.dockEntries(v.pins, v.allWindows)) do
        if entry.key == request.key and usage.sameWindowMembers(request.windows, entry.windows) then
            windows.closeMembers(request.windows)
            return
        end
    end
end

-- Build the dialog only after the dock has revalidated the pending window set.
function dock.confirmation(v, windows)
    local request = v.controls.dockClose
    if not request then return nil end
    local app = v.byId[request.app]
    return {
        title = app and app.name or request.fallback or "Close windows",
        message = "Close all " .. #request.windows .. " windows across all monitors and workspaces?",
        confirmLabel = "Close All",
        onCancel = function()
            if v.interactive() and v.controls.dockClose == request then dismiss(v) end
        end,
        onConfirm = function() dock.confirmClose(v, windows, request) end,
    }
end

-- Use the same close action for the inline picker and native menu fallback.
local function actions(v, windows, entry, app)
    local items = {}
    if app then
        local pinned = table.find(v.profile.pins, app.id) ~= nil
        table.insert(items, ui.button({
            key = "dock-new-window", text = "New Window", controlSize = "sm", variant = "primary",
            onClick = function() newWindow(v, app) end,
        }))
        table.insert(items, ui.button({
            key = "dock-toggle-pin", text = pinned and "Unpin from Dock" or "Pin to Dock", controlSize = "sm",
            onClick = function()
                if not v.interactive() then return end
                dismiss(v)
                v.togglePin(app)
            end,
        }))
    end
    local close = menu.dockCloseLabel(entry)
    if close then
        table.insert(items, ui.button({
            key = "dock-close", text = close, controlSize = "sm", variant = "destructive",
            onClick = function() dock.activate(v, windows, "close", entry.key, entry) end,
        }))
    end
    table.insert(items, ui.button({
        key = "dock-dismiss", text = "Cancel", variant = "ghost", controlSize = "sm",
        onClick = function() dismiss(v) end,
    }))
    return ui.row({ align = "center", gap = 10 }, items)
end

-- Keep the app actions and window list together above the icon strip.
local function popup(v, windows, entry, width)
    local app = v.byId[entry.app]
    local padding = 12
    local innerWidth = width - 2 * padding
    local content = {
        ui.row({ align = "center", gap = 8 }, {
            v.appIcon(app, "on_surface", 22),
            ui.label({ text = app and app.name or entry.fallback, fontWeight = "bold",
                maxWidth = innerWidth - 30, maxLines = 1, color = "on_surface" }),
        }),
        actions(v, windows, entry, app),
    }
    if #entry.windows > 0 then
        table.insert(content, ui.box({ width = innerWidth, height = 1, fill = "on_surface/0.18" }))
        table.insert(content, windows.picker(entry.windows, innerWidth))
    end
    return ui.column({
        width = width, padding = padding, gap = 6, radius = 16, fill = "surface/0.85",
        border = "primary/0.35", borderWidth = 1,
    }, content)
end

local pinDragType = "dashboard-dock-pin"

-- The host highlights the nearest marker. Limit hit slop to the pinned row by
-- keeping these zones inside it, away from page arrows and running-only apps.
local function insertion(v, anchor, side, neighbor)
    return ui.dropZone({
        key = side .. ":" .. anchor, accepts = { pinDragType }, value = anchor,
        width = 6, height = 42, radius = 3, hitSlop = 25,
        onDrop = function(source, target)
            if not v.interactive() or source == target or source == neighbor then return end
            v.movePin(source, target, side)
        end,
    }, {})
end

-- Launch idle pins, focus a single window or open the app menu. Only visible
-- pins with another destination on this page receive a drag source.
local function item(v, windows, entry, draggable)
    local app = v.byId[entry.app]
    local count = #entry.windows
    local name = app and app.name or entry.fallback
    local tooltip = name
    if count == 1 then
        tooltip = name .. " · " .. entry.windows[1].location
    elseif count > 1 then
        tooltip = name .. " · " .. count .. " windows"
    end
    local grip = draggable and noctalia.layer.supportsButtonMiddleClick
        and not noctalia.layer.supportsDragSourceMiddleClick
    local visual = ui.column({
        width = 50, height = 54, align = "center", justify = "center", gap = 3,
        radius = v.dashboardStyle.radius or 10,
        fill = entry.key == v.controls.dockGroup and "primary/0.20" or "surface/0",
    }, {
        styles.countedIcon(v.appIcon(app, "on_surface", 42), 42, count),
        ui.box({ width = grip and 20 or 5, height = 5, radius = 3,
            fill = count > 0 and "primary" or (grip and "on_surface/0.35" or "surface/0") }),
    })
    -- Noctalia hit-tests the topmost child. Keep the button above the icon and
    -- limit its opacity so the hover fill doesn't obscure the icon or badges.
    local input = {
        key = "dock:" .. entry.key, width = 50, height = 54, variant = "ghost", opacity = 0.20, tooltip = tooltip,
        onClick = function()
            if not v.interactive() then return end
            if count > 1 then
                toggle(v, entry)
            elseif count == 1 then
                windows.focus(entry.windows[1].id)
            else
                v.launch(app)
            end
        end,
        onRightClick = function()
            if not v.interactive() then return end
            local pinned = app and table.find(v.profile.pins, app.id) ~= nil
            if menu.dock(entry, app, pinned) then
                v.controls.dockMenuEntry = entry
                -- Clear the inline picker and restore search before native dismissal.
                dismiss(v)
            else
                toggle(v, entry)
            end
        end,
    }
    if app and noctalia.layer.supportsButtonMiddleClick then
        input.onMiddleClick = function() newWindow(v, app) end
    end
    if draggable and not grip then
        return ui.dragSource({
            key = input.key, dragType = pinDragType, payload = entry.app, width = 50, height = 54,
            tooltip = tooltip .. " · Drag to reorder", onClick = input.onClick, onRightClick = input.onRightClick,
            onMiddleClick = input.onMiddleClick, focusable = true,
        }, { visual })
    end
    local control
    if grip then
        -- Button-only middle-click builds still need a separate drag target.
        input.height = 42
        control = ui.column({ width = 50, height = 54 }, {
            ui.button(input),
            ui.dragSource({
                key = "grip:" .. entry.key, dragType = pinDragType, payload = entry.app,
                width = 50, height = 12, previewAncestor = 2, tooltip = "Drag to reorder " .. name,
                onClick = input.onClick, onRightClick = input.onRightClick,
            }, {}),
        })
    else
        control = ui.button(input)
    end
    return ui.column({ key = "item:" .. entry.key, width = 50, height = 54, gap = -54 }, {
        visual, control,
    })
end

-- Build one page within the layout's available width. Keep picker state keyed by
-- application, not index: windows can change while the launcher is visible.
function dock.panel(v, windows, width)
    local entries = usage.dockEntries(v.pins, v.allWindows)
    if #entries == 0 then
        page, v.controls.dockGroup, v.controls.dockClose = 1, nil, nil
        return nil
    end
    local available = width - 24 - 8 -- padding and divider
    local capacity = math.max(1, math.floor(available / 56))
    if #entries > capacity then capacity = math.max(1, math.floor((available - 96) / 56)) end
    local pages = math.ceil(#entries / capacity)
    page = math.min(page, pages)
    local items = {}
    local function arrow(delta, glyph, tooltip)
        table.insert(items, ui.button({
            glyph = glyph, tooltip = tooltip, variant = "ghost", controlSize = "sm",
            onClick = function()
                page = (page - 1 + delta) % pages + 1
                v.controls.dockGroup = nil
                v.render()
            end,
        }))
    end
    if pages > 1 then arrow(-1, "chevron-left", "Previous dock apps") end
    local first = (page - 1) * capacity + 1
    local last = math.min(#entries, first + capacity - 1)
    local lastPin = math.min(#v.pins, last)
    -- The custom branch added interactive outputs after layer dragging. Stock
    -- panel-only builds also expose both UI constructors, so those alone aren't enough.
    local reorder = lastPin > first and noctalia.layer.supportsInteractiveOutput
        and ui.dragSource and ui.dropZone
    local pinItems = {}
    local selected
    for index = first, last do
        local entry = entries[index]
        if index > first and entries[index - 1].pinned and not entry.pinned then
            table.insert(items, ui.box({ width = 1, height = 36, fill = "on_surface/0.35" }))
        end
        if entry.key == v.controls.dockGroup then selected = entry end
        if reorder and entry.pinned then
            local previous = index > first and entries[index - 1].app or nil
            table.insert(pinItems, insertion(v, entry.app, "before", previous))
            table.insert(pinItems, item(v, windows, entry, true))
            if index == lastPin then
                table.insert(pinItems, insertion(v, entry.app, "after"))
                table.insert(items, ui.row({ key = "dock-pins", gap = 0, align = "center" }, pinItems))
            end
        else
            table.insert(items, item(v, windows, entry, false))
        end
    end
    if pages > 1 then arrow(1, "chevron-right", "Next dock apps") end
    local request = v.controls.dockClose
    if request and (not selected or request.key ~= selected.key
        or not usage.sameWindowMembers(request.windows, selected.windows)) then
        -- Dismiss rather than replacing confirmation with a different action under the pointer.
        v.controls.dockClose, selected = nil, nil
        if v.interactive() then v.refocus() end
    end
    if not selected then v.controls.dockGroup = nil end
    local strip = ui.row({ height = dock.stripHeight, justify = "center", align = "center" }, {
        ui.row({ key = "dock", paddingH = reorder and 6 or 12, paddingV = 6, gap = 6, align = "center",
            fill = v.dashboardStyle.toolbar, radius = v.dashboardStyle.radius or 22,
            border = v.dashboardStyle.border, borderWidth = 1 }, items),
    })
    -- Confirmation floats above the whole dashboard instead of occupying picker space.
    if not selected or v.controls.dockClose then return strip end
    return ui.column({ key = "picker:" .. selected.key, gap = 8 }, {
        popup(v, windows, selected, width), strip,
    })
end

return dock
