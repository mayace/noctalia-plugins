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
    if name == "./desktop.luau" then return assert(loadfile(root .. name, "t", { noctalia = api }))() end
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
state["search:B"] = { query = "editor", overviewTab = "apps" }
b.occupied = true
step()
onlyInput("")
assert(not state.persistentViews.workspaces.B and state["search:B"].overviewTab == "apps")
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
-- A new window can arrive while another layout is active. Focus order still drives the dock.
local usage = dofile(root .. "usage.luau")
local editor = snapshot.windows[1]
local browser = { id = "browser", workspace = b.id, title = "Browser" }
snapshot.windows = { browser, editor }
step("windows")
state.profile.layout = "overview"
local chat = { id = "chat", workspace = b.id, title = "Chat" }
snapshot.windows = { chat, browser, editor }
step("windows")
local function stableOrder()
    local cards = usage.sortedWindows(state.openWindows[1].cards, "stable")
    local ids = {}
    for i, card in ipairs(cards) do ids[i] = card.id end
    return table.concat(ids, ",")
end
assert(stableOrder() == "editor,browser,chat" and state.openWindows[1].cards[1].id == "chat")
editor.title, editor.workspace = "Changed", b.id
snapshot.windows = { browser, chat, editor }
step("windows")
assert(stableOrder() == "editor,browser,chat")
snapshot.windows = { chat, editor }
step("windows")
assert(stableOrder() == "editor,chat")
snapshot.windows = { browser, chat, editor }
step("windows")
assert(stableOrder() == "editor,chat,browser")
-- A persisted confirmation must not erase new openings on startup or config reload.
local writes = 0
local watchers, savedPins = {}, nil
api.state.watch = function(key, callback) watchers[key] = callback end
settings.reset_statistics = "RESET"
api.pluginDataDir = function() return "/mock" end
api.readFile = function() return "profile" end
api.json = {
    decode = function() return { pins = { "editor", "browser", "mail" }, stats = { editor = { count = 2, lastOpened = 1 } } } end,
    encode = function(profile)
        savedPins = table.concat(profile.pins, ",")
        return "profile"
    end,
}
api.writeFile = function() writes = writes + 1 return true end
api.notify = function() end
assert(loadfile(root .. "service.luau", "t", env))()
env.onConfigChanged()
assert(state.profile.stats.editor.count == 2)
settings.reset_statistics = "RES"
env.onConfigChanged()
assert(state.profile.stats.editor.count == 2)
local before = writes
settings.reset_statistics = "RESET"
env.onConfigChanged()
assert(not next(state.profile.stats) and state.profile.pins[1] == "editor" and writes == before + 1)
state.profile.stats.editor = { count = 1, lastOpened = 3 }
env.onConfigChanged()
assert(state.profile.stats.editor.count == 1 and writes == before + 1)
-- Save a completed move once. Repeated, malformed and stale requests are harmless.
local move = { source = "editor", anchor = "mail", side = "after" }
before = writes
watchers.movePin(move)
assert(writes == before + 1 and savedPins == "browser,mail,editor")
assert(table.concat(state.profile.pins, ",") == savedPins and state.profile.stats.editor.count == 1)
watchers.movePin(move)
watchers.movePin(false)
watchers.movePin({ source = "mail", anchor = "removed", side = "before" })
assert(writes == before + 1 and table.concat(state.profile.pins, ",") == savedPins)
-- Revalidate monitor moves against the latest workspace snapshot and save only changes.
a.index, b.index = 1, 1
snapshot.workspaces = { a, b }
step()
before = writes
local reorder = { source = "A", anchor = "B", side = "after" }
watchers.moveOverviewOutput(reorder)
assert(writes == before + 1 and table.concat(state.profile.overviewOutputOrder, ",") == "B,A")
watchers.moveOverviewOutput(reorder)
snapshot.workspaces = { a }
step()
watchers.moveOverviewOutput({ source = "B", anchor = "A", side = "after" })
assert(writes == before + 1)
watchers.moveOverviewOutput({ reset = true })
assert(writes == before + 2 and not state.profile.overviewOutputOrder)
assert(table.concat(state.profile.pins, ",") == savedPins)
print("Persistence tests passed")
