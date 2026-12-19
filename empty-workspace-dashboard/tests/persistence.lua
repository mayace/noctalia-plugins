-- Run from the repository root: lua empty-workspace-dashboard/tests/persistence.lua
-- Drive the real service with snapshots and record layer lifecycle commands, not UI rendering.
local root = "empty-workspace-dashboard/"
local state, commands, send = {}, {}
local settings = { visibility = "always", window_layout = "flat", group_applications = false }
local layer = { supportsInteractiveOutput = true }
local function record(action, id, props)
    table.insert(commands, { action = action, id = id, props = props })
end
layer.show = function(id) record("show", id) end
layer.hide = function(id) record("hide", id) end
layer.configure = function(id, props) record("configure", id, props) end
local api = {
    layer = layer, pluginDataDir = function() end, pluginDir = function() return root end,
    state = { set = function(key, value) state[key] = value end, watch = function() end },
    getConfig = function(key) return settings[key] end,
    runAsync = function() return true end,
}
local adapter = { subscribe = function(callback) send = callback end,
    canKeepAlive = function(layers) return layers[1] and layers[1].focus_on_enable end }
local env = setmetatable({ noctalia = api, require = function(name)
    if name == "./compositor.luau" then return adapter end
    return dofile(root .. name)
end }, { __index = _G })
assert(loadfile(root .. "service.luau", "t", env))()

local a = { output = "A", id = 1, active = true, focused = true, occupied = false, window_count = 0 }
local b = { output = "B", id = 2, active = true, focused = false, occupied = false, window_count = 0 }
local snapshot = { workspaces = { a, b }, windows = {}, layers = {} }
local function step(event)
    commands = {}
    send(snapshot, event or "workspaces")
end
local function onlyInput(name)
    assert(#commands == 1 and commands[1].action == "configure" and commands[1].id == "dashboard")
    assert(commands[1].props.output == nil and commands[1].props.interactiveOutput == name)
end

step()
assert(not state.persistentViews and state.passiveOutputs.B == 2)
snapshot.layers = { { focus_on_enable = true } }
layer.supportsInteractiveOutput = nil
step("layers")
assert(#commands == 0 and not state.persistentViews)
layer.supportsInteractiveOutput = true
step("layers")
assert(#commands == 2 and commands[1].id == "passive" and commands[1].action == "hide")
assert(commands[2].props.output == "all" and commands[2].props.interactiveOutput == "A")
state["search:A"] = { query = "abc" }
a.focused, b.focused = false, true
step()
onlyInput("B")
assert(state["search:A"].query == "abc" and state.persistentViews.workspaces.A == 1)
step("layers")
assert(#commands == 0)
state["search:B"] = { query = "editor", overviewApps = true }
b.occupied = true
step()
onlyInput("")
assert(not state.persistentViews.workspaces.B and state["search:B"].overviewApps)
b.occupied = false
step()
onlyInput("B")
a.id = 3
step()
assert(#commands == 0 and state["search:A"].query == "abc" and state.persistentViews.workspaces.A == 3)
snapshot.layers[1].focus_on_enable = false
step("layers")
assert(not next(state.persistentViews) and state.passiveOutputs.A == 3)
assert(commands[1].action == "hide" and commands[2].props.interactiveOutput == "all")
assert(commands[#commands].action == "show" and commands[#commands].id == "dashboard")
assert(state["search:B"].query == "editor" and state["search:A"].query == "abc")
-- Overview always has individual cards, regardless of Dashboard's grouping.
-- Switching to the dock-only layout must drop the available move commands.
settings.show_windows, settings.window_layout = true, "workspace"
a.index, b.index = 1, 2
table.insert(snapshot.workspaces, { id = 4, index = 3, output = "B", active = false, window_count = 0 })
snapshot.windows = { { id = "editor", workspace = a.id, title = "Editor" } }
state.profile.layout = "overview"
step("windows")
local group = state.openWindows[1]
assert(group.cards[1].movable and group.cards[1].id == "editor")
assert(#group.targets == 2 and group.targets[1].workspace == b.id and group.targets[1].focused)
assert(#group.spaces == 3 and group.spaces[3].workspace == 4)
state.profile.layout = "launchpad"
step("windows")
assert(state.openWindows[1].targets == nil and state.openWindows[1].spaces == nil)
print("Persistence tests passed")
