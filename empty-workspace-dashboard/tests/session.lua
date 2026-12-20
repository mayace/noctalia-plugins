-- Run from the repository root: lua empty-workspace-dashboard/tests/session.lua
-- Exercise the real controller with in-memory state and no compositor or renderer.
local root = "empty-workspace-dashboard/"
local usage = dofile(root .. "usage.luau")
local area = { width = 1500, height = 900 }
local apps = { { id = "one", name = "App One" }, { id = "two", name = "App Two" } }
local group = {
    spaces = { { output = "A", workspace = 7, index = 1 } },
    cards = { { id = "first", app = "one", workspace = 7 }, { id = "second", app = "two", workspace = 7 } },
}
local state = {
    profile = usage.restore({ layout = "overview" }), areas = { A = area, B = area },
    catalog = { apps = apps }, openWindows = { group },
}
local function noop() end
local function controller(output, visibility, passive)
    local view, watches = nil, {}
    local settings = { background_opacity = 25, visibility = visibility, show_all = true }
    local modules = {
        ["./compositor.luau"] = { canKeepAlive = noop }, ["./usage.luau"] = usage,
        ["./styles.luau"] = { get = noop }, ["./compact.luau"] = noop,
        ["./dashboard_layout.luau"] = { cardWidth = noop },
        ["./launchpad.luau"] = { gridColumns = function() return 6 end, rowHeight = 100 },
        ["./dock.luau"] = {},
        ["./windows.luau"] = { begin = noop, finish = noop, reset = noop, awaitingHover = noop },
        ["./overview.luau"] = { panel = function(v) view = v end },
    }
    local env = setmetatable({
        require = function(name) return assert(modules[name]) end,
        math = setmetatable({ clamp = function(n, lo, hi) return math.max(lo, math.min(n, hi)) end }, { __index = math }),
        layer = { outputName = function() return output end, render = noop, setNeedsFrameTick = noop },
        ui = { input = function(props) return props end, column = noop, spacer = noop },
        noctalia = {
            layer = { supportsInteractiveOutput = true },
            getConfig = function(key) return settings[key] end,
            fuzzyScore = function(q, text) return text:find(q, 1, true) end,
            state = {
                get = function(key) return state[key] end,
                set = function(key, value) assert(not passive); state[key] = value end,
                watch = function(key, callback) watches[key] = callback end,
            },
        },
    }, { __index = _G })
    local dashboard = assert(loadfile(root .. "dashboard.luau", "t", env))()
    dashboard.start(passive)
    return function() return view end, watches, dashboard
end

-- Store both selections, then leave the workspace and return on the mounted layer.
state.persistentViews = { active = "A", workspaces = { A = 1 } }
local current, watches, dashboard = controller("A", "always", false)
current().searchInput().onChange("App")
current().controls.overviewScope = "workspace:7"
-- The modal consumes dashboard shortcuts and Escape dismisses it without clearing search.
current().controls.dockGroup, current().controls.dockClose = "desktop:one", { key = "desktop:one" }
dashboard.onKey("Down", true)
assert(current().controls.windowId == "first")
dashboard.onKey("Escape", true)
assert(not current().controls.dockClose and not current().controls.dockGroup and current().query == "App")
dashboard.onKey("Down", true)
current().controls.overviewApps = true
current().render()
dashboard.onKey("Down", true)
watches.persistentViews({ active = "", workspaces = {} })
watches.persistentViews({ active = "A", workspaces = { A = 2 } })
local function checkSession(v)
    assert(v.query == "App" and v.controls.overviewApps and not v.windowMatches)
    assert(v.controls.overviewScope == "workspace:7" and v.controls.windowId == "second")
    assert(v.matches[v.selected].app.id == "two")
end
checkSession(current())

-- A passive copy can read but cannot replace the interactive session.
state.passiveOutputs = { A = 2 }
local passive = controller("A", "always", true)
checkSession(passive())
state.persistentViews = nil
local other = controller("B", "focused", false)
assert(other().query == "" and other().windowMatches and other().controls.overviewScope == "all")

-- Recreate on A with a reordered catalog and verify stable IDs and stale scope fallback.
state.catalog = { apps = { apps[2], apps[1] } }
local restored, events = controller("A", "focused", false)
assert(not events.persistentViews)
checkSession(restored())
restored().controls.overviewApps = false
restored().render()
assert(restored().windowMatches[restored().windowIndex].id == "second")
events.openWindows({ { cards = { group.cards[1] }, spaces = {} } })
assert(restored().controls.overviewScope == "all" and restored().controls.windowId == "first")
restored().clearSearch()
assert(state["search:A"].query == "" and not state.profile.query and not state.profile.windowId)
print("Session tests passed")
