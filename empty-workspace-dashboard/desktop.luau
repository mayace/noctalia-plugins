-- Shared Desktop data and per-layer selection. No dashboard or UI dependencies.
local desktop = {}

local function command(action)
    return { "/usr/bin/python3", noctalia.pluginDir() .. "/desktop.py", action }
end

-- Register once in the plugin service. Only the newest request may publish.
function desktop.serve()
    local generation = 0
    noctalia.state.watch("desktopRequest", function()
        generation = generation + 1
        local request = generation
        local function finish(result)
            if request ~= generation then return end
            local data
            if result and result.exitCode == 0 and not result.timedOut and not result.stdoutTruncated then
                data = noctalia.json.decode(result.stdout)
            end
            if type(data) ~= "table" or (not data.error and type(data.items) ~= "table") then
                data = { error = "unreadable" }
            end
            noctalia.state.set("desktopListing", data)
        end
        if not noctalia.runAsync(command("list"), finish) then finish(nil) end
    end)
end

-- Keep folders first for every order, with a stable fallback for equal names.
local function before(a, b, order)
    if a.folder ~= b.folder then return a.folder end
    if order == "size" or order == "modified" then
        if a[order] ~= b[order] then return a[order] > b[order] end
    elseif order == "type" and a.type ~= b.type then
        return a.type < b.type
    end
    local left, right = string.lower(a.name), string.lower(b.name)
    if left ~= right then return left < right end
    return a.uri < b.uri
end

-- Create one instance per layer. Redraw only while this view is mounted.
function desktop.new(redraw)
    local model = { order = "name", matches = {}, index = 1, limit = 48 }
    local listing, active, opening
    local function filter()
        local matches = {}
        for _, item in ipairs(listing and listing.items or {}) do
            if model.query == "" or noctalia.fuzzyScore(model.query, item.name) then
                table.insert(matches, item)
            end
        end
        table.sort(matches, function(a, b) return before(a, b, model.order) end)
        model.matches, model.index = matches, 1
        for index, item in ipairs(matches) do
            if item.uri == model.uri then model.index = index break end
        end
        if listing and listing.items then
            local item = matches[model.index]
            model.uri = item and item.uri
        end
        model.limit = math.max(48, model.index)
    end

    noctalia.state.watch("desktopListing", function(value)
        if not active then return end
        listing = value
        model.status = value.error
        filter()
        redraw()
    end)

    -- Call on visibility or query changes; rerenders never spawn more helpers.
    function model.update(visible, query)
        if not visible then
            if not active then return end
            active, listing, model.failure = false, nil, nil
            model.matches = {}
        elseif not active then
            active, model.query, model.status = true, query, "loading"
            noctalia.state.set("desktopRequest", noctalia.nowMs())
        elseif query ~= model.query then
            model.query, model.uri, model.failure = query, nil, nil
            filter()
        end
    end

    function model.sort(order)
        model.order = order
        filter()
        redraw()
    end

    function model.move(delta)
        if #model.matches == 0 then return end
        model.index = math.max(1, math.min(#model.matches, model.index + delta))
        model.uri = model.matches[model.index].uri
        model.limit = math.max(model.limit, model.index)
    end

    -- Omit the index to open the Desktop folder itself.
    function model.open(index)
        if opening or not active or model.status then return end
        local argv = command("open")
        if index then
            local item = model.matches[index]
            if not item then return end
            table.insert(argv, item.uri)
            model.index, model.uri = index, item.uri
        end
        opening, model.failure = true, nil
        local function finish(result)
            opening = false
            if active and (not result or result.exitCode ~= 0 or result.timedOut) then
                model.failure = noctalia.tr("desktop.openFailed")
                redraw()
            end
        end
        if not noctalia.runAsync(argv, finish) then finish(nil) end
        redraw()
    end

    function model.submit()
        model.open(model.index)
    end

    function model.scrolled(offset, maximum)
        if model.limit < #model.matches and tonumber(maximum) - tonumber(offset) < 60 then
            model.limit = model.limit + 24
            redraw()
        end
    end
    return model
end

return desktop
