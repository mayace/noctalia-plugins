-- Run from the repository root with: lua empty-workspace-dashboard/tests/usage.lua
local usage = dofile("empty-workspace-dashboard/usage.luau")
local apps = {
    { id = "a.desktop", wmClass = "shared" },
    { id = "b.desktop", wmClass = "shared" },
    { id = "com.brave.Browser.desktop", wmClass = "brave-browser" },
}
local identities = usage.identities(apps)
local stats = {}
local live, changed
local function observe(windows, timestamp)
    live, changed = usage.observe(live, windows, identities, stats, timestamp)
    return changed
end

local windows = { { id = "existing", app_id = "a" } }
assert(not observe(windows, 1))
table.insert(windows, { id = "unknown", app_id = "shared" })
table.insert(windows, { id = "delayed", app_id = "" })
assert(not observe(windows, 2) and next(stats) == nil)
windows[3].app_id = "Brave-Browser"
assert(observe(windows, 3))
windows[3].title = "Updated"
windows[3].visible = false
assert(not observe(windows, 4))
assert(stats[apps[3].id].count == 1 and stats[apps[3].id].lastOpened == 3)

table.insert(windows, { id = "second", app_id = "com.brave.Browser" })
assert(observe(windows, 5) and stats[apps[3].id].count == 2)
live = nil -- reconnect: all currently mapped windows form a new baseline
assert(not observe(windows, 6))
assert(not observe({}, 7))
assert(observe({ { id = "existing", app_id = "a.desktop" }, { id = "new", app_id = "b" } }, 8))
local recent = usage.ranked(apps, stats, false, 2)
assert(#recent == 2 and recent[1] == apps[1] and recent[2] == apps[2])
local frequent = usage.ranked(apps, stats, true, 1)
assert(#frequent == 1 and frequent[1] == apps[3])

do
    local installed, openings = {}, { removed = { count = 500, lastOpened = 1 } }
    for i = 1, 11 do
        local id = "app" .. i
        installed[i] = { id = id }
        openings[id] = { count = math.max(2, i), lastOpened = i }
    end
    local stickers = usage.openingStickers(installed, openings)
    assert(not stickers.removed and not stickers.app1) -- app2 wins the tie by recency
    for i = 2, 11 do assert(stickers[installed[i].id] == i) end
    assert(next(usage.openingStickers(installed, {})) == nil)
end

local catalog = { { id = "first" }, apps[2], { id = "middle" }, apps[3] }
local byRecent = usage.sortedApps(catalog, stats, "recent")
assert(#byRecent == 4 and byRecent[1] == apps[2] and byRecent[2] == apps[3])
assert(byRecent[3].id == "first" and byRecent[4].id == "middle")
local byCount = usage.sortedApps(catalog, stats, "frequent")
assert(#byCount == 4 and byCount[1] == apps[3] and byCount[2] == apps[2])
assert(byCount[3].id == "first" and byCount[4].id == "middle")
assert(usage.sortedApps(catalog, stats, "name")[1].id == "first")
assert(usage.sortedApps(catalog, {}, "recent")[1].id == "first")
assert(usage.restore(nil).appSort == "name")
assert(usage.restore({ appSort = "invalid" }).appSort == "name")
assert(usage.restore({ appSort = "frequent" }).appSort == "frequent")
assert(usage.restore({ appSort = "recent" }).appSort == "recent")

local profile = usage.restore({ pins = { "a.desktop", false, "a.desktop" }, stats = { invalid = {} } })
assert(#profile.pins == 1 and next(profile.stats) == nil)
assert(next(usage.restore(nil).stats) == nil)
assert(profile.layout == "compact" and usage.restore(nil).layout == "compact")
assert(usage.restore({ layout = "unknown" }).layout == "compact")
local launchpad = usage.restore({ layout = "launchpad", maximized = true })
assert(usage.restore(launchpad).layout == "launchpad" and launchpad.maximized)
assert(usage.effectiveLayout(launchpad.layout, nil) == "compact")
assert(usage.effectiveLayout(launchpad.layout, { width = 855, height = 800 }) == "compact")
assert(usage.effectiveLayout(launchpad.layout, { width = 1024, height = 615 }) == "compact")
assert(usage.effectiveLayout(launchpad.layout, { width = 856, height = 616 }) == "launchpad")
local overview = usage.restore({ layout = "overview" })
assert(overview.layout == "overview" and usage.restore(overview).layout == "overview")
assert(usage.effectiveLayout(overview.layout, { width = 855, height = 800 }) == "compact")
assert(profile.maximized == false and usage.restore({ maximized = "true" }).maximized == false)
profile.maximized = true
assert(usage.restore(profile).maximized == true)
profile.layout = "dashboard"
assert(usage.restore(profile).layout == "dashboard")
assert(not usage.restore({ appIconsOnly = "true" }).appIconsOnly)
local icons = usage.restore({ appIconsOnly = true })
assert(icons.appIconsOnly and not icons.pinIconsOnly and not icons.overviewIconsOnly)
icons = usage.restore({ overviewIconsOnly = true })
assert(usage.restore(icons).overviewIconsOnly and not icons.appIconsOnly and not icons.pinIconsOnly)
assert(not usage.restore({ overviewIconsOnly = "true" }).overviewIconsOnly)
icons = usage.restore({ pinIconsOnly = true })
assert(icons.pinIconsOnly and not icons.appIconsOnly)
assert(not usage.restore({ pinIconsOnly = "true" }).pinIconsOnly)
local scores = { [apps[1].id] = 1, [apps[3].id] = 10 }
local filtered = usage.filterApps(apps, scores)
assert(#filtered == 2 and filtered[1] == apps[1] and filtered[2] == apps[3])
assert(usage.filterApps(apps, nil) == apps)
local spaces = { { id = "a", name = "1" }, { id = "b", name = "2" } }
local first = { id = "x", app_id = "Editor", title = "Document", workspace = "a", output = "DP-1" }
local second = { id = "y", app_id = "Editor", workspace = "b", output = "DP-2" }
local ids = { editor = "editor.desktop" }
local cards = usage.windowCards({ first, second }, spaces, ids)
assert(#cards == 2 and cards[1].id == "x" and cards[2].id == "y")
assert(cards[1].app == ids.editor and cards[1].title == "Document")
local groups = usage.windowGroups(cards, "workspace")
local function document(text) return text == "Document" end
local filteredGroups = usage.filterWindows(groups, {}, document)
assert(#filteredGroups == 1 and filteredGroups[1].scopeId == groups[1].scopeId)
assert(filteredGroups[1].cards[1].id == first.id)
assert(#usage.filterWindows(groups, { [ids.editor] = true }, document) == 2)
assert(usage.filterWindows(groups, nil) == groups and #groups == 2)
local flat = usage.windowGroups(cards, "flat")
assert(#usage.filterWindows(flat, {}, document)[1].cards == 1 and #flat[1].cards == 2)
assert(cards[2].title == nil and cards[2].fallback == "Editor")
first.workspace, first.output = "b", "DP-2"
cards = usage.windowCards({ first }, spaces, {})
assert(#cards == 1 and cards[1].location == "DP-2 · WS 2" and not cards[1].app)
assert(#usage.windowCards({}, spaces, ids) == 0)
local workspaces = {
    { id = "ten", index = 10, name = "10" },
    { id = "two", index = 2, name = "2" },
    { id = "other", index = 2, name = "2" },
}
local windows = {
    { id = "a", output = "DP-2", workspace = "other" },
    { id = "b", output = "DP-1", workspace = "ten" },
    { id = "c", output = "DP-1", workspace = "two" },
    { id = "d", output = "DP-1", workspace = "missing" },
    { id = "e", output = "DP-1", workspace = "two" },
}
local function groups()
    return usage.windowGroups(usage.windowCards(windows, workspaces, {}), "workspace")
end
local grouped = groups()
assert(#grouped == 4 and grouped[1].label == "DP-1 · WS 2")
assert(grouped[1].cards[1].id == "c" and grouped[1].cards[2].id == "e")
assert(grouped[2].label == "DP-1 · WS 10" and grouped[3].label == "DP-1")
assert(grouped[4].label == "DP-2 · WS 2")
windows[2].workspace = "two"
grouped = groups()
assert(#grouped == 3 and grouped[1].cards[1].id == "b")
local snapshot = usage.windowCards(windows, workspaces, {})
local flat = usage.windowGroups(snapshot, "flat")
assert(#flat == 1 and not flat[1].label and flat[1].cards[1].id == "a")
assert(#usage.windowGroups({}, "workspace") == 0)

-- Window row limits apply after grouping, with the minimum taking precedence.
local height = usage.windowGridHeight
assert(height(0, 0, 2, 40, {}, 300) == 0)
assert(height(0, 2, 2, 40, {}, 300) == 80)
assert(height(1, 0, 2, 40, {}, 300) == 40)
assert(height(5, 0, 2, 40, {}, 300) == 80)
assert(height(5, 3, 1, 40, {}, 300) == 120)
assert(height(5, 0, 2, 40, { [1] = 34, [3] = 34 }, 300) == 114)
assert(height(5, 0, 2, 40, { 34, 34 }, 300) == 148)
assert(height(5, 3, 4, 84, { 34, 34 }, 200) == 118)
assert(#usage.windowGroups(snapshot, "auto", true) == #grouped)
assert(#usage.windowGroups(snapshot, "auto", false) == 1)
assert(#usage.windowGroups(snapshot, "flat", true) == 1)
for _, layout in ipairs({ "columns", "rows" }) do
    local outputs = usage.windowGroups(snapshot, layout)
    assert(#outputs == 2 and outputs[1].label == "DP-1" and outputs[2].label == "DP-2")
    assert(outputs[1].layout == layout and #outputs[1].cards == 4)
    assert(outputs[1].cards[1].workspaceLabel == "2" and outputs[2].cards[1].id == "a")
    windows[1].output = "DP-1"
    local moved = usage.windowGroups(usage.windowCards(windows, workspaces, {}), layout)
    assert(#moved == 1 and #moved[1].cards == 5)
    windows[1].output = "DP-2"
end
-- Two aliases of one application share a bucket only on the same output.
local running = {
    { id = "x", output = "A", app_id = "Editor" },
    { id = "y", output = "B", app_id = "Editor" },
    { id = "z", output = "A", app_id = "editor.desktop" },
    { id = "u", output = "A" }, { id = "v", output = "A" },
}
local function outputsForApps()
    return usage.windowGroups(usage.windowCards(running, {}, ids), "columns")
end
local monitors = outputsForApps()
local collapsed = usage.applicationCards(monitors[1].cards, {})
assert(#collapsed == 3 and #collapsed[1].members == 2)
assert(collapsed[2].id == "u" and collapsed[3].id == "v")
local expanded = { [collapsed[1].id] = true }
local visible = usage.applicationCards(monitors[1].cards, expanded)
assert(#visible == 5 and visible[2].id == "x" and visible[3].id == "z")
assert(usage.applicationCards(monitors[2].cards, {})[1].id == "y")
running[3].output = "B"
monitors = outputsForApps()
assert(usage.applicationCards(monitors[1].cards, expanded)[1].id == "x")
assert(#usage.applicationCards(monitors[2].cards, {})[1].members == 2)
table.remove(running, 3)
assert(usage.applicationCards(outputsForApps()[2].cards, {})[1].id == "y")
local prefs = usage.restore({ layout = "dashboard" })
assert(next(prefs.outputGrouping) == nil)
assert(usage.preference(prefs, "window_layout", "workspace") == "workspace")
assert(usage.setPreference(prefs, "window_layout", "columns", "workspace"))
assert(usage.setPreference(prefs, "window_style", "icons", "auto"))
assert(usage.setPreference(prefs, "overview_navigation", "sidebar", "capsules"))
assert(usage.preference(prefs, "dashboard_style", "glass") == "glass")
assert(usage.setPreference(prefs, "dashboard_style", "outline", "glass"))
prefs.outputGrouping = { ["DP-1"] = false, ["DP-2"] = true, invalid = "yes" }
local restored = usage.restore(prefs)
assert(restored.outputGrouping["DP-1"] == false and restored.outputGrouping["DP-2"] == true)
assert(restored.outputGrouping.invalid == nil and restored.outputGrouping["DP-3"] == nil)
assert(usage.preference(restored, "window_layout", "workspace") == "columns")
assert(usage.preference(restored, "window_layout", "rows") == "rows")
assert(usage.preference(restored, "window_style", "auto") == "icons")
assert(usage.preference(restored, "overview_navigation", "capsules") == "sidebar")
assert(usage.preference(restored, "overview_navigation", "hierarchical") == "hierarchical")
assert(not usage.setPreference(restored, "overview_navigation", "bad", "capsules"))
assert(usage.setPreference(restored, "overview_navigation", "capsules", "capsules") and not restored.overview_navigation)
assert(usage.preference(restored, "dashboard_style", "glass") == "outline")
assert(not usage.setPreference(restored, "dashboard_style", "invalid", "glass"))
assert(usage.setPreference(restored, "dashboard_style", "glass", "glass") and not restored.dashboard_style)
for _, name in ipairs({ "minimal", "terminal" }) do
    assert(usage.setPreference(restored, "dashboard_style", name, "glass"))
    local reloaded = usage.restore(restored)
    assert(usage.preference(reloaded, "dashboard_style", "glass") == name)
    assert(usage.preference(reloaded, "dashboard_style", "outline") == "outline")
end
local invalidStyle = usage.restore({ dashboard_style = { value = "invalid", base = "glass" } })
assert(usage.preference(invalidStyle, "dashboard_style", "glass") == "glass")
assert(not usage.setPreference(restored, "window_style", "invalid", "auto"))
assert(usage.setPreference(restored, "window_style", "auto", "auto") and not restored.window_style)
assert(usage.setPreference(restored, "window_style", "preview", "auto"))
assert(usage.preference(usage.restore(restored), "window_style", "auto") == "preview")
local sameApp = usage.windowCards({
    { id = "1", app_id = "Editor", output = "A", workspace = "two" },
    { id = "2", app_id = "Editor", output = "A", workspace = "two" },
    { id = "3", app_id = "Editor", output = "B", workspace = "other" },
}, workspaces, ids)
local all = usage.windowGroups(sameApp, "flat")[1]
assert(#usage.applicationCards(all.cards, {})[1].members == 3)
local ws = usage.windowGroups(sameApp, "workspace")
assert(#usage.applicationCards(ws[1].cards, {})[1].members == 2)
assert(usage.applicationCards(ws[2].cards, {})[1].id == "3")
-- A close-all confirmation covers exactly the displayed scope and matching IDs.
do
    local request = usage.applicationCards(ws[1].cards, {})[1]
    request.scope, request.scopeId = ws[1].scope, ws[1].scopeId
    assert(usage.confirmedGroup(ws, request) == ws[1])
    assert(not usage.confirmedGroup({ ws[2] }, request))
    assert(not usage.confirmedGroup(usage.windowGroups(sameApp, "columns"), request))
    local outputs = usage.windowGroups(sameApp, "rows")
    request.scope, request.scopeId = outputs[1].scope, outputs[1].scopeId
    assert(usage.confirmedGroup(outputs, request) == outputs[1])

    local a, b, c = sameApp[1], sameApp[2], sameApp[3]
    a.title, b.title, c.title = "match", "match", "other"
    local filtered = usage.filterWindows({ all }, {}, function(text) return text == "match" end)
    request = usage.applicationCards(filtered[1].cards, {})[1]
    assert(usage.confirmedGroup(filtered, request))
    assert(usage.confirmedGroup({ { cards = { b, a } } }, request))
    assert(not usage.confirmedGroup({ all }, request))
    assert(not usage.confirmedGroup({ { cards = { a } } }, request))
    assert(not usage.confirmedGroup({ { cards = { a, c } } }, request))
    request.members = { a, a }
    assert(not usage.confirmedGroup(filtered, request))
end
local prefs5 = usage.restore({ outputGrouping = { A = true } })
local function enabled(group)
    return usage.groupingEnabled(prefs5, false, group.scope, group.scopeId)
end
assert(usage.setGrouping(prefs5, false, nil, nil, true))
assert(enabled(all) and enabled(ws[1]) and enabled(ws[2]))
assert(usage.setGrouping(prefs5, false, ws[1].scope, ws[1].scopeId, false))
prefs5 = usage.restore(prefs5)
assert(not enabled(ws[1]) and enabled(ws[2]) and enabled(all))
assert(usage.setGrouping(prefs5, false, nil, nil, false))
assert(not enabled(all) and not enabled(ws[2]))
for _, layout in ipairs({ "columns", "rows" }) do
    assert(enabled(usage.windowGroups(sameApp, layout)[1]))
end
assert(usage.setGrouping(prefs5, false, ws[1].scope, ws[1].scopeId, false))
assert(next(prefs5.workspaceGrouping) == nil)
assert(usage.setGrouping(prefs5, true, nil, nil, false))
assert(usage.groupingEnabled(usage.restore(prefs5), true) == false)
-- Dock drops insert rather than swap, preserving unavailable pins and unrelated order.
do
    local order = { "a", "hidden", "b", "c" }
    assert(usage.movePin(order, "a", "c", "after"))
    assert(table.concat(order, ",") == "hidden,b,c,a")
    assert(usage.movePin(order, "c", "hidden", "before"))
    assert(table.concat(order, ",") == "c,hidden,b,a")
    assert(usage.movePin(order, "c", "a", "before"))
    assert(usage.movePin(order, "a", "hidden", "after"))
    assert(table.concat(order, ",") == "hidden,a,b,c")
    assert(not usage.movePin(order, "a", "b", "before"))
    assert(not usage.movePin(order, "b", "a", "after"))
    assert(not usage.movePin(order, "b", "b", "before"))
    assert(not usage.movePin(order, "missing", "b", "after"))
    assert(not usage.movePin(order, "b", "missing", "before"))
    assert(not usage.movePin(order, "a", "c", "swap"))
    assert(table.concat(order, ",") == "hidden,a,b,c")
end

-- Dock pins stay first, and running apps merge across monitors even with grouping off.
local pins = { { id = "idle" }, { id = "browser" } }
local dockGroups = {
    { cards = { { id = "1", app = "editor" }, { id = "2", app = "browser" }, { id = "3", appId = "editor" } } },
    { cards = { { id = "4", app = "browser" }, { id = "5", appId = "editor" }, { id = "6" }, { id = "7" } } },
}
-- Overview falls back only when the underlying snapshot is empty, not after filtering.
assert(usage.overviewSelection({}, {}, false) == nil)
assert(usage.overviewSelection(dockGroups, dockGroups, true) == nil)
local empty = usage.overviewSelection(dockGroups, {}, false)
assert(empty and #empty == 0)
local visibleWindows, active = usage.overviewSelection(dockGroups, dockGroups, false, "4")
assert(#visibleWindows == 7 and active == 4 and visibleWindows[active].id == "4")
visibleWindows, active = usage.overviewSelection(dockGroups, { dockGroups[2] }, false, "4")
assert(active == 1 and visibleWindows[active].id == "4")
visibleWindows, active = usage.overviewSelection(dockGroups, { dockGroups[1] }, false, "4")
assert(active == 1 and visibleWindows[active].id == "1")

-- Scope counts follow search before selecting a monitor or workspace. Empty
-- destinations remain available and repeated workspace indices are independent.
local overviewWorkspaces = {
    { id = "b1", output = "B", index = 1, active = true },
    { id = "a10", output = "A", index = 10 },
    { id = "a2", output = "A", index = 2 },
    { id = "a1", output = "A", index = 1, active = true },
}
local spacesForOverview = usage.moveTargets(overviewWorkspaces, true)
assert(spacesForOverview[1].active and not spacesForOverview[2].active and spacesForOverview[4].active)
local marked = usage.windowCards({ { workspace = "a2" }, { workspace = "b1" } }, overviewWorkspaces, {})
assert(not marked[1].workspaceActive and marked[2].workspaceActive)
assert(spacesForOverview[1].workspace == "a1" and spacesForOverview[2].workspace == "a2")
local overviewGroups = { { spaces = spacesForOverview, cards = {
    { id = "1", output = "A", workspace = "a1", app = "browser" },
    { id = "2", output = "B", workspace = "b1", app = "browser" },
    { id = "3", output = "A", workspace = "a2", app = "editor" },
} } }
local matches = usage.filterWindows(overviewGroups, { browser = true }, function() return false end)
local scoped, position, filters, scope = usage.overviewSelection(overviewGroups, matches, false, "1", "workspace:b1")
assert(scope == "workspace:b1" and #scoped == 1 and scoped[position].id == "2")
local counts = {}
for _, filter in ipairs(filters) do counts[filter.key] = filter.count end
assert(counts.all == 2 and counts["output:A"] == 1 and counts["output:B"] == 1)
assert(counts["workspace:a1"] == 1 and counts["workspace:a2"] == 0 and counts["workspace:a10"] == 0)
scoped, position = usage.overviewSelection(overviewGroups, overviewGroups, false, "3", "output:A")
assert(#scoped == 2 and position == 2 and scoped[position].id == "3")
assert(#usage.overviewSelection(overviewGroups, matches, false, nil, "workspace:a2") == 0)
scoped, position, filters, scope = usage.overviewSelection(overviewGroups, matches, false, "2", "workspace:removed")
assert(scope == "all" and #scoped == 2 and position == 2)

-- A manual monitor order applies to every navigation mode and the sorted grid,
-- without changing source groups, workspace order, scope or selected identity.
do
    local prefs = usage.restore(nil)
    assert(not usage.moveOverviewOutput(prefs, spacesForOverview, "A", "B", "before"))
    assert(not prefs.overviewOutputOrder)
    assert(usage.moveOverviewOutput(prefs, spacesForOverview, "B", "A", "before"))
    local order = usage.restore(prefs).overviewOutputOrder
    assert(table.concat(order, ",") == "B,A")
    local cards, selected, nav = usage.overviewSelection(overviewGroups, overviewGroups, false, "1", "all",
        "default", nil, order)
    assert(cards[1].id == "2" and selected == 2 and cards[3].id == "3")
    assert(nav[1].key == "all" and nav[2].output == "B" and nav[4].output == "A")
    assert(nav[5].space.workspace == "a1" and nav[7].space.workspace == "a10")
    for _, mode in ipairs({ "capsules", "sidebar", "hierarchical" }) do
        local groups = usage.navigationGroups(nav, "output:B", mode, false)
        assert((mode == "hierarchical" and groups[1][2] or groups[2][1]).output == "B")
    end
    local subset, _, _, activeScope = usage.overviewSelection(overviewGroups, matches, false, nil, "output:A",
        "default", nil, order)
    assert(#subset == 1 and subset[1].id == "1" and activeScope == "output:A")
    assert(overviewGroups[1].cards[1].id == "1" and spacesForOverview[1].output == "A")
    local nextSpaces = { { output = "A" }, { output = "C" } }
    assert(not usage.moveOverviewOutput(prefs, nextSpaces, "B", "A", "after"))
    assert(usage.moveOverviewOutput(prefs, nextSpaces, "C", "A", "before"))
    assert(table.concat(prefs.overviewOutputOrder, ",") == "B,C,A")
    assert(not usage.moveOverviewOutput(prefs, nextSpaces, "C", "A", "invalid"))
    local restored = usage.restore({ overviewOutputOrder = { "B", false, "", "B", "A" } })
    assert(table.concat(restored.overviewOutputOrder, ",") == "B,A")
end

-- Keep all destinations during a drag, even for a hidden or empty workspace.
for _, mode in ipairs({ "capsules", "sidebar", "hierarchical" }) do
    local groups = usage.navigationGroups(filters, "workspace:b1", mode, mode == "hierarchical")
    assert(#groups == 3 and groups[1][1].key == "all")
    assert(groups[2][1].key == "output:A" and groups[2][4].key == "workspace:a10")
    assert(groups[3][2].key == "workspace:b1")
end
local tiers = usage.navigationGroups(filters, "all", "hierarchical", false)
assert(#tiers == 1 and #tiers[1] == 3)
tiers = usage.navigationGroups(filters, "output:A", "hierarchical", false)
assert(#tiers[2] == 3 and tiers[2][2].count == 0)
tiers = usage.navigationGroups(filters, "workspace:b1", "hierarchical", false)
assert(#tiers[2] == 1 and tiers[2][1].key == "workspace:b1")
tiers = usage.navigationGroups({ filters[1], filters[3] }, "all", "hierarchical", false)
assert(tiers[2][1].key == "workspace:a1")

local dock = usage.dockEntries(pins, dockGroups)
assert(#dock == 6 and dock[1].pinned and dock[1].app == "idle" and #dock[1].windows == 0)
assert(dock[2].pinned and #dock[2].windows == 2 and dock[2].windows[2].id == "4")
assert(not dock[3].pinned and dock[3].app == "editor" and dock[3].windows[1].id == "1")
assert(dock[4].key ~= dock[3].key and #dock[4].windows == 2 and dock[4].fallback == "editor")
assert(dock[5].key ~= dock[6].key and #dock[5].windows == 1)
assert(#usage.dockEntries(pins, {}) == 2 and #usage.dockEntries({}, {}) == 0)
local running = usage.dockEntries({}, dockGroups)
assert(#running == 5 and not running[2].pinned and running[2].key == dock[2].key)
assert(#usage.dockEntries(pins, { dockGroups[1] })[2].windows == 1)

-- Dashboard sorting uses desktop names, numeric workspaces and stable ties.
do
    local source = {
        { id = "1", app = "a", title = "Zoo", output = "A", index = 10 },
        { id = "2", app = "b", title = "beta", output = "B", index = 2 },
        { id = "3", app = "a", title = "Alpha", output = "A", index = 2 },
        { id = "4", fallback = "Delta", output = "A" },
        { id = "5", app = "b", title = "Beta", output = "A", index = 2 },
    }
    local catalog = { a = { name = "zebra" }, b = { name = "Browser" } }
    local function order(mode)
        local ids = {}
        for _, card in ipairs(usage.sortedWindows(source, mode, catalog)) do
            table.insert(ids, card.id)
        end
        return table.concat(ids)
    end
    assert(order("application") == "25431")
    assert(order("monitor") == "53142")
    assert(order("workspace") == "53214")
    assert(order("title") == "32541")
    assert(order("application,monitor,workspace,title") == "52431")
    assert(order("monitor,application") == "54312")
    assert(order("workspace,application,monitor,title") == "52314")
    assert(order("title,monitor") == "35241")
    assert(order("default") == "12345")
    local chain = "application,monitor,workspace,title"
    local sorted = usage.sortedWindows(source, chain, catalog)
    local function hints(mode)
        local groups = usage.overviewGroups(usage.sortedWindows(source, mode, catalog), mode, catalog)
        return groups
    end
    assert(table.concat(hints(chain)) == "11233")
    assert(table.concat(hints("monitor,application")) == "11112")
    assert(table.concat(hints("workspace,monitor")) == "11123")
    assert(not hints("title,monitor") and not hints("default") and not hints("stable"))
    assert(not usage.overviewGroups({ source[1], source[3] }, "monitor", catalog))
    local expanded = usage.applicationCards(sorted, { ["desktop:b"] = true })
    assert(expanded[1].app == "b" and expanded[2].id == "5" and expanded[3].id == "2")
    assert(usage.restore({ windowSort = chain }).windowSort == chain)
    local prefs = usage.restore({ windowSort = "title", overviewWindowSort = chain })
    assert(prefs.windowSort == "title" and prefs.overviewWindowSort == chain)
    assert(usage.restore({ overviewWindowSort = "stable" }).overviewWindowSort == "stable")
    assert(usage.restore({ overviewWindowSort = "stable,title" }).overviewWindowSort == "default")
    local groups = { { cards = source } }
    local ordered, selected = usage.overviewSelection(groups, groups, false, "1", "all", chain, catalog)
    assert(ordered[1].id == "5" and selected == 5 and ordered[selected].id == "1")
    ordered, selected = usage.overviewSelection(groups, groups, false, "3", "all", "title", catalog, { "B", "A" })
    assert(ordered[1].id == "2" and selected == 2 and ordered[2].id == "3" and ordered[5].id == "1")
    assert(source[1].id == "1" and source[5].id == "5")
    local subset = { { cards = { source[1], source[5] } } }
    ordered, selected = usage.overviewSelection(groups, subset, false, "2", "all", "title", catalog)
    assert(selected == 1 and ordered[1].id == "5")
    for _, invalid in ipairs({ "", "application,monitor,application", "title,default", "monitor,", ",title", "title,,workspace" }) do
        assert(usage.restore({ windowSort = invalid }).windowSort == "default")
        assert(usage.restore({ overviewWindowSort = invalid }).overviewWindowSort == "default")
    end
    local grouped = usage.applicationCards(usage.sortedWindows(source, "title", catalog), { ["desktop:a"] = true })
    assert(grouped[1].app == "a" and grouped[2].id == "3" and grouped[3].id == "1")
    assert(usage.restore({ windowSort = "invalid" }).windowSort == "default")
    for _, mode in ipairs(usage.windowSortModes) do
        local restored = usage.restore({ windowSort = mode, appSort = "recent" })
        assert(restored.windowSort == mode and restored.appSort == "recent")
    end
end

print("Usage tests passed")
