local compositor = require("./compositor.luau")
if not compositor.subscribe then return end

-- Serve Desktop listings only when a layer requests one.
require("./desktop.luau").serve()

local usage = require("./usage.luau")
local workspaces, windows, layers
local shown
local identities = {}
local live
local tracking = noctalia.getConfig("track_usage")

-- Only the service owns the file. Layers send requests via plugin state.
local dir = noctalia.pluginDataDir()
local path = dir and dir .. "/profile.json"
local raw = path and noctalia.readFile(path)
local profile = usage.restore(raw and noctalia.json.decode(raw))
noctalia.state.set("profile", profile)

-- Publish the profile and report whether it was written to disk.
local function save()
    local data = noctalia.json.encode(profile)
    local saved = path and data and noctalia.writeFile(path, data)
    noctalia.state.set("profile", profile)
    if not saved then
        noctalia.notifyError("Application dashboard", "Could not save dashboard profile")
    end
    return saved
end

noctalia.state.watch("setMaximized", function(maximized)
    if type(maximized) ~= "boolean" then return end
    profile.maximized = maximized
    save()
end)

noctalia.state.watch("setAppSort", function(mode)
    if not usage.validAppSort(mode) or mode == profile.appSort then return end
    profile.appSort = mode
    save()
end)

noctalia.state.watch("setWindowSort", function(chain)
    if chain == profile.windowSort or not usage.windowSortLevels(chain) then return end
    profile.windowSort = chain
    save()
end)

noctalia.state.watch("setOverviewWindowSort", function(chain)
    if chain == profile.overviewWindowSort or not usage.validOverviewSort(chain) then return end
    profile.overviewWindowSort = chain
    save()
end)

-- Recheck connectors at drop time. Reset only the display order, not the sort chain.
noctalia.state.watch("moveOverviewOutput", function(request)
    if type(request) ~= "table" then return end
    if request.reset then
        if not profile.overviewOutputOrder then return end
        profile.overviewOutputOrder = nil
    elseif not workspaces or not usage.moveOverviewOutput(profile, usage.moveTargets(workspaces, true),
            request.source, request.anchor, request.side) then
        return
    end
    save()
end)

noctalia.state.watch("setOverviewIconsOnly", function(enabled)
    if type(enabled) ~= "boolean" then return end
    profile.overviewIconsOnly = enabled
    save()
end)

noctalia.state.watch("setAppIconsOnly", function(enabled)
    if type(enabled) ~= "boolean" then return end
    profile.appIconsOnly = enabled
    save()
end)

noctalia.state.watch("setPinIconsOnly", function(enabled)
    if type(enabled) ~= "boolean" then return end
    profile.pinIconsOnly = enabled
    save()
end)

-- Resolve both IDs against the latest profile in case pins changed during the drag.
noctalia.state.watch("movePin", function(request)
    if type(request) == "table" and usage.movePin(profile.pins, request.source, request.anchor, request.side) then
        save()
    end
end)

noctalia.state.watch("togglePin", function(id)
    local index = table.find(profile.pins, id)
    if index then
        table.remove(profile.pins, index)
    else
        table.insert(profile.pins, id)
    end
    save()
end)

-- Settings are persistent and read-only. Never replay a saved RESET on startup.
local resetRequested = noctalia.getConfig("reset_statistics") == "RESET"

-- Act only when the confirmation changes, not on unrelated settings edits.
local function checkStatisticsReset()
    local requested = noctalia.getConfig("reset_statistics") == "RESET"
    if requested == resetRequested then return end
    resetRequested = requested
    if not requested then return end
    profile.stats = {}
    if save() then
        noctalia.notify("Application dashboard", "Statistics cleared. You can now empty the Reset statistics field.")
    end
end

local function observeWindows()
    if not tracking or not windows then return end
    local changed
    live, changed = usage.observe(live, windows, identities, profile.stats, noctalia.nowMs())
    if changed then save() end
end

local function layoutDefault()
    local layout = noctalia.getConfig("window_layout")
    if layout == "auto" then return noctalia.getConfig("group_windows") and "workspace" or "flat" end
    return layout
end

-- Changing a configured default clears the corresponding in-panel override.
local function preferenceDefaults()
    return {
        window_layout = layoutDefault(), window_style = noctalia.getConfig("window_style"),
        dashboard_style = noctalia.getConfig("dashboard_style"),
        overview_navigation = noctalia.getConfig("overview_navigation") or "capsules",
    }
end

local function syncDefaults()
    local changed = false
    for key, default in pairs(preferenceDefaults()) do
        if profile[key] and profile[key].base ~= default then
            profile[key] = nil
            changed = true
        end
    end
    if profile.globalGrouping == noctalia.getConfig("group_applications") then
        profile.globalGrouping = nil
        changed = true
    end
    if changed then save() end
end
syncDefaults()

local movesEnabled = compositor.checkMoves == nil
local swapScope = nil
local firstSeen, sequence = {}, 0

-- Track complete snapshots even while Overview is hidden. Dropped IDs lose their rank.
local function trackWindowOrder()
    local current = {}
    for _, window in ipairs(windows) do
        local rank = firstSeen[window.id]
        if not rank then
            sequence = sequence + 1
            rank = sequence
        end
        current[window.id] = rank
    end
    firstSeen = current
end

-- Share the current window groups and available Flat view destinations.
-- Overview and Dashboard's flat view can move individual windows. The dock stays focus-only.
local function publishWindows()
    local enabled = noctalia.getConfig("show_windows") and profile.layout ~= "compact"
    local cards = enabled and windows and workspaces
        and usage.windowCards(windows, workspaces, identities) or {}
    local layout = profile.layout == "dashboard" and usage.preference(profile, "window_layout", layoutDefault()) or "flat"
    local groups = usage.windowGroups(cards, layout)
    -- Filters work even without move support and include empty drop destinations.
    if profile.layout == "overview" and groups[1] then
        for _, card in ipairs(cards) do card.firstSeen = firstSeen[card.id] end
        groups[1].spaces = usage.moveTargets(workspaces, true)
        groups[1].swaps = swapScope
    end
    if (profile.layout == "dashboard" or profile.layout == "overview") and layout == "flat" and groups[1] and movesEnabled then
        groups[1].targets = usage.moveTargets(workspaces)
    end
    noctalia.state.set("openWindows", groups)
end

-- Keep focus-only behavior until optional move support is confirmed.
if compositor.checkMoves then
    compositor.checkMoves(function()
        movesEnabled = true
        publishWindows()
        if compositor.checkSwaps then
            compositor.checkSwaps(function(across)
                swapScope = across and "across" or "same"
                publishWindows()
            end)
        end
    end)
end

noctalia.state.watch("overviewPreference", function(request)
    local key, value = request.key, request.value
    if key == "grouping" then
        local default = noctalia.getConfig("group_applications")
        if not usage.setGrouping(profile, default, request.scope, request.scopeId, value) then return end
    else
        local default = preferenceDefaults()[key]
        if not usage.setPreference(profile, key, value, default) then return end
        if key == "window_layout" then publishWindows() end
    end
    save()
end)

noctalia.state.watch("setLayout", function(layout)
    if not usage.validLayout(layout) then return end
    profile.layout = layout
    publishWindows()
    save()
end)

-- Report discovery failure to every dashboard sharing the service catalog.
local function catalogError(reason)
    noctalia.log("Application catalog failed: " .. reason)
    noctalia.state.set("catalog", { failed = true })
end

local started = noctalia.runAsync({ "/usr/bin/python3", noctalia.pluginDir() .. "/apps.py", "list" }, function(result)
    if result.exitCode ~= 0 or result.timedOut or result.stdoutTruncated then
        catalogError(result.stderr ~= "" and result.stderr or "incomplete helper output")
        return
    end
    local apps, err = noctalia.json.decode(result.stdout)
    if type(apps) ~= "table" then
        catalogError(err or "invalid catalog")
        return
    end
    identities = usage.identities(apps)
    publishWindows()
    observeWindows() -- Resolve new windows that arrived while the catalog loaded.
    noctalia.state.set("catalog", { apps = apps })
end)
if not started then catalogError("could not start apps.py") end

local targets = require("./visibility.luau")
local passiveOutputs = {}
local persistentViews

-- Ignore snapshots that leave the same empty workspaces on screen.
local function sameOutputs(previous, outputs)
    for name, id in pairs(outputs) do
        if previous[name] ~= id then return false end
    end
    for name in pairs(previous) do
        if not outputs[name] then return false end
    end
    return true
end

-- The fallback uses a separate click-through layer on unfocused monitors.
local function updatePassive(outputs)
    if sameOutputs(passiveOutputs, outputs) then return end
    noctalia.state.set("passiveOutputs", outputs)
    if not next(outputs) then
        noctalia.layer.hide("passive")
    elseif not next(passiveOutputs) then
        noctalia.layer.show("passive")
    end
    passiveOutputs = outputs
end

-- The service outlives the layer, so it can discard late captures after a hide.
local previewHelper = noctalia.pluginDir() .. "/previews.py"
local wanted, currentBatch, capturing
local function clearBatch(batch)
    if batch then
        noctalia.runAsync({ "/usr/bin/python3", previewHelper, "clear", batch }, function() end)
    end
end

local function captureWanted()
    if capturing or not wanted then return end
    local request = wanted
    capturing = true
    local size = noctalia.getConfig("hover_previews") and noctalia.getConfig("hover_preview_size") or "small"
    local started = noctalia.runAsync({ "/usr/bin/python3", previewHelper, "capture", size, table.unpack(request) }, function(result)
        capturing = false
        local data = result.exitCode == 0 and result.stdout ~= "" and noctalia.json.decode(result.stdout) or {}
        if request ~= wanted then
            clearBatch(data.batch)
            captureWanted()
        elseif data.batch then
            currentBatch = data.batch
            noctalia.state.set("previewPaths", data.paths)
        end
    end)
    if not started then capturing = false end
end

-- Reject requests queued by an instance that has just lost focus.
local function setPreviews(request)
    if request and (not shown or request.output ~= shown.output) then return end
    wanted = nil
    if currentBatch then
        noctalia.state.set("previewPaths", {})
        clearBatch(currentBatch)
        currentBatch = nil
    end
    if not shown or not request or not request.ids or #request.ids == 0 then return end
    local style = usage.preference(profile, "window_style", noctalia.getConfig("window_style"))
    if style ~= "preview" and not (noctalia.getConfig("hover_previews") and #request.ids == 1) then return end
    wanted = request.ids
    captureWanted()
end
noctalia.state.watch("previewRequest", setPreviews)

-- Promote the already mapped dashboard only after Umbriel confirms its focus rule.
local function keepAlive(active, outputs)
    local connector = active and active.output or ""
    if active then outputs[connector] = active.id end
    local previous = persistentViews
    if previous and previous.active == connector and sameOutputs(previous.workspaces, outputs) then return end
    if shown and (not active or shown.output ~= connector or shown.id ~= active.id) then
        setPreviews(nil)
    end
    shown = active
    persistentViews = { active = connector, workspaces = outputs }
    noctalia.state.set("persistentViews", persistentViews)
    if not previous then
        updatePassive({})
        noctalia.layer.configure("dashboard", { output = "all", interactiveOutput = connector })
    elseif previous.active ~= connector then
        noctalia.layer.configure("dashboard", { interactiveOutput = connector })
    end
end

-- Fall back to the single interactive instance when the rule or eligible views disappear.
local function stopPersistent()
    if not persistentViews then return end
    setPreviews(nil)
    noctalia.layer.hide("dashboard")
    noctalia.layer.configure("dashboard", { output = "focused", interactiveOutput = "all" })
    persistentViews, shown = nil, nil
    noctalia.state.set("persistentViews", {})
end

-- Reconcile workspace eligibility independently from the layer's input owner.
local function reconcile()
    local mode = noctalia.getConfig("visibility")
    local nextWorkspace, outputs = targets(workspaces, windows, layers, mode)
    if mode ~= "focused" and (persistentViews or shown) and (nextWorkspace or next(outputs))
        and noctalia.layer.supportsInteractiveOutput and compositor.canKeepAlive and compositor.canKeepAlive(layers) then
        return keepAlive(nextWorkspace, outputs)
    end
    stopPersistent()
    updatePassive(outputs)
    if shown and nextWorkspace and shown.id == nextWorkspace.id
        and shown.output == nextWorkspace.output then return end

    -- Recreate the input on workspace changes, not on unrelated snapshots.
    if shown then
        setPreviews(nil)
        noctalia.layer.hide("dashboard")
    end
    shown = nextWorkspace
    if shown then
        noctalia.layer.configure("dashboard", { output = shown.output })
        noctalia.layer.show("dashboard")
    end
end

local refreshVisibility
-- Reset visibility state when Noctalia replaces the layer definitions.
function onConfigChanged()
    checkStatisticsReset()
    syncDefaults()
    local enabled = noctalia.getConfig("track_usage")
    if enabled ~= tracking then
        tracking, live = enabled, nil
        observeWindows()
    end
    publishWindows()
    -- Noctalia replaces the layer definition on settings changes, but keeps this service.
    setPreviews(nil)
    stopPersistent()
    shown, passiveOutputs = nil, {}
    if refreshVisibility then refreshVisibility() end
    reconcile()
end

-- Niri also needs periodic layer checks; Umbriel is fully event-driven.
update, refreshVisibility = compositor.subscribe(function(state, event)
    if event == "outputs" or event == "reset" then noctalia.state.set("areas", state.areas) end
    if event == "outputs" then return end
    if event == "reset" then live = nil end
    local firstWindows = not windows and state.windows
    workspaces, windows, layers = state.workspaces, state.windows, state.layers
    if event == "windows" or firstWindows then
        if windows then trackWindowOrder() end
        observeWindows()
    end
    if event ~= "layers" then publishWindows() end
    reconcile()
end)
