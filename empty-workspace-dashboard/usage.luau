local usage = {}

function usage.restore(saved)
    local profile = { pins = {}, stats = {}, layout = "compact", maximized = false }
    if type(saved) ~= "table" then return profile end
    profile.maximized = saved.maximized == true
    if saved.layout == "dashboard" then profile.layout = "dashboard" end
    local seen = {}
    if type(saved.pins) == "table" then
        for _, id in ipairs(saved.pins) do
            if type(id) == "string" and not seen[id] then
                table.insert(profile.pins, id)
                seen[id] = true
            end
        end
    end
    if type(saved.stats) == "table" then
        for id, entry in pairs(saved.stats) do
            if type(id) == "string" and type(entry) == "table"
                and type(entry.count) == "number" and entry.count > 0
                and type(entry.lastOpened) == "number" and entry.lastOpened >= 0 then
                profile.stats[id] = { count = entry.count, lastOpened = entry.lastOpened }
            end
        end
    end
    return profile
end

local function normalize(id)
    return (string.lower(id):gsub("%.desktop$", ""))
end

function usage.identities(apps)
    local ids = {}
    for _, app in ipairs(apps) do
        for _, alias in ipairs({ app.id, app.wmClass }) do
            local key = normalize(alias)
            if key ~= "" then
                -- A shared WM class must not credit an arbitrary desktop entry.
                if ids[key] == nil then ids[key] = app.id end
                if ids[key] ~= app.id then ids[key] = false end
            end
        end
    end
    return ids
end

function usage.windowCards(windows, workspaces, identities)
    local spaces, cards = {}, {}
    for _, ws in ipairs(workspaces) do spaces[ws.id] = ws end
    for _, window in ipairs(windows) do
        local appId = window.app_id or ""
        local ws = spaces[window.workspace]
        local label = ws and (ws.name ~= "" and ws.name or ws.index)
        local output = window.output
        if not output or output == "" then output = (ws and ws.output) or "Other windows" end
        table.insert(cards, {
            id = window.id, app = identities[normalize(appId)] or nil,
            title = window.title ~= "" and window.title or nil,
            fallback = appId ~= "" and appId or "Untitled window",
            output = output, workspace = label and ws.id, workspaceLabel = label, index = ws and tonumber(ws.index),
            location = label and (output .. " · WS " .. label) or output,
        })
    end
    return cards
end

-- A single untitled group preserves the compositor's order in flat mode.
function usage.windowGroups(cards, layout, legacyGrouped)
    if #cards == 0 then return {} end
    if layout == "auto" then layout = legacyGrouped and "workspace" or "flat" end
    if layout == "flat" then return { { cards = cards } } end
    local byWorkspace = layout == "workspace"

    local outputs, groups = {}, {}
    for _, card in ipairs(cards) do
        local spaces = outputs[card.output] or {}
        outputs[card.output] = spaces
        local key = byWorkspace and card.workspace or ""
        local group = spaces[key]
        if not group then
            group = { layout = layout, label = byWorkspace and card.location or card.output, cards = {} }
            spaces[key] = group
            table.insert(groups, group)
        end
        table.insert(group.cards, card)
    end
    table.sort(groups, function(left, right)
        local a, b = left.cards[1], right.cards[1]
        if a.output ~= b.output then return a.output < b.output end
        if a.index ~= b.index then return (a.index or math.huge) < (b.index or math.huge) end
        return (a.workspace or "") < (b.workspace or "")
    end)
    return groups
end

-- nil previous = baseline. true = already accounted for; false = waiting for an ID.
-- Rebuild the live set so closed windows are forgotten, never persisted.
function usage.observe(previous, windows, identities, stats, now)
    local live, changed = {}, false
    for _, window in ipairs(windows) do
        local id = window.id
        live[id] = previous == nil or previous[id] == true
        if not live[id] then
            local app = identities[normalize(window.app_id or "")]
            if app then
                local old = stats[app]
                stats[app] = { count = old and old.count + 1 or 1, lastOpened = now }
                live[id], changed = true, true
            end
        end
    end
    return live, changed
end

-- The catalog is already sorted by display name and desktop ID.
function usage.ranked(apps, stats, frequent, limit)
    local indices = {}
    for index, app in ipairs(apps) do
        if stats[app.id] then table.insert(indices, index) end
    end
    table.sort(indices, function(a, b)
        local left, right = stats[apps[a].id], stats[apps[b].id]
        if frequent and left.count ~= right.count then return left.count > right.count end
        if left.lastOpened ~= right.lastOpened then return left.lastOpened > right.lastOpened end
        return a < b
    end)
    local results = {}
    for i = 1, math.min(#indices, limit) do
        table.insert(results, apps[indices[i]])
    end
    return results
end

return usage
