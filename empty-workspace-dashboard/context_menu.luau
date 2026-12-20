-- Native requests are only valid inside the direct right-click callback.
local menu = {}

-- Keep the complete inline chooser when the host would reject a request.
local function open(items, callback, context)
    if #items > 64 then return false end
    for _, item in ipairs(items) do
        if item.label and (#item.label == 0 or #item.label > 512) then return false end
        if item.id and #item.id > 128 then return false end
    end
    return layer.openContextMenu({ items = items, onActivate = callback, context = context })
end

-- Dashboard offers moves only; Overview also owns focus and close actions.
-- Optional stickers map output names to the same badges as the window cards.
function menu.window(card, group, overview, stickers)
    if not layer.openContextMenu then return false end
    local items = { { kind = "header", label = card.title or card.fallback } }
    if overview then table.insert(items, { id = "focus", label = "Focus" }) end
    for _, target in ipairs(card.movable and group and group.targets or {}) do
        if target.workspace ~= card.workspace then
            -- Older native menus silently ignore badges. Never hide the destination on those hosts.
            local badge = stickers and noctalia.layer.supportsContextMenuBadges and stickers[target.output] or nil
            local label = target.focused and "Move here" or (badge and "Move to" or "Move to " .. target.output)
            table.insert(items, { id = "move:" .. target.workspace, label = label, badge = badge })
        end
    end
    if overview then
        table.insert(items, { kind = "separator" })
        table.insert(items, { id = "close", label = "Close window" })
    end
    return #items > 1 and open(items, "onWindowMenuAction", card.id)
end

-- Share the exact close count between the native menu and inline picker.
function menu.dockCloseLabel(entry)
    local count = #entry.windows
    if count == 1 then return "Close Window" end
    if count > 1 then return "Close All Windows (" .. count .. ")" end
    return nil
end

-- Use stable IDs rather than window positions: the compositor can reorder the list.
function menu.dock(entry, app, pinned)
    if not layer.openContextMenu then return false end
    local items = { { kind = "header", label = app and app.name or entry.fallback } }
    if app then
        table.insert(items, { id = "new", label = "New Window" })
        table.insert(items, { id = pinned and "unpin" or "pin", label = pinned and "Unpin from Dock" or "Pin to Dock" })
        if #entry.windows > 0 then table.insert(items, { kind = "separator" }) end
    end
    for _, card in ipairs(entry.windows) do
        table.insert(items, { id = "focus:" .. card.id, label = (card.title or card.fallback) .. " · " .. card.location })
    end
    local close = menu.dockCloseLabel(entry)
    if close then
        table.insert(items, { kind = "separator" })
        table.insert(items, { id = "close", label = close })
    end
    return #items > 1 and open(items, "onDockMenuAction", entry.key)
end

return menu
