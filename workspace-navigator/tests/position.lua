-- Run from the repository root: lua workspace-navigator/tests/position.lua
local position = dofile("workspace-navigator/umbriel.luau")
local workspace = { id = "w", active = true, focused = true, output = "DP-1", layout = "deck" }
local function tile(id, column, row)
    return { id = id, app_id = id, workspace = "w", output = "DP-1", column = column, column_count = 3, row = row or 0 }
end
local current = tile("middle", 1)
current.focused = true
local remote = tile("remote", 0)
remote.workspace, remote.output, remote.focused = "other", "DP-2", true
local left, right = tile("left", 0), tile("right", 2)
local state = { workspaces = { workspace }, windows = { remote, right, current, left }, overview = { open = false } }
local p = position(state)
assert(p.current == 2 and p.count == 3 and p.mode == "deck" and p.output == "DP-1")
assert(p.previous == "left" and p.next == "right")
assert(table.concat(p.apps, ",") == "left,middle,right" and p.selected == 2)
current.column, left.column = 0, 1
p = position(state)
assert(p.current == 1 and not p.previous and p.next == "left")
workspace.layout = "scrolling"
left.tab_hidden = true
table.insert(state.windows, tile("lower", 1, 2))
table.insert(state.windows, tile("visible", 1, 1))
p = position(state)
assert(p.mode == "spread" and p.next == "visible" and p.count == 3)
assert(table.concat(p.apps, ",") == "middle,visible,right")
current.row = 1
table.insert(state.windows, tile("above", 0, 0))
assert(position(state).apps[1] == "middle") -- Show the actual focused row, not the top row.
for _, key in ipairs({ "floating", "fullscreen" }) do
    current[key] = true
    assert(not position(state))
    current[key] = false
end
for _, count in ipairs({ 0, 1 }) do
    current.column_count = count
    assert(not position(state))
end
current.column_count = nil
assert(not position(state)) -- Older Umbriel build.
current.column_count = 3
state.overview.open = true
assert(not position(state))
state.overview.open = false
workspace.layout = "dwindle"
assert(not position(state))
workspace.layout, workspace.focused = "deck", false
assert(not position(state) and not position({}))
workspace.focused = true
state.windows = {}
for i = 1, 12 do
    local window = tile(tostring(i), i - 1)
    window.column_count = 12
    state.windows[i] = window
end
for _, i in ipairs({ 1, 6, 12 }) do
    state.windows[i].focused = true
    p = position(state)
    assert(#p.apps == 7 and p.apps[p.selected] == tostring(i))
    assert(p.selected == (i == 1 and 1 or i == 6 and 4 or 7))
    state.windows[i].focused = false
end
print("position: ok")
