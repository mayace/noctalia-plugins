local styles = require("./styles.luau")

local toolbar = {}

local function bar(controls, dashboardStyle)
    return ui.row({
        key = "toolbar", align = "center", gap = 6, paddingH = 8, paddingV = 5,
        radius = dashboardStyle.radius or 12, fill = dashboardStyle.toolbar, border = dashboardStyle.border, borderWidth = 1,
    }, controls)
end

function toolbar.helpLine(glyph, text, active)
    local color = active and "primary" or "on_surface"
    return ui.row({ align = "center", gap = 6, height = 20 }, {
        ui.glyph({ name = glyph, size = 16, color = color }),
        ui.label({ text = text, fontSize = 12, color = color }),
    })
end

-- Mirror only controls currently available in the dashboard toolbar.
function toolbar.guide(profile)
    local items = {}
    if next(profile.stats) then table.insert(items, toolbar.helpLine("history-off", "Reset stats")) end
    table.insert(items, toolbar.helpLine("layout-grid", "Layout"))
    table.insert(items, toolbar.helpLine("palette", "Style"))
    table.insert(items, profile.maximized and toolbar.helpLine("minimize", "Restore") or toolbar.helpLine("maximize", "Maximize"))
    table.insert(items, toolbar.helpLine("settings", "Settings"))
    return ui.row({ flexGrow = 1, gap = 12, align = "center" }, items)
end

-- Highlight the saved preference, even if this output has fallen back to Compact.
local function layoutChoices(v, controls)
    for _, label in ipairs({ "Compact", "Dashboard", "Launchpad" }) do
        local name = string.lower(label)
        table.insert(controls, ui.button({
            key = "layout-" .. name, text = label, controlSize = "sm",
            variant = name == v.profile.layout and "primary" or "ghost",
            onClick = function()
                v.controls.choosingLayout = false
                v.refocus()
                if name == v.profile.layout then
                    v.render()
                else
                    noctalia.state.set("setLayout", name)
                end
            end,
        }))
    end
end

-- Dashboard embeds search; Compact and Launchpad position it independently.
function toolbar.header(v, search)
    local profile, dashboard = v.profile, v.dashboard
    local controlsState = v.controls
    local controls = {}
    if search then table.insert(controls, search) end
    if controlsState.choosingLayout then
        layoutChoices(v, controls)
        if dashboard then return bar(controls, v.dashboardStyle) end
        return ui.row({ align = "center", gap = 6, justify = "center" }, controls)
    end
    if dashboard and controlsState.choosingStyle then
        for _, label in ipairs(styles.names) do
            local name = string.lower(label)
            table.insert(controls, ui.button({
                key = "style-" .. name, text = label, controlSize = "sm",
                variant = name == v.styleName and "primary" or "ghost",
                onClick = function()
                    controlsState.choosingStyle = false
                    v.refocus()
                    if name == v.styleName then
                        v.render()
                    else
                        noctalia.state.set("overviewPreference", { key = "dashboard_style", value = name })
                    end
                end,
            }))
        end
        return bar(controls, v.dashboardStyle)
    end
    if controlsState.confirming or v.layout == "compact" then
        table.insert(controls, ui.label({
            text = controlsState.confirming and "Clear usage statistics?" or "Applications", color = "on_surface", fontSize = 18,
        }))
    end
    if v.layout == "compact" then table.insert(controls, ui.spacer({ flexGrow = 1 })) end
    if controlsState.confirming then
        table.insert(controls, ui.button({ text = "Cancel", controlSize = "sm", onClick = function()
            controlsState.confirming = false
            v.refocus()
            v.render()
        end }))
        table.insert(controls, ui.button({ text = "Clear", variant = "destructive", controlSize = "sm", onClick = function()
            controlsState.confirming = false
            v.refocus()
            noctalia.state.set("resetUsage", true)
        end }))
    elseif next(profile.stats) then
        table.insert(controls, ui.button({
            key = "reset", glyph = "history-off", variant = "ghost", controlSize = "sm",
            tooltip = "Reset statistics",
            onClick = function()
                controlsState.showingHelp = false
                controlsState.confirming = true
                v.render()
            end,
        }))
    end
    local tooltip = profile.layout == v.layout and "Choose launcher layout"
        or "Choose launcher layout (using Compact because space is limited)"
    table.insert(controls, ui.button({
        key = "layout", glyph = "layout-grid", variant = "ghost", controlSize = "sm",
        tooltip = tooltip,
        onClick = function()
            controlsState.confirming, controlsState.showingHelp = false, false
            controlsState.choosingLayout = true
            v.render()
        end,
    }))
    if dashboard then
        table.insert(controls, ui.button({
            key = "dashboard-style", glyph = "palette", variant = "ghost", controlSize = "sm",
            tooltip = "Choose dashboard style",
            onClick = function()
                controlsState.confirming = false
                controlsState.showingHelp = false
                controlsState.choosingStyle = true
                v.render()
            end,
        }))
    end
    if v.layout ~= "compact" then
        table.insert(controls, ui.button({
            key = "maximize", glyph = profile.maximized and "minimize" or "maximize", variant = "ghost", controlSize = "sm",
            tooltip = profile.maximized and "Restore launcher" or "Maximize launcher",
            onClick = function()
                v.refocus()
                noctalia.state.set("setMaximized", not profile.maximized)
            end,
        }))
    end
    if dashboard then
        table.insert(controls, ui.button({
            key = "dashboard-help", glyph = "info-circle", controlSize = "sm",
            variant = controlsState.showingHelp and "primary" or "ghost",
            tooltip = controlsState.showingHelp and "Close dashboard help" or "Explain dashboard controls",
            onClick = function()
                controlsState.confirming = false
                controlsState.showingHelp = not controlsState.showingHelp
                v.render()
            end,
        }))
    end
    table.insert(controls, ui.button({
        key = "settings", glyph = "settings", variant = "ghost", controlSize = "sm",
        tooltip = "Dashboard settings",
        onClick = function() noctalia.openSettings() end,
    }))
    if not dashboard then return ui.row({ align = "center", gap = 6 }, controls) end
    return bar(controls, v.dashboardStyle)
end

return toolbar
