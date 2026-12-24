-- Run from the repository root: lua empty-workspace-dashboard/tests/desktop.lua
local watchers, commands = {}, {}
local api = {
    pluginDir = function() return '/plugin' end,
    nowMs = function() return #commands end,
    fuzzyScore = function(query, name) return name:find(query, 1, true) end,
    tr = function(key) return key end,
    state = {
        watch = function(key, callback) watchers[key] = callback end,
        set = function(key, value) watchers[key](value) end,
    },
    json = { decode = function(value) return value end },
    runAsync = function(argv, callback)
        table.insert(commands, { argv = argv, finish = callback })
        return true
    end,
}
local env = setmetatable({ noctalia = api }, { __index = _G })
local desktop = assert(loadfile('empty-workspace-dashboard/desktop.luau', 't', env))()
desktop.serve()
local model = desktop.new(function() end)
model.update(false)
assert(#commands == 0)
model.update(true, '')
model.update(true, 'a')
assert(#commands == 1)
model.update(false)
model.update(true, '')
assert(#commands == 2)
local a = { name = 'alpha', uri = 'a', folder = false, type = 'text', size = 2, modified = 4 }
local b = { name = 'beta', uri = 'b', folder = false, type = 'image', size = 8, modified = 1 }
local z = { name = 'z', uri = 'z', folder = true }
commands[2].finish({ exitCode = 0, stdout = { items = { b, z, a } } })
commands[1].finish({ exitCode = 1 })
assert(not model.status and model.uri == 'z' and model.matches[2] == a)
model.move(1)
model.sort('size')
assert(model.uri == 'a' and model.index == 3 and model.matches[1] == z)
model.sort('modified')
assert(model.index == 2)
model.sort('type')
assert(model.index == 3)
model.update(true, 'nothing')
model.submit()
assert(not model.uri and #commands == 2)
model.update(true, 'beta')
model.submit()
assert(#commands == 3 and commands[3].argv[3] == 'open' and commands[3].argv[4] == 'b')
commands[3].finish({ exitCode = 1 })
assert(model.failure == 'desktop.openFailed')
model.open()
assert(#commands[4].argv == 3)
print('Desktop tests passed')
