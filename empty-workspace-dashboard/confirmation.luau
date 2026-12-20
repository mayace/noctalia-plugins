local confirmation = {}

-- The backdrop intercepts pointer input, but Tab can still reach controls behind it.
-- Noctalia retains enabled on reused nodes, so restore it explicitly on fresh trees.
local function backgroundInput(node, blocked)
    local props = node.props
    if node.type == "button" or node.type == "input" then
        props.enabled = not blocked and props.enabled ~= false
        if blocked and node.type == "input" then props.focus = false end
    elseif blocked then
        if node.type == "drag_source" then props.focusable = false end
        props.onClick = nil
    end
    for _, child in ipairs(node.children or {}) do backgroundInput(child, blocked) end
end

-- Keep the panel mounted at the center of the usable output. An optional request
-- supplies title, message, confirmLabel, onConfirm and onCancel for a destructive action.
function confirmation.wrap(panel, area, request)
    local width, height = area.width, area.height
    backgroundInput(panel, request ~= nil)
    local layers = {
        ui.column({ width = width, height = height, align = "center", justify = "center" }, { panel }),
    }
    if request then
        -- The dialog is a sibling above the backdrop, so clicks inside it never cancel.
        table.insert(layers, ui.box({ key = "confirmation-backdrop", width = width, height = height,
            fill = "#00000080", onClick = request.onCancel }))
        local dialogWidth, dialogHeight = 440, 168
        table.insert(layers, ui.column({
            key = "confirmation-dialog", width = dialogWidth, height = dialogHeight,
            translateY = math.floor((height - dialogHeight) / 2), padding = 20, gap = 12,
            justify = "center", radius = 16, fill = "surface", border = "on_surface/0.20", borderWidth = 1,
        }, {
            ui.label({ text = request.title, fontSize = 18, fontWeight = "bold", color = "on_surface",
                maxWidth = dialogWidth - 40, maxLines = 1 }),
            ui.label({ text = request.message, fontSize = 14, color = "on_surface_variant",
                maxWidth = dialogWidth - 40, maxLines = 2 }),
            ui.row({ align = "center", justify = "end", gap = 10 }, {
                ui.button({ key = "confirmation-cancel", text = "Cancel", onClick = request.onCancel }),
                ui.button({ key = "confirmation-accept", text = request.confirmLabel,
                    variant = "destructive", onClick = request.onConfirm }),
            }),
        }))
    end
    return ui.column({ width = width, height = height, align = "center", gap = -height }, layers)
end

return confirmation
