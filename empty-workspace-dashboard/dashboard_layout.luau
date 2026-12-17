local usage = require("./usage.luau")
local styles = require("./styles.luau")
local toolbar = require("./toolbar.luau")
local appViews = require("./apps.luau")

local OUTER_PAD, CARD_PAD = 12, 10
local pinRows = 3
local layout = {}

function layout.cardWidth(width)
    return width - 2 * (OUTER_PAD + CARD_PAD)
end

function layout.gridColumns(width, icons)
    return math.floor((layout.cardWidth(width) + 4) / (icons and 68 or 98))
end

local function sectionCard(v, key, title, body, width, grow)
    return styles.card(v.dashboardStyle, key, title, body, CARD_PAD, width, grow)
end

local function sectionTitle(v, title, icons, request)
    local controls = { styles.heading(v.dashboardStyle, title), styles.rule(v.dashboardStyle) }
    if request == "setAppIconsOnly" and v.query == "" then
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
    if request then
        table.insert(controls, ui.button({
            key = request, glyph = icons and "list-details" or "apps", controlSize = "sm",
            tooltip = icons and "Show icons with names" or "Show icons only", variant = "ghost",
            onClick = function()
                v.refocus()
                noctalia.state.set(request, not icons)
            end,
        }))
    end
    return ui.row({ align = "center", gap = 6 }, controls)
end

local function gridGuide(icons, text)
    return ui.column({}, {
        toolbar.helpLine("pin", text),
        icons and toolbar.helpLine("list-details", "Show names under icons") or toolbar.helpLine("apps", "Hide names and show icons only"),
    })
end

local function appList(v)
    if v.showingHelp then
        local title = sectionTitle(v, "All applications", v.profile.appIconsOnly, "setAppIconsOnly")
        return sectionCard(v, "list", title, gridGuide(v.profile.appIconsOnly,
            "Click to launch, pin in the corner. Sort by name, last opened or opening count outside search."), nil, 1)
    end
    local rows, cells = {}, {}
    local limit = math.min(v.resultLimit, #v.matches)
    local columns = layout.gridColumns(v.dashboardWidth, v.profile.appIconsOnly)
    for index = 1, limit do
        local item = v.matches[index]
        table.insert(cells, appViews.tile(v, item.app, item.key, v.profile.appIconsOnly, index == v.selected))
        if #cells == columns or index == limit then
            table.insert(rows, ui.row({ gap = 4 }, cells))
            cells = {}
        end
    end
    local top = sectionTitle(v, "All applications", v.profile.appIconsOnly, "setAppIconsOnly")
    return sectionCard(v, "list", top, appViews.results(v, rows), nil, 1)
end

local function pinGrid(v)
    local apps = usage.filterApps(v.pins, v.scores)
    if #apps == 0 then return styles.noMatches() end
    local rows, cells = {}, {}
    local icons = v.profile.pinIconsOnly
    local columns = layout.gridColumns(v.dashboardWidth, icons)
    local pinLimit = columns * pinRows
    for index = 1, math.min(pinLimit, #apps) do
        local app = apps[index]
        table.insert(cells, appViews.tile(v, app, "pin:" .. app.id, icons, false))
        if #cells == columns or index == #apps then
            table.insert(rows, ui.row({ gap = 4 }, cells))
            cells = {}
        end
    end
    local visibleRows = math.min(#rows, v.dashboardHeight >= 900 and 2 or 1)
    return ui.column({ key = "pins", height = visibleRows * (icons and 44 or 64) }, {
        ui.scroll({
            flexGrow = 1,
            onScroll = function(offset, maximum)
                if pinLimit < #apps and tonumber(maximum) - tonumber(offset) < 60 then
                    pinRows += 2
                    v.render()
                end
            end,
        }, rows),
    })
end

local function usageCard(v, title, apps, detail, width)
    if v.showingHelp then
        local text = detail == v.lastOpened and "Last opened first, based on tracked launches."
            or "Ranked by the number of tracked launches."
        return sectionCard(v, title, sectionTitle(v, title), toolbar.helpLine("history", text), width)
    end
    apps = usage.filterApps(apps, v.scores)
    local rows = {}
    if #apps == 0 then table.insert(rows, styles.noMatches()) end
    for _, app in ipairs(apps) do
        table.insert(rows, ui.row({
            key = app.id, height = 36, align = "center", gap = 8, onClick = function() v.launch(app) end,
        }, {
            v.appIcon(app, "on_surface"),
            ui.label({ text = app.name, maxLines = 1, maxWidth = width - 176, color = "on_surface" }),
            ui.spacer({ flexGrow = 1 }),
            ui.label({ text = detail(v.profile.stats[app.id]), fontSize = 12, color = "on_surface_variant" }),
            appViews.pinButton(v, app, 30),
        }))
    end
    return sectionCard(v, title, sectionTitle(v, title), ui.scroll({ flexGrow = 1 }, rows), width)
end

-- Keep the footer height fixed so the capsule doesn't move the grid or hover previews.
local function shortcutFooter(v)
    local items = {}
    local capsule = v.footerFill and (v.showingHelp or not v.failure)
    local function shortcut(keys, action)
        -- Bold keys replace the individual key outlines inside the capsule.
        local keyLabel = ui.label({ text = keys, fontSize = 12, color = "on_surface",
            fontWeight = capsule and "bold" or nil })
        table.insert(items, ui.row({ align = "center", gap = 6 }, {
            capsule and keyLabel or ui.row({ paddingH = 7, height = 22, align = "center", radius = v.dashboardStyle.radius or 5,
                fill = v.dashboardStyle.keyFill, border = v.dashboardStyle.keyBorder, borderWidth = 1 }, { keyLabel }),
            ui.label({ text = action, fontSize = 12, color = capsule and "on_surface" or "on_surface_variant" }),
        }))
    end
    if v.showingHelp then
        shortcut("Search", "Filter apps and window titles")
        shortcut("Enter", "Launch selected app")
        shortcut("Esc", "Exit help")
    elseif v.failure then
        table.insert(items, ui.label({ text = v.failure, color = "error", fontSize = 13 }))
    else
        shortcut("↑ ↓", "Select")
        shortcut("Ctrl+P/N", "Previous/next")
        shortcut("Enter", "Open")
        shortcut("Ctrl+Shift+P", "Pin")
        shortcut("Esc", "Clear")
    end
    if capsule then
        return ui.row({ key = "shortcuts", height = 32, justify = "center", align = "center" }, {
            ui.row({ height = 32, paddingH = 16, gap = 16, align = "center",
                fill = v.footerFill, radius = v.dashboardStyle.radius or 16 }, items),
        })
    end
    return ui.row({
        key = "shortcuts", height = 32, align = "center", justify = "center", gap = 16,
        fill = v.dashboardStyle.toolbar, radius = v.dashboardStyle.radius or 12, border = v.dashboardStyle.border, borderWidth = 1,
    }, items)
end

-- Allocate the remaining vertical space to windows after reserving application rows.
-- Use the controller's window instance so named layer callbacks share its state.
function layout.panel(v, windows)
    local content = { toolbar.header(v, v.showingHelp and toolbar.guide(v.profile) or v.searchInput()) }
    if #v.pins > 0 then
        local title = sectionTitle(v, "Pinned", v.profile.pinIconsOnly, "setPinIconsOnly")
        local body = v.showingHelp and gridGuide(v.profile.pinIconsOnly, "Click a favorite to launch it. Use the corner pin to remove it.") or pinGrid(v)
        table.insert(content, sectionCard(v, "pinned", title, body))
    end
    local usageRows = math.min(math.max(#v.recent, #v.frequent), math.clamp(math.floor((v.dashboardHeight - 500) / 100), 1, 5))
    local usageHeight = usageRows > 0 and (46 + 36 * usageRows) or 0
    local showApps = noctalia.getConfig("show_all") or v.query ~= ""
    local minimum = noctalia.getConfig("window_min_rows")
    local pinSpace = #v.pins == 0 and 0 or (v.dashboardHeight >= 900 and 194 or 130)
    local hoverSpace = v.dashboardHeight - windows.hoverFooter - 130 - pinSpace
    if noctalia.getConfig("show_windows") and (#v.allWindows > 0 or minimum > 0) then
        -- Reserve toolbar, footer, overview heading, gaps and one full app row.
        local gap = v.dashboardHeight >= 720 and 10 or 5
        local budget = v.dashboardHeight - 160 - 3 * gap - (showApps and 110 or 0)
        if usageHeight > 0 then budget -= usageHeight + gap end
        if #v.pins > 0 then
            local pinHeight = (v.dashboardHeight >= 900 and 2 or 1) * (v.profile.pinIconsOnly and 44 or 64)
            budget -= 46 + pinHeight + gap
        end
        local title, body = windows.section(minimum, budget, hoverSpace)
        table.insert(content, sectionCard(v, "overview", title, body))
    end
    if #v.recent > 0 or #v.frequent > 0 then
        local cards = {}
        local width = v.dashboardWidth - 2 * OUTER_PAD
        if #v.recent > 0 and #v.frequent > 0 then width = math.floor((width - 10) / 2) end
        if #v.recent > 0 then table.insert(cards, usageCard(v, "Recently opened", v.recent, v.lastOpened, width)) end
        if #v.frequent > 0 then table.insert(cards, usageCard(v, "Most opened", v.frequent, v.openCount, width)) end
        table.insert(content, ui.row({ key = "columns", height = v.showingHelp and 82 or usageHeight, gap = 10 }, cards))
    end
    if showApps then
        table.insert(content, appList(v))
    else
        table.insert(content, ui.spacer({ flexGrow = 1 }))
    end
    table.insert(content, shortcutFooter(v))
    local panel = ui.column({
        width = v.dashboardWidth, height = v.dashboardHeight,
        padding = OUTER_PAD, gap = v.dashboardHeight >= 720 and 10 or 5,
        fill = v.background, radius = v.profile.maximized and 0 or v.dashboardStyle.radius or 20,
    }, content)
    return windows.overlay(panel, hoverSpace)
end

return layout
