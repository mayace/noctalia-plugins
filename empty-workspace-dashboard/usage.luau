local usage = {}

function usage.restore(saved)
    local profile = { pins = {}, stats = {}, layout = "compact" }
    if type(saved) ~= "table" then return profile end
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
