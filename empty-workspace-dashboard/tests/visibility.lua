-- Run from the repository root: lua empty-workspace-dashboard/tests/visibility.lua
local targets = dofile("empty-workspace-dashboard/visibility.luau")
local a = { id = 1, output = "DP-1", active = true, focused = true, occupied = false, window_count = 0 }
local b = { id = 2, output = "DP-2", active = true, focused = false, occupied = false, window_count = 0 }
local hidden = { id = 3, output = "DP-2", active = false, focused = false, occupied = false, window_count = 0 }
local workspaces = { a, b, hidden }
local active, passive = targets(workspaces, {}, {}, "focused")
assert(active == a and not next(passive))

for _, mode in ipairs({ "always", "dim" }) do
    active, passive = targets(workspaces, {}, {}, mode)
    assert(active == a and passive["DP-2"] == 2 and not passive["DP-1"])
end

a.focused, b.focused = false, true
active, passive = targets(workspaces, {}, {}, "always")
assert(active == b and passive["DP-1"] == 1 and not passive["DP-2"])

b.occupied = true
active, passive = targets(workspaces, {}, {}, "always")
assert(not active and passive["DP-1"] == 1 and not passive["DP-2"])
b.occupied = false
local pinned = { output = "DP-1", visible = true }
active, passive = targets(workspaces, { pinned }, {}, "dim")
assert(active == b and not next(passive))

local editor = { namespace = "noctalia-desktop-widgets-editor", mapped = true }
active, passive = targets(workspaces, {}, { editor }, "always")
assert(not active and not next(passive))
active, passive = targets(workspaces, nil, {}, "always")
assert(not active and not next(passive))
print("Visibility tests passed")
