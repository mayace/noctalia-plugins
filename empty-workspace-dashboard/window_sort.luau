local usage = require("./usage.luau")
local sort = {}
local labels = {
    application = "Application", monitor = "Monitor",
    workspace = "Workspace", title = "Window title",
}

-- Show only explicit priorities, not the comparator's implicit tie-breakers.
function sort.summary(chain)
    if chain == "stable" then return "Stable" end
    local names = {}
    for i, level in ipairs(usage.windowSortLevels(chain) or {}) do names[i] = labels[level] end
    return #names > 0 and table.concat(names, " → ") or "Default"
end

-- Each view owns its saved chain and open state. Toggle only changes the latter.
function sort.button(chain, open, toggle)
    return ui.button({
        key = "window-sort", glyph = "sort-ascending-letters", controlSize = "sm",
        tooltip = open and "Close sort menu" or "Sort windows · " .. sort.summary(chain),
        variant = (open or chain ~= "default") and "primary" or "ghost", onClick = toggle,
    })
end

-- Emit a new chain through change. Offer Stable only for views with first-seen ranks.
function sort.menu(chain, change, allowStable)
    local levels = usage.windowSortLevels(chain) or {}
    local items = {}
    local function addButton(level, position)
        local label = labels[level]
        table.insert(items, ui.button({
            key = "window-sort:" .. level, controlSize = "sm",
            text = position and (position .. ". " .. label .. " ×") or label,
            tooltip = position and ("Remove " .. label) or ("Add " .. label .. " to sort order"),
            variant = position and "primary" or "ghost",
            onClick = function()
                local nextLevels = table.clone(levels)
                if position then table.remove(nextLevels, position) else table.insert(nextLevels, level) end
                change(#nextLevels > 0 and table.concat(nextLevels, ",") or "default")
            end,
        }))
    end
    for i, level in ipairs(levels) do addButton(level, i) end
    for _, level in ipairs(usage.windowSortModes) do
        if not table.find(levels, level) then addButton(level) end
    end
    if allowStable then
        table.insert(items, ui.button({
            key = "window-sort:stable", text = "Stable", controlSize = "sm",
            variant = chain == "stable" and "primary" or "ghost",
            tooltip = "Keep first-seen order when focus changes",
            onClick = function() change("stable") end,
        }))
    end
    table.insert(items, ui.button({
        key = "window-sort:reset", text = "Reset", controlSize = "sm", variant = "ghost",
        tooltip = "Restore compositor order", onClick = function() change("default") end,
    }))
    return ui.row({ align = "center", gap = 2 }, items)
end

return sort
