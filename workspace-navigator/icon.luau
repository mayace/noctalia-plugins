-- Bound the per-entry cache: the bar can outlive many applications.
local paths, count = {}, 0

-- Client app IDs are names, never arbitrary file paths.
return function(id, size, color)
    id = id or ""
    if paths[id] == nil then
        if count >= 64 then paths, count = {}, 0 end
        paths[id] = id ~= "" and not id:find("/", 1, true) and noctalia.appIconPath(id, 24) or false
        count = count + 1
    end
    local path = paths[id]
    if path then return ui.image({ path = path, width = size, height = size, fit = "contain" }) end
    return ui.glyph({ name = "apps", size = size - 2, color = color })
end
