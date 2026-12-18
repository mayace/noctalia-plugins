-- Input logic only: a fast wheel burst must not repeatedly focus the same stale neighbor.
local commands, publish, now = {}, nil, 0
local function noop() end
local env = setmetatable({
    math = setmetatable({ clamp = function(x, lo, hi) return math.max(lo, math.min(x, hi)) end }, { __index = math }),
    noctalia = {
        commandExists = function() return false end,
        nowMs = function() return now end,
        state = { get = noop, watch = function(_, callback) publish = callback end },
        runAsync = function(args) table.insert(commands, args); return true end,
    },
}, { __index = _G })
local navigation = assert(loadfile("workspace-navigator/navigation.luau", "t", env))()
navigation.watch("DP-1", noop)
local onScroll = navigation.scroll
local function focus(index, workspace)
    publish({ output = "DP-1", mode = "deck", workspace = workspace or "w", current = index, count = 3,
        previous = index > 1 and tostring(index - 1) or nil, next = index < 3 and tostring(index + 1) or nil })
end
focus(3)
onScroll("horizontal", -1)
onScroll("vertical", 1)
assert(#commands == 0)
onScroll("vertical", -1)
focus(3) -- App metadata can refresh while the first step is pending.
onScroll("vertical", -1)
assert(#commands == 1 and commands[1][4] == "2")
focus(2)
assert(#commands == 2 and commands[2][4] == "1")
focus(1)
onScroll("vertical", 1)
onScroll("vertical", 1)
focus(2, "other")
assert(#commands == 3) -- Never replay a pending move onto a new workspace.
onScroll("vertical", -1)
now = 1000
onScroll("vertical", 1)
assert(#commands == 5 and commands[5][4] == "3")
publish({ output = "DP-2", current = 2, count = 3, previous = "1", mode = "spread" })
onScroll("vertical", -1)
navigation.open()
assert(#commands == 5)
focus(3)
navigation.open()
assert(commands[6][3] == "overview-open" and commands[6][4] == "deck")
onScroll("vertical", -1)
onScroll("vertical", -1)
navigation.cancel()
focus(2)
assert(#commands == 7) -- Leaving the widget cancels queued motion.
publish({})
navigation.open()
assert(#commands == 7)
print("navigation: ok")
