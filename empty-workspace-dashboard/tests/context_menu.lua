-- Run from the repository root with: lua empty-workspace-dashboard/tests/context_menu.lua
local root = "empty-workspace-dashboard/"
local layer = {}
local capabilities = {}
local menuEnv = setmetatable({ layer = layer, noctalia = { layer = capabilities } }, { __index = _G })
local menu = assert(loadfile(root .. "context_menu.luau", "t", menuEnv))()
local card = { id = "7", app = "a", title = "Test", location = "A", workspace = "1", movable = true }
local group = { cards = { card }, targets = { { workspace = "1", output = "A" }, { workspace = "2", focused = true } } }
local entry = { key = "desktop:a", windows = { card } }
local app = { id = "a", name = "Test" }
assert(not menu.window(card, group, true) and not menu.dock(entry, app, false))
local request
layer.openContextMenu = function(value) request = value; return true end
assert(menu.window(card, group, true) and request.context == card.id)
assert(request.items[2].id == "focus" and request.items[3].id == "move:2" and request.items[5].id == "close")
assert(menu.window(card, group, false) and #request.items == 2 and request.items[2].id == "move:2")
-- Keep connector names until the host explicitly supports colored badges.
local stickers = { A = { text = "DP1", fill = "#2159A5" }, B = { text = "DP2", fill = "#16704C" } }
group.targets[2].output = "A"
group.targets[3] = { workspace = "3", output = "B" }
assert(menu.window(card, group, false, stickers))
assert(not request.items[3].badge and request.items[3].label == "Move to B")
capabilities.supportsContextMenuBadges = true
assert(menu.window(card, group, true, stickers))
assert(request.items[3].badge == stickers.A and request.items[3].id == "move:2")
assert(request.items[4].badge == stickers.B and request.items[4].id == "move:3")
assert(menu.dock(entry, app, true) and request.context == entry.key and request.items[3].id == "unpin")
local focus = request.items[5].id
assert(request.items[7].id == "close" and request.items[7].label == "Close Window")
assert(menu.dock({ key = entry.key, windows = {} }, app, true) and #request.items == 3)
local second = { id = "9", app = "a", title = "Second", location = "B" }
local pair = { key = entry.key, windows = { card, second } }
assert(menu.dock(pair, app, true) and request.items[8].label == "Close All Windows (2)")
-- Oversized requests must fall back without calling the native validator.
layer.openContextMenu = function() error("invalid request reached host") end
card.title = string.rep("x", 513)
assert(not menu.window(card, group, true))
card.title = "Test"
for i = 2, 65 do entry.windows[i] = { id = tostring(i + 10), title = "Other", location = "B" } end
assert(not menu.dock(entry, app, false))

-- Actions resolve the live window membership and cannot invert an already-applied pin change.
local modules = { ["./usage.luau"] = dofile(root .. "usage.luau"), ["./styles.luau"] = {}, ["./context_menu.luau"] = menu }
local env = setmetatable({ require = function(name) return assert(modules[name]) end,
    table = { find = function(list, value) if list[1] == value then return 1 end end } }, { __index = _G })
local dock = assert(loadfile(root .. "dock.luau", "t", env))()
local focused, toggled
local windows = { focus = function(id) focused = id end }
local view = { pins = { app }, allWindows = { group }, byId = { a = app }, profile = { pins = { "a" } },
    controls = {}, interactive = function() return true end, refocus = function() end, render = function() end,
    togglePin = function(value) toggled = value end }
dock.activate(view, windows, focus, entry.key)
assert(focused == "7")
focused, group.cards = nil, { { id = "8", app = "a" } }
dock.activate(view, windows, focus, entry.key)
dock.activate(view, windows, "pin", entry.key)
assert(not focused and not toggled)
dock.activate(view, windows, "unpin", entry.key)
assert(toggled == app)
-- A native close must not target a replacement window, even with the same count.
local closed = {}
windows.closeMembers = function(members)
    for _, member in ipairs(members) do table.insert(closed, member.id) end
end
local single = { key = entry.key, windows = { card } }
view.controls.dockMenuEntry = single
dock.activate(view, windows, "close", entry.key)
assert(#closed == 0)
group.cards = { card }
view.controls.dockMenuEntry = single
dock.activate(view, windows, "close", entry.key)
assert(#closed == 1 and closed[1] == "7" and not view.controls.dockClose)

-- The inline picker uses all outputs, not the current filter. Require confirmation
-- even if a second window is on another output; reject changed membership.
view.openWindows = { { cards = { card } } }
view.allWindows = { { cards = { card } }, { cards = { second, { id = "10", app = "b" } } } }
dock.activate(view, windows, "close", entry.key, pair)
local canceled = assert(dock.confirmation(view, windows))
assert(#closed == 1 and view.controls.dockGroup == entry.key)
canceled.onCancel()
assert(not dock.confirmation(view, windows) and not view.controls.dockGroup)
dock.activate(view, windows, "close", entry.key, pair)
local pending = assert(dock.confirmation(view, windows))
-- Old dialog events cannot confirm or cancel a newer request for the same app.
canceled.onConfirm()
canceled.onCancel()
assert(#closed == 1 and view.controls.dockClose)
view.allWindows[2].cards[1] = { id = "11", app = "a" }
pending.onConfirm()
assert(#closed == 1 and not view.controls.dockClose)
view.allWindows[2].cards[1] = second
view.controls.dockMenuEntry = pair
dock.activate(view, windows, "close", entry.key)
pending = assert(dock.confirmation(view, windows))
view.allWindows = { { cards = { second, card } } }
pending.onConfirm()
pending.onConfirm()
assert(#closed == 3 and closed[2] == "7" and closed[3] == "9")
print("Context menu tests passed")
