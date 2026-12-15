-- Run from the repository root: lua empty-workspace-dashboard/tests/compositors.lua
local root = "empty-workspace-dashboard/"
local targets = dofile(root .. "visibility.luau")
local usage = dofile(root .. "usage.luau")
local niri = dofile(root .. "niri.luau")
local umbriel = dofile(root .. "umbriel.luau")
local send, state, areas
noctalia = {
    compositor = { subscribe = function(_, callback) send = callback end },
    outputs = function() return { { name = "winit", width = 1260, height = 700 } } end,
}
local function update(snapshot, event)
    if snapshot.areas then areas = snapshot.areas end
    if event ~= "outputs" then state = snapshot end
end
local function visible()
    local ws = targets(state.workspaces, state.windows, state.layers, "focused")
    return ws and ws.id
end

niri.subscribe(update)
local function workspaces()
    send("WorkspacesChanged", { workspaces = {
        { id = 1, idx = 1, output = "winit", is_active = true, is_focused = true },
        { id = 5, idx = 2, output = "winit", is_active = false, is_focused = false },
    } })
end
workspaces()
assert(not state and areas.winit.width == 1260)
send("WindowsChanged", { windows = {} })
assert(visible() == "1")
send("WorkspaceActiveWindowChanged", { workspace_id = 1, active_window_id = 3 })
assert(not visible())
send("WindowOpenedOrChanged", { window = { id = 3, workspace_id = 1 } })
send("WorkspaceActiveWindowChanged", { workspace_id = 1 })
assert(not visible()) -- Old window is still present until the move arrives.
send("WindowOpenedOrChanged", { window = { id = 3, workspace_id = 5, title = "test", app_id = "foot" } })
assert(visible() == "1" and #state.windows == 1)
local cards = usage.windowCards(state.windows, state.workspaces, {})
assert(cards[1].title == "test" and cards[1].workspace == "5" and cards[1].output == "winit")
assert(table.concat(niri.focusCommand(cards[1].id), " ") == "niri msg action focus-window --id 3")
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
