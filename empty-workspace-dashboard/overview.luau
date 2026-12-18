local launchpad = require("./launchpad.luau")
local overview = {}
local GAP, CAPTION = 12, 66

-- Switch content without replacing the workspace query or the app selection.
local function switcher(v)
    local function tab(label, apps)
        local active = apps == (v.windowMatches == nil)
        return ui.button({
            key = "overview:" .. label, text = label, controlSize = "sm",
            variant = active and "primary" or "ghost", enabled = apps or #v.allWindows > 0,
            onClick = function()
                v.controls.overviewApps = apps
                v.controls.dockGroup = nil
                v.refocus()
                v.render()
            end,
        })
    end
    return ui.row({ gap = 6, justify = "center", align = "center" }, {
        tab("Windows", false), tab("Apps", true),
    })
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

-- Maximize the usable preview size for the number of matches. Keep a minimum
-- width for badges and a minimum image height, scrolling on crowded outputs.
local function gridSize(count, width, height)
    local available = width - 8 + GAP -- scroll inset and trailing gap
    local limit = math.min(count, math.floor(available / (236 + GAP)))
    local columns, tileWidth, imageHeight = 1, 0, 0
    for n = 1, limit do
        local rows = math.ceil(count / n)
        local w = math.min(800, math.floor(available / n) - GAP)
        local h = math.min(math.floor((w - 16) * 9 / 16), math.floor((height + GAP) / rows) - GAP - CAPTION)
        if h > imageHeight or (n == limit and imageHeight < 80) then
            columns, tileWidth, imageHeight = n, w, h
        end
    end
    return columns, tileWidth, math.max(80, imageHeight)
end

-- Use the same monitor colors and abbreviations as Dashboard's window stickers.
local function badges(v, card, app, sticker, width)
    local children = {
        ui.row({ height = 22, paddingH = 6, gap = 5, radius = 8, align = "center", fill = "surface/0.75" }, {
            v.appIcon(app, "on_surface", 16),
            ui.label({ text = app and app.name or card.fallback, maxWidth = math.floor(width * 0.4),
                maxLines = 1, fontSize = 12, color = "on_surface" }),
        }),
        ui.spacer({ flexGrow = 1 }),
    }
    if sticker then
        table.insert(children, ui.row({ height = 18, paddingH = 5, radius = 6, align = "center", fill = sticker.fill }, {
            ui.label({ text = sticker.text, color = "#FFFFFF", fontWeight = "bold", fontSize = 10 }),
        }))
    end
    if card.workspaceLabel then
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
    local imageWidth, height = width - 16, imageHeight + CAPTION
    local visual = ui.column({
        width = width, height = height, padding = 8, gap = 4,
        radius = v.dashboardStyle.radius or 14, fill = active and "primary/0.18" or "surface/0.60",
        border = active and "primary" or "on_surface/0.15", borderWidth = 1,
    }, {
        ui.row({ width = imageWidth, height = imageHeight, align = "center", justify = "center",
            radius = v.dashboardStyle.radius or 9, fill = v.dashboardStyle.segment }, {
            path and ui.image({ path = path, width = imageWidth, height = imageHeight, fit = "contain" })
                or v.appIcon(app, "on_surface", 64),
        }),
        ui.label({ text = title, maxLines = 1, maxWidth = imageWidth, fontSize = 14, color = "on_surface" }),
        badges(v, card, app, sticker, imageWidth),
    })
    return windows.overviewCard(card, visual, width, height, title .. " · " .. card.location)
end

-- Reserve space for the search, tabs, dock and footer. A temporary menu may
-- reduce the scroll viewport but should not rearrange the cards under the pointer.
local function grid(v, windows, width)
    local cards = v.windowMatches
    local columns, tileWidth, imageHeight = gridSize(#cards, width, v.dashboardHeight - 292)
    local stickers = windows.outputStickers()
    local rows, cells = {}, {}
    for index, card in ipairs(cards) do
        table.insert(cells, tile(v, windows, card, tileWidth, imageHeight, index == v.windowIndex,
            stickers and stickers[card.output]))
        if #cells == columns or index == #cards then
            table.insert(rows, ui.row({ gap = GAP, justify = "center" }, cells))
            cells = {}
        end
    end
    if #cards == 0 then
        table.insert(rows, ui.label({ text = "No matching windows", color = "on_surface_variant" }))
    end
    local selected = cards[v.windowIndex]
    return ui.scroll({ key = "overview-windows", flexGrow = 1, gap = GAP,
        revealKey = selected and ("card:" .. selected.id) }, rows)
end

-- Reuse Launchpad's search, app grid, dock and footer in both views.
function overview.panel(v, windows)
    local selected = v.controls.windowMenu and v.windowMatches[v.windowIndex]
    local controls = selected and menu(v, windows, selected) or switcher(v)
    return launchpad.panel(v, windows, controls, grid)
end

return overview
