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

local profile = usage.restore({ pins = { "a.desktop", false, "a.desktop" }, stats = { invalid = {} } })
assert(#profile.pins == 1 and next(profile.stats) == nil)
assert(next(usage.restore(nil).stats) == nil)
assert(profile.layout == "compact" and usage.restore(nil).layout == "compact")
assert(usage.restore({ layout = "unknown" }).layout == "compact")
profile.layout = "dashboard"
assert(usage.restore(profile).layout == "dashboard")
print("Usage tests passed")
