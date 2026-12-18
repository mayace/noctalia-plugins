-- Run from the repository root: lua workspace-navigator/tests/service.lua
local update, model, output, passive, visible
local publications, showHandle = 0, true
local env = setmetatable({
    require = function(path) return dofile("workspace-navigator/" .. path) end,
    noctalia = {
        getConfig = function(key) assert(key == "show_handle"); return showHandle end,
        compositor = {
            name = function() return "umbriel" end,
            subscribe = function(_, callback) update = callback end,
        },
        state = { set = function(_, value) model, publications = value, publications + 1 end },
        layer = {
            configure = function(_, props)
                if props.output then output = props.output end
                if props.clickThrough ~= nil then passive = props.clickThrough end
            end,
            show = function() visible = true end,
            hide = function(id) if id == "navigator" then visible = false end end,
        },
    },
}, { __index = _G })
assert(loadfile("workspace-navigator/service.luau", "t", env))()
local function snapshots(connector)
    update("workspaces", { { id = "w", focused = true, active = true, output = connector, layout = "deck" } })
    update("windows", { { workspace = "w", output = connector, focused = true, column = 1, column_count = 2 } })
end
snapshots("DP-1")
assert(not visible)
update("overview", { open = false })
assert(visible and model.current == 2 and output == "DP-1")
snapshots("DP-1")
assert(publications == 1)
-- Late app identity changes must reach the hover layer without a focus or geometry change.
local window = { id = "2", workspace = "w", output = "DP-1", focused = true, column = 1, column_count = 2 }
window.app_id = "foot"
update("windows", { window })
assert(publications == 2 and model.apps[2] == "foot")
window.x = 100
update("windows", { window })
assert(publications == 2)
visible = false
env.onConfigChanged()
assert(visible and output == "DP-1" and model.apps[2] == "foot")
update("overview", { open = true })
assert(visible and passive and not model.current)
update("overview", { open = false })
assert(visible and not passive and model.current == 2)
update("reset")
assert(not visible and not model.current)
update("overview", { open = false })
assert(not visible)
snapshots("DP-2")
assert(visible and output == "DP-2")
showHandle = false
env.onConfigChanged()
assert(not visible and model.current == 2)
update("overview", { open = true })
assert(not visible and not model.current)
update("overview", { open = false })
snapshots("DP-1")
assert(not visible and model.output == "DP-1" and model.current == 2)
showHandle = true
env.onConfigChanged()
assert(visible and output == "DP-1")
update("windows", {})
assert(not visible)
print("service: ok")
