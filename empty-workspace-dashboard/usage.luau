local usage = {}

local choices = {
    overview_navigation = { capsules = true, hierarchical = true, sidebar = true },
    dashboard_style = { glass = true, outline = true, minimal = true, terminal = true },
    window_layout = { flat = true, workspace = true, columns = true, rows = true },
    window_style = { auto = true, icons = true, compact = true, details = true, preview = true },
}

function usage.setPreference(profile, key, value, default)
    if not choices[key] or not choices[key][value] then return false end
    profile[key] = value ~= default and { value = value, base = default } or nil
    return true
end

function usage.preference(profile, key, default)
    local override = profile[key]
    return override and override.base == default and override.value or default
end

function usage.validAppSort(value)
    return value == "name" or value == "recent" or value == "frequent"
end

usage.windowSortModes = { "application", "monitor", "workspace", "title" }

-- Keep existing single-mode profile strings valid as one-level chains.
-- Explicit levels take precedence over the primary mode's original tie-breakers.
local sortDefaults = {
    application = { "title" }, monitor = { "workspace", "application", "title" },
    workspace = { "monitor", "application", "title" }, title = {},
}

-- Decode a saved chain, rejecting unknown, empty or repeated levels.
-- Include implicit tie-breakers only for sorting, not for editing the chain.
function usage.windowSortLevels(value, includeDefaults)
    if value == "default" then return {} end
    if type(value) ~= "string" or value == "" then return nil end
    local levels, seen = {}, {}
    for level in string.gmatch(value .. ",", "([^,]*),") do
        if not sortDefaults[level] or seen[level] then return nil end
        table.insert(levels, level)
        seen[level] = true
    end
    if includeDefaults then
        for _, level in ipairs(sortDefaults[levels[1]]) do
            if not seen[level] then table.insert(levels, level) end
        end
    end
    return levels
end

-- Stable is a standalone order, never a level in a sort chain.
function usage.validOverviewSort(chain)
    return chain == "stable" or usage.windowSortLevels(chain) ~= nil
end

-- The service and saved profile must accept the same launcher layouts.
function usage.validLayout(value)
    return value == "compact" or value == "dashboard" or value == "launchpad" or value == "overview"
end

-- Only the effective layout falls back when usable dimensions are missing or small.
function usage.effectiveLayout(layout, area)
    if not area or area.width < 856 or area.height < 616 then return "compact" end
    return layout
end

-- Restore supported preferences and discard unknown or malformed values.
function usage.restore(saved)
    local profile = { pins = {}, stats = {}, layout = "compact", maximized = false, appSort = "name", windowSort = "default" }
    profile.overviewWindowSort = "default"
    profile.outputGrouping, profile.workspaceGrouping = {}, {}
    if type(saved) ~= "table" then return profile end
    for key in pairs(choices) do
        local entry = saved[key]
        if type(entry) == "table" and type(entry.base) == "string" then
            usage.setPreference(profile, key, entry.value, entry.base)
        end
    end
    if type(saved.globalGrouping) == "boolean" then profile.globalGrouping = saved.globalGrouping end
    for _, key in ipairs({ "outputGrouping", "workspaceGrouping" }) do
        if type(saved[key]) == "table" then
            for scope, enabled in pairs(saved[key]) do
                if type(scope) == "string" and type(enabled) == "boolean" then
                    profile[key][scope] = enabled
                end
            end
        end
    end
    if usage.validAppSort(saved.appSort) then profile.appSort = saved.appSort end
    if usage.windowSortLevels(saved.windowSort) then profile.windowSort = saved.windowSort end
    if usage.validOverviewSort(saved.overviewWindowSort) then profile.overviewWindowSort = saved.overviewWindowSort end
    profile.overviewIconsOnly = saved.overviewIconsOnly == true
    profile.appIconsOnly = saved.appIconsOnly == true
    profile.pinIconsOnly = saved.pinIconsOnly == true
    profile.maximized = saved.maximized == true
    if usage.validLayout(saved.layout) then profile.layout = saved.layout end
    for _, key in ipairs({ "pins", "overviewOutputOrder" }) do
        if type(saved[key]) == "table" then
            local seen, order = {}, {}
            for _, id in ipairs(saved[key]) do
                if type(id) == "string" and id ~= "" and not seen[id] then
                    table.insert(order, id)
                    seen[id] = true
                end
            end
            if #order > 0 then profile[key] = order end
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

-- Normally list active destinations with the focused one first. Overview also
-- requests inactive workspaces, in stable monitor/index order, for its filters.
function usage.moveTargets(workspaces, includeInactive)
    local targets = {}
    for _, ws in ipairs(workspaces) do
        if (includeInactive or ws.active) and ws.id and ws.output and ws.output ~= "" and ws.index then
            table.insert(targets, { output = ws.output, workspace = ws.id, focused = ws.focused,
                index = ws.index, name = ws.name, active = ws.active })
        end
    end
    table.sort(targets, function(a, b)
        if not includeInactive and a.focused ~= b.focused then return a.focused end
        if a.output ~= b.output then return a.output < b.output end
        return tonumber(a.index) < tonumber(b.index)
    end)
    return targets
end

-- Resolve by ID at drop time. Only Overview's Umbriel drops opt into inactive
-- destinations; the presence of navigation metadata alone never enables moves.
function usage.moveDestination(group, id, workspace, includeInactive)
    if not group or not group.targets then return nil end
    local targets = group.targets
    if includeInactive then targets = group.spaces or {} end
    for _, card in ipairs(group.cards) do
        if card.id == id and card.movable and card.workspace ~= workspace then
            for _, target in ipairs(targets) do
                if target.workspace == workspace then return target end
            end
        end
    end
    return nil
end

-- Only offer the focused destination when the window can actually move there.
function usage.moveHereWorkspace(group, id)
    for _, target in ipairs(group and group.targets or {}) do
        if target.focused and usage.moveDestination(group, id, target.workspace) then
            return target.workspace
        end
    end
    return nil
end

-- Resolve window identities and workspace metadata for the dashboard.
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
            -- Umbriel rejects explicit moves for windows outside normal workspace placement.
            movable = ws ~= nil and not window.pinned and not window.minimized
                and (not window.scratchpad or window.scratchpad == ""),
            tiled = not window.floating and not window.fullscreen and not window.maximized,
            appId = appId ~= "" and appId or nil,
            title = window.title ~= "" and window.title or nil,
            fallback = appId ~= "" and appId or "Untitled window",
            output = output, workspace = label and ws.id, workspaceLabel = label, index = ws and tonumber(ws.index),
            workspaceActive = ws and ws.active,
            location = label and (output .. " · WS " .. label) or output,
        })
    end
    return cards
end

-- Map visible target IDs to the required action scope. Older builds only support same-workspace swaps.
function usage.swapTargets(cards, source, scope)
    local targets, workspace = {}, nil
    for _, card in ipairs(cards) do
        if card.id == source and card.movable and card.tiled then workspace = card.workspace break end
    end
    if not workspace then return targets end
    for _, card in ipairs(cards) do
        if card.id ~= source and card.movable and card.tiled and card.workspace then
            if card.workspace == workspace then
                targets[card.id] = "same"
            elseif scope == "across" then
                targets[card.id] = "across"
            end
        end
    end
    return targets
end

-- Keep the original ordering and metadata; clearing search reuses the source lists.
function usage.filterApps(apps, scores)
    if not scores then return apps end
    local result = {}
    for _, app in ipairs(apps) do
        if scores[app.id] then table.insert(result, app) end
    end
    return result
end

function usage.filterWindows(groups, scores, matchesText)
    if not scores then return groups end
    local result = {}
    for _, group in ipairs(groups) do
        local cards = {}
        for _, card in ipairs(group.cards) do
            if scores[card.app] or (card.title and matchesText(card.title))
                or (not card.app and matchesText(card.fallback)) then
                table.insert(cards, card)
            end
        end
        if #cards > 0 then
            local copy = {}
            for k, v in pairs(group) do copy[k] = v end
            copy.cards = cards
            table.insert(result, copy)
        end
    end
    return result
end

-- Keep disconnected connectors in the saved order and append new ones in filter order.
local function outputOrder(saved, spaces)
    local order, connected, known = {}, {}, {}
    for _, output in ipairs(saved or {}) do
        table.insert(order, output)
        known[output] = true
    end
    for _, space in ipairs(spaces) do
        connected[space.output] = true
        if not known[space.output] then
            table.insert(order, space.output)
            known[space.output] = true
        end
    end
    return order, connected
end

-- Resolve both ends against live connectors, not a stale drag snapshot.
function usage.moveOverviewOutput(profile, spaces, source, anchor, side)
    local order, connected = outputOrder(profile.overviewOutputOrder, spaces)
    if not connected[source] or not connected[anchor] then return false end
    if not usage.movePin(order, source, anchor, side) then return false end
    profile.overviewOutputOrder = order
    return true
end

-- Stable buckets preserve workspace order and the user's within-monitor sort.
-- Cards without an available connector remain accessible at the end.
local function byOutput(items, order)
    local buckets, result, other = {}, {}, {}
    for _, output in ipairs(order) do buckets[output] = {} end
    for _, item in ipairs(items) do table.insert(buckets[item.output] or other, item) end
    for _, output in ipairs(order) do
        for _, item in ipairs(buckets[output]) do table.insert(result, item) end
    end
    for _, item in ipairs(other) do table.insert(result, item) end
    return result
end

-- Count search matches before applying the optional scope. Workspace IDs survive
-- renumbering and distinguish equal indices on different monitors. A nil list
-- selects Apps; zero results within a scope must keep Windows active.
-- Apply the optional sort chain with the byId app catalog before restoring selection.
-- savedOrder optionally puts monitors first in both filters and the grid.
function usage.overviewSelection(allGroups, filteredGroups, showApps, selectedId, scope, chain, byId, savedOrder)
    if showApps or #allGroups == 0 then return nil, nil end
    local all = { key = "all", count = 0 }
    local filters, outputs, workspaces = { all }, {}, {}
    local active = all
    local spaces = allGroups[1].spaces or {}
    local order = savedOrder and outputOrder(savedOrder, spaces)
    if order then spaces = byOutput(spaces, order) end
    local multiple = #spaces > 1 and spaces[1].output ~= spaces[#spaces].output
    for _, space in ipairs(spaces) do
        if multiple and not outputs[space.output] then
            local output = { key = "output:" .. space.output, output = space.output, count = 0 }
            outputs[space.output] = output
            table.insert(filters, output)
            if output.key == scope then active = output end
        end
        local ws = { key = "workspace:" .. space.workspace, space = space, count = 0 }
        workspaces[space.workspace] = ws
        table.insert(filters, ws)
        if ws.key == scope then active = ws end
    end
    local cards, index = {}, 1
    for _, group in ipairs(filteredGroups) do
        for _, card in ipairs(group.cards) do
            local output, ws = outputs[card.output], workspaces[card.workspace]
            all.count = all.count + 1
            if output then output.count = output.count + 1 end
            if ws then ws.count = ws.count + 1 end
            if active == all or active == output or active == ws then
                table.insert(cards, card)
            end
        end
    end
    cards = usage.sortedWindows(cards, chain or "default", byId)
    if order then cards = byOutput(cards, order) end
    for i, card in ipairs(cards) do
        if card.id == selectedId then index = i; break end
    end
    return cards, index, filters, active.key
end

-- Group the ordered filters without changing counts or stable scope IDs.
-- During a drag, show every monitor's destinations even in hierarchical mode.
function usage.navigationGroups(filters, scope, mode, dragging)
    local groups = {}
    if mode == "hierarchical" and not dragging then
        local monitors, spaces, selected = {}, {}, nil
        for _, filter in ipairs(filters) do
            if not filter.space then table.insert(monitors, filter) end
            if filter.key == scope then
                selected = filter.output or (filter.space and filter.space.output)
            end
        end
        for _, filter in ipairs(filters) do
            if filter.space and (#monitors == 1 or filter.space.output == selected) then
                table.insert(spaces, filter)
            end
        end
        groups[1] = monitors
        if #spaces > 0 then groups[2] = spaces end
        return groups
    end
    local previous
    for _, filter in ipairs(filters) do
        local output = filter.output or (filter.space and filter.space.output)
        if #groups == 0 or output ~= previous then table.insert(groups, {}) end
        table.insert(groups[#groups], filter)
        previous = output
    end
    return groups
end

function usage.groupingEnabled(profile, default, scope, id)
    if scope and profile[scope][id] ~= nil then return profile[scope][id] end
    if profile.globalGrouping ~= nil then return profile.globalGrouping end
    return default
end

function usage.setGrouping(profile, default, scope, id, enabled)
    if type(enabled) ~= "boolean" then return false end
    if not scope then
        if enabled == default then enabled = nil end
        profile.globalGrouping = enabled
    else
        if (scope ~= "workspaceGrouping" and scope ~= "outputGrouping") or type(id) ~= "string" then return false end
        if enabled == usage.groupingEnabled(profile, default) then enabled = nil end
        profile[scope][id] = enabled
    end
    return true
end

-- Keep visual grouping consistent with the comparator, including missing workspaces.
local function windowKeys(card, byId, position)
    local app = byId[card.app]
    return {
        application = string.lower((app and app.name) or card.fallback),
        title = string.lower(card.title or card.fallback),
        monitor = card.output, workspace = card.index or math.huge, position = position,
    }
end

-- Number consecutive groups in visible sort order, independent of grid row breaks.
function usage.overviewGroups(cards, chain, byId)
    local level = (usage.windowSortLevels(chain) or {})[1]
    if not level or level == "title" or #cards < 2 then return nil end
    local groups, previous, count = {}, nil, 0
    for i, card in ipairs(cards) do
        local key = windowKeys(card, byId, i)[level]
        if i == 1 or key ~= previous then count = count + 1 end
        groups[i], previous = count, key
    end
    if count > 1 then return groups, level end
    return nil
end

-- Sort a view's cards without changing the shared compositor list.
-- chain is a standalone mode or ordered keys; byId supplies desktop display names.
function usage.sortedWindows(cards, chain, byId)
    if chain == "default" or #cards < 2 then return cards end
    if chain == "stable" then
        local sorted = {}
        for i, card in ipairs(cards) do
            if not card.firstSeen then return cards end
            sorted[i] = card
        end
        table.sort(sorted, function(a, b) return a.firstSeen < b.firstSeen end)
        return sorted
    end
    local levels = usage.windowSortLevels(chain, true)
    if not levels then return cards end
    local sorted, keys = {}, {}
    for i, card in ipairs(cards) do
        sorted[i] = card
        keys[card] = windowKeys(card, byId, i)
    end
    table.sort(sorted, function(a, b)
        local left, right = keys[a], keys[b]
        for _, level in ipairs(levels) do
            if left[level] ~= right[level] then return left[level] < right[level] end
        end
        return left.position < right.position
    end)
    return sorted
end

-- Keep raw compositor IDs separate from resolved desktop IDs.
local function applicationKey(card)
    return card.app and ("desktop:" .. card.app) or (card.appId and ("id:" .. card.appId))
end

-- Each layout passes just the windows in its scope. Preserve exact window IDs.
function usage.applicationCards(cards, expanded)
    local buckets, order, result = {}, {}, {}
    for _, card in ipairs(cards) do
        local key = applicationKey(card)
        local bucket = key and buckets[key]
        if not bucket then
            bucket = { id = key, app = card.app, fallback = card.fallback, members = {} }
            if key then buckets[key] = bucket end
            table.insert(order, bucket)
        end
        table.insert(bucket.members, card)
    end
    for _, bucket in ipairs(order) do
        if #bucket.members == 1 then
            table.insert(result, bucket.members[1])
        else
            table.insert(result, bucket)
            if expanded[bucket.id] then
                for _, card in ipairs(bucket.members) do table.insert(result, card) end
            end
        end
    end
    return result
end

-- Compare window IDs independent of focus order. Dashboard scopes can contain other
-- apps, so only compare cards matching appKey when it is supplied.
function usage.sameWindowMembers(members, cards, appKey)
    local remaining = {}
    for _, member in ipairs(members) do
        if not member.id or member.id == "" or remaining[member.id] then return false end
        remaining[member.id] = true
    end
    for _, card in ipairs(cards) do
        if not appKey or applicationKey(card) == appKey then
            if not remaining[card.id] then return false end
            remaining[card.id] = nil
        end
    end
    return #members > 0 and not next(remaining)
end

-- Only authorize the original visible app group. Ordering may change, but not membership.
function usage.confirmedGroup(groups, request)
    for _, group in ipairs(groups) do
        if group.scope == request.scope and group.scopeId == request.scopeId then
            if request.id and #request.members > 1 and usage.sameWindowMembers(request.members, group.cards, request.id) then
                return group
            end
            return nil
        end
    end
    return nil
end

-- Move an ID before or after an anchor in the full saved list. Pins and monitor
-- connectors share this operation so unavailable entries are retained.
-- Return false for stale requests and drops that leave the order unchanged.
function usage.movePin(pins, source, anchor, side)
    if source == anchor or (side ~= "before" and side ~= "after") then return false end
    local from, to
    for index, id in ipairs(pins) do
        if id == source then from = index end
        if id == anchor then to = index end
    end
    if not from or not to then return false end
    if from < to then to = to - 1 end
    if side == "after" then to = to + 1 end
    if from == to then return false end
    table.remove(pins, from)
    table.insert(pins, to, source)
    return true
end

-- Merge running apps across outputs without changing pin order or the source groups.
-- Unknown app IDs can group together, but unrelated unidentified windows stay separate.
function usage.dockEntries(pins, groups)
    local entries, byKey = {}, {}
    for _, app in ipairs(pins) do
        local entry = { key = "desktop:" .. app.id, app = app.id, pinned = true, windows = {} }
        byKey[entry.key] = entry
        table.insert(entries, entry)
    end
    for _, group in ipairs(groups) do
        for _, card in ipairs(group.cards) do
            local key = applicationKey(card) or ("window:" .. card.id)
            local entry = byKey[key]
            if not entry then
                entry = { key = key, app = card.app, windows = {}, fallback = card.appId or card.title or card.fallback }
                byKey[key] = entry
                table.insert(entries, entry)
            end
            table.insert(entry.windows, card)
        end
    end
    return entries
end

-- Count card rows only, but include the headings that precede visible rows.
function usage.windowGridHeight(rows, minimum, maximum, rowHeight, headings, available)
    local height = 0
    for row = 1, math.max(minimum, math.min(rows, maximum)) do
        local nextHeight = height + (headings[row] or 0) + rowHeight
        if row > 1 and nextHeight > available then break end
        height = nextHeight
    end
    return height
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
            group = {
                layout = layout, label = byWorkspace and card.location or card.output, cards = {},
                scope = byWorkspace and "workspaceGrouping" or "outputGrouping",
                scopeId = byWorkspace and (card.output .. ":" .. key) or card.output,
            }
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

-- Rank the full catalog so search and pagination never promote other apps.
function usage.openingStickers(apps, stats)
    local counts = {}
    for _, app in ipairs(usage.ranked(apps, stats, true, 10)) do
        counts[app.id] = stats[app.id].count
    end
    return counts
end

function usage.sortedApps(apps, stats, mode)
    if mode == "name" or not next(stats) then return apps end
    local result = usage.ranked(apps, stats, mode == "frequent", #apps)
    for _, app in ipairs(apps) do
        if not stats[app.id] then table.insert(result, app) end
    end
    return result
end

return usage
