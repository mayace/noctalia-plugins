-- Input logic only: a fast wheel burst must not repeatedly focus the same stale neighbor.
local commands, publish, now = {}, nil, 0
local function noop() end
local env = setmetatable({
    math = setmetatable({ clamp = function(x, lo, hi) return math.max(lo, math.min(x, hi)) end }, { __index = math }),
    ui = { row = noop, box = function() return {} end, spacer = noop },
    layer = { outputName = function() return "DP-1" end, render = noop },
    noctalia = {
        commandExists = function() return false end,
        getConfig = function(key) return key == "accent" and "primary" or "auto" end,
        nowMs = function() return now end,
        layer = { hide = noop },
        state = { get = noop, watch = function(_, callback) publish = callback end },
        runAsync = function(args) table.insert(commands, args); return true end,
    },
}, { __index = _G })
assert(loadfile("workspace-navigator/navigator.luau", "t", env))()
local function focus(index, workspace)
    publish({ output = "DP-1", mode = "deck", workspace = workspace or "w", current = index, count = 3,
        previous = index > 1 and tostring(index - 1) or nil, next = index < 3 and tostring(index + 1) or nil })
end
focus(3)
env.onScroll("horizontal", -1)
env.onScroll("vertical", 1)
assert(#commands == 0)
env.onScroll("vertical", -1)
focus(3) -- App metadata can refresh while the first step is pending.
env.onScroll("vertical", -1)
assert(#commands == 1 and commands[1][4] == "2")
focus(2)
assert(#commands == 2 and commands[2][4] == "1")
focus(1)
env.onScroll("vertical", 1)
env.onScroll("vertical", 1)
focus(2, "other")
assert(#commands == 3) -- Never replay a pending move onto a new workspace.
env.onScroll("vertical", -1)
now = 1000
env.onScroll("vertical", 1)
assert(#commands == 5 and commands[5][4] == "3")
publish({})
env.onScroll("vertical", -1)
env.openSelector()
assert(#commands == 5)
print("navigation: ok")
