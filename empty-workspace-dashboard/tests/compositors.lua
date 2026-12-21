-- Run from the repository root: lua empty-workspace-dashboard/tests/compositors.lua
local root = "empty-workspace-dashboard/"
local targets = dofile(root .. "visibility.luau")
local usage = dofile(root .. "usage.luau")
local niri = dofile(root .. "niri.luau")
local deck = "/opt/umbriel-deck/bin/umbriel"
noctalia = { commandExists = function() return false end }
local umbriel = dofile(root .. "umbriel.luau")
noctalia.commandExists = function(path) return path == deck end
local custom = dofile(root .. "umbriel.luau")
assert(custom.focusCommand("abc")[1] == deck)
assert(custom.closeCommand("abc")[1] == deck)
assert(table.concat(umbriel.closeCommand("abc"), " ") == "umbriel msg window-close abc")
assert(table.concat(niri.closeCommand("3"), " ") == "niri msg action close-window --id 3")
for _, adapter in ipairs({ niri, umbriel }) do
    assert(not adapter.closeCommand(nil) and not adapter.closeCommand(""))
end
assert(custom.moveCommand("abc", { index = 1, output = "DP-1" })[1] == deck)
-- Neither a custom CLI nor a different layer's rule proves the dashboard can regain focus.
local layer = { namespace = "noctalia-plugin:cesar/empty-workspace-dashboard:dashboard", mapped = true }
assert(not niri.canKeepAlive and not custom.canKeepAlive(nil) and not custom.canKeepAlive({ layer }))
layer.focus_on_enable = true
assert(umbriel.canKeepAlive({ layer }))
assert(not umbriel.canKeepAlive({ layer, { namespace = layer.namespace, mapped = true, focus_on_enable = false } }))
layer.mapped = false
assert(not umbriel.canKeepAlive({ layer, { namespace = "other", mapped = true, focus_on_enable = true } }))
local send, state, areas, delayed
local mode = "focused"
local outputs = { { name = "winit", width = 1260, height = 700 } }
local surfaces = { { namespace = "noctalia-bar-main", output = "winit" } }
local bars = { main = { position = "top", reserve_space = true, thickness = 34, margin_edge = 4 } }
local queries = 0
noctalia = {
    compositor = { subscribe = function(_, callback) send = callback end },
    outputs = function() return outputs end,
    getConfig = function() return mode end,
    getSetting = function() return bars end,
    json = { decode = function() return surfaces end },
    runAsync = function(argv, finish)
        assert(table.concat(argv, " ") == "niri msg -j layers")
        queries = queries + 1
        if delayed then delayed = finish else finish({ exitCode = 0 }) end
        return true
    end,
}
local function update(snapshot, event)
    if snapshot.areas then areas = snapshot.areas end
    if event ~= "outputs" then state = snapshot end
end
local function visible()
    local ws = targets(state.workspaces, state.windows, state.layers, "focused")
    return ws and ws.id
end

local poll, refresh = niri.subscribe(update)
local function workspaces()
    send("WorkspacesChanged", { workspaces = {
        { id = 1, idx = 1, output = "winit", is_active = true, is_focused = true },
        { id = 5, idx = 2, output = "winit", is_active = false, is_focused = false },
    } })
end
workspaces()
assert(not state and queries == 0)
send("WindowsChanged", { windows = {} })
assert(visible() == "1" and areas.winit.width == 1260 and areas.winit.height == 662)
send("WorkspaceActiveWindowChanged", { workspace_id = 1, active_window_id = 3 })
poll()
assert(not visible() and queries == 1)
send("WindowOpenedOrChanged", { window = { id = 3, workspace_id = 1 } })
send("WorkspaceActiveWindowChanged", { workspace_id = 1 })
assert(not visible()) -- Old window is still present until the move arrives.
send("WindowOpenedOrChanged", { window = { id = 3, workspace_id = 5, title = "test", app_id = "foot" } })
assert(visible() == "1" and #state.windows == 1)
local cards = usage.windowCards(state.windows, state.workspaces, {})
assert(cards[1].title == "test" and cards[1].workspace == "5" and cards[1].output == "winit")
assert(table.concat(niri.focusCommand(cards[1].id), " ") == "niri msg action focus-window --id 3")
-- A monitor target also brings a window from a hidden workspace on that monitor.
local destinations = usage.moveTargets(state.workspaces)
assert(#destinations == 1 and destinations[1].workspace == "1")
assert(table.concat(niri.moveCommand(cards[1].id, destinations[1]), " ")
    == "niri msg action move-window-to-monitor --id 3 winit")
destinations = usage.moveTargets({
    { id = "8", index = 3, output = "DP-1", active = true, focused = false },
    { id = "9", active = true, focused = false },
    state.workspaces[1], state.workspaces[2],
})
assert(#destinations == 2 and destinations[1].focused and destinations[2].output == "DP-1")
assert(destinations[2].workspace == "8" and cards[1].movable)
assert(table.concat(umbriel.moveCommand("abc", destinations[2]), " ")
    == "umbriel msg window-move-to-workspace-silent --index 3 --output DP-1 --window abc")
send("WorkspaceActivated", { id = 5, focused = true })
assert(not visible() and not state.workspaces[1].active)
send("WindowClosed", { id = 3 })
assert(visible() == "5")
send("reset")
assert(not visible() and not next(areas))
send("WindowsChanged", { windows = { { id = 4, workspace_id = 1 } } })
assert(not visible() and not state.windows)
workspaces()
assert(not visible() and state.windows[1].id == "4")
send("WindowsChanged", { windows = {} })
assert(visible() == "1")

-- Change focus between two simultaneously active workspaces, then unplug one.
outputs[2] = { name = "DP-1", width = 1600, height = 900 }
surfaces[2] = { namespace = "noctalia-bar-main", output = "DP-1" }
bars.main.monitor = { dp = { match = "DP-1", position = "left", thickness = 40 } }
mode = "dim"
send("WorkspacesChanged", { workspaces = {
    { id = 1, output = "winit", is_active = true, is_focused = true },
    { id = 2, output = "DP-1", is_active = true, is_focused = false },
} })
poll()
assert(areas["DP-1"].width == 1556 and areas["DP-1"].height == 900)
local function check(expected, connector, id)
    local active, passive = targets(state.workspaces, state.windows, state.layers, mode)
    assert((active and active.id) == expected)
    if connector then assert(passive[connector] == id) else assert(not next(passive)) end
end
check("1", "DP-1", "2")
send("WorkspaceActivated", { id = 2, focused = true })
check("2", "winit", "1")
mode = "always"
send("WindowOpenedOrChanged", { window = { id = 8, workspace_id = 2 } })
check(nil, "winit", "1")
mode = "focused"
refresh()
check(nil)
mode = "always"
refresh()
check(nil, "winit", "1")
surfaces[3] = { namespace = "noctalia-desktop-widgets-editor" }
poll()
check(nil)
surfaces[3], surfaces[2], outputs[2] = nil, nil, nil
outputs[1].height = 560
workspaces()
poll()
check("1")
assert(not areas["DP-1"] and areas.winit.height == 522)
-- Ignore a failed refresh rather than exposing the dashboard over the editor.
surfaces = { { namespace = "noctalia-desktop-widgets-editor" } }
poll()
check(nil)
delayed = true
poll()
delayed({ exitCode = 1 })
check(nil)
poll()
local before = queries
poll()
assert(queries == before)
send("reset")
delayed({ exitCode = 0 })
assert(not visible() and not next(areas))
-- A missing CLI must not prevent basic launching on a fresh connection.
noctalia.runAsync = function() return false end
workspaces()
send("WindowsChanged", { windows = {} })
check("1")
assert(areas.winit.height == 560)

local enabled = false
local function enableMoves() enabled = true end
umbriel.checkMoves(enableMoves) -- missing CLI
local completion, cli = "", "umbriel"
local probe = "window-move-to-workspace-silent --window"
noctalia.runAsync = function(argv, finish)
    assert(table.concat(argv, " ") == cli .. " complete -- msg " .. probe)
    finish({ exitCode = 0, stdout = completion })
    return true
end
umbriel.checkMoves(enableMoves) -- stock CLI
assert(not enabled)
completion, cli = "--window\ttarget window\n", deck
custom.checkMoves(enableMoves)
assert(enabled)
probe, enabled = "window-swap", false
completion = "window-swap-left\tSwap left\nwindow-swap-next\tSwap next\n"
custom.checkSwaps(enableMoves)
assert(not enabled)
completion = completion .. "window-swap\tSwap two tiles\n"
local across
custom.checkSwaps(function(value) across = value end)
assert(across == false)
completion = completion .. "window-swap-across\tSwap across workspaces\n"
custom.checkSwaps(function(value) across = value end)
assert(across == true)
assert(table.concat(custom.swapCommand("left", "right", "same"), " ") == deck .. " msg window-swap left right")
assert(table.concat(custom.swapCommand("left", "right", "across"), " ") == deck .. " msg window-swap-across left right")
local eligible = usage.windowCards({
    { id = "a", workspace = "u", scratchpad = "" },
    { id = "b", workspace = "u", pinned = true },
    { id = "c", workspace = "u", minimized = true },
    { id = "d", workspace = "u", scratchpad = "notes" },
    { id = "e", workspace = "" },
}, { { id = "u", index = 1, output = "DP-1" } }, {})
assert(eligible[1].movable)
for i = 2, #eligible do assert(not eligible[i].movable) end

-- A hidden, moved or ineligible card must not receive a stale drop.
local tiles = usage.windowCards({
    { id = "source", workspace = "u" }, { id = "target", workspace = "u" },
    { id = "float", workspace = "u", floating = true }, { id = "other", workspace = "v" },
    { id = "full", workspace = "u", fullscreen = true }, { id = "max", workspace = "u", maximized = true },
    { id = "pinned", workspace = "u", pinned = true },
}, { { id = "u", index = 1 }, { id = "v", index = 2 } }, {})
local swaps = usage.swapTargets(tiles, "source", "same")
assert(swaps.target and not swaps.source and not swaps.float and not swaps.other)
assert(not swaps.full and not swaps.max and not swaps.pinned)
assert(not next(usage.swapTargets(tiles, "float")))
assert(not next(usage.swapTargets(tiles, "missing")))
swaps = usage.swapTargets(tiles, "source", "across")
assert(swaps.target == "same" and swaps.other == "across" and not swaps.float)
tiles[2].workspace = "v"
assert(not next(usage.swapTargets(tiles, "source", "same")))
assert(usage.swapTargets(tiles, "source", "across").target == "across")
tiles[2].movable = false
assert(not usage.swapTargets(tiles, "source", "across").target)

-- Resolve drops by stable IDs even if workspace indices change during the drag.
local destination = { workspace = "v", output = "DP-2", index = 2 }
local group = { cards = eligible, targets = { destination, { workspace = "u" } } }
-- Move here must follow focus and reject unsupported, closed or already-local windows.
assert(not usage.moveHereWorkspace(group, "a"))
destination.focused = true
assert(usage.moveHereWorkspace(group, "a") == "v")
assert(not usage.moveHereWorkspace(group, "b"))
assert(not usage.moveHereWorkspace(group, "closed"))
assert(not usage.moveHereWorkspace({ cards = eligible }, "a"))
destination.focused, group.targets[2].focused = false, true
assert(not usage.moveHereWorkspace(group, "a"))
destination.index = 3
assert(usage.moveDestination(group, "a", "v").index == 3)
assert(not usage.moveDestination(group, "a", "u")) -- already there
assert(not usage.moveDestination(group, "b", "v")) -- no longer movable
assert(not usage.moveDestination(group, "closed", "v"))
assert(not usage.moveDestination(group, "a", "removed"))
assert(not usage.moveDestination(nil, "a", "v"))
-- Only Overview's explicit workspace drop path can target an inactive workspace.
group.spaces = { { workspace = "hidden", output = "DP-2", index = 4 } }
assert(not usage.moveDestination(group, "a", "hidden"))
assert(usage.moveDestination(group, "a", "hidden", true).index == 4)
group.spaces[1].index = 6
local hidden = usage.moveDestination(group, "a", "hidden", true)
assert(table.concat(umbriel.moveCommand("a", hidden), " ")
    == "umbriel msg window-move-to-workspace-silent --index 6 --output DP-2 --window a")
assert(not usage.moveDestination(group, "b", "hidden", true))
assert(not usage.moveDestination({ cards = eligible, spaces = group.spaces }, "a", "hidden", true))
group.spaces = {}
assert(not usage.moveDestination(group, "a", "hidden", true))

umbriel.subscribe(update)
send("workspaces", { { id = "u", output = "DP-1", occupied = false, window_count = 0, focused = true, active = true } })
send("windows", {})
assert(not visible())
send("layers", {})
assert(visible() == "u")
send("outputs", { { name = "DP-1", usable_area = { height = 900 } } })
assert(areas["DP-1"].height == 900)
send("layers", { { namespace = "noctalia-desktop-widgets-editor", mapped = true } })
assert(not visible())
assert(table.concat(umbriel.focusCommand("abc"), " ") == "umbriel msg window-focus abc")
send("reset")
assert(not visible() and not next(areas))
print("Compositor tests passed")
