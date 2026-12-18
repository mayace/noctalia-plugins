local styles = {}

-- Compare names, not table identity, when layouts receive a style from another module.
local glass = {
    name = "glass",
    toolbar = "surface/0.35", card = "surface/0.18", border = "on_surface/0.10",
    segment = "surface/0.30", keyFill = "on_surface/0.09", keyBorder = "on_surface/0.14",
}
local outline = {
    name = "outline",
    toolbar = "surface/0", border = "on_surface/0.42", segment = "surface/0",
    keyFill = "surface/0", keyBorder = "on_surface/0.35",
}

local minimal = {
    name = "minimal",
    toolbar = "surface/0", border = "surface/0", segment = "surface/0",
    keyFill = "surface/0", keyBorder = "surface/0", rule = "on_surface/0.28",
}
local terminal = {
    name = "terminal",
    toolbar = "surface/0", border = "primary/0.85", segment = "surface/0",
    keyFill = "surface/0", keyBorder = "primary/0.65", radius = 0,
}

styles.names = { "Glass", "Outline", "Minimal", "Terminal" }
local byName = { glass = glass, outline = outline, minimal = minimal, terminal = terminal }

function styles.get(name)
    return byName[name] or glass
end

-- Format headings for the active visual style.
function styles.title(style, text)
    if style.name == "terminal" then return "[ " .. string.upper(text) .. " ]" end
    return text
end

-- Draw the top edge in pieces so the wallpaper shows through behind the title.
function styles.rule(style)
    if style.name ~= "glass" then
        return ui.box({ height = 1, flexGrow = 1, fill = style.rule or style.border })
    end
    return ui.spacer({ flexGrow = 1 })
end

-- Choose a filled section or a frame interrupted by its heading.
function styles.card(style, key, title, body, padding, width, grow)
    if style.name == "glass" or style.name == "minimal" then
        return ui.column({
            key = key, width = width, flexGrow = grow, paddingH = padding, paddingV = 4, gap = 4,
            radius = 12, fill = style.card, border = style.border, borderWidth = 1,
        }, {
            ui.column({ fill = style.toolbar, radius = 8, paddingH = 6, minHeight = 26, justify = "center" }, { title }),
            body,
        })
    end

    local function rail(grow)
        return ui.box({ width = 1, flexGrow = grow, fill = style.border })
    end
    -- Equal halves keep each corner aligned with the rule for any button height.
    local function corner(side)
        return ui.column({ width = padding, align = side }, {
            ui.spacer({ flexGrow = 1 }),
            ui.box({ width = padding, height = 1, fill = style.border }),
            rail(1),
        })
    end
    return ui.column({ key = key, width = width, flexGrow = grow }, {
        ui.row({ align = "stretch", minHeight = 26, gap = 6 }, {
            corner("start"), ui.column({ flexGrow = 1, justify = "center" }, { title }), corner("end"),
        }),
        ui.row({ flexGrow = 1, align = "stretch", gap = padding - 1 }, {
            rail(), ui.column({ flexGrow = 1, paddingV = 5 }, { body }), rail(),
        }),
        ui.box({ height = 1, fill = style.border }),
    })
end

-- Keep application and window section labels consistent across styles.
function styles.heading(style, title)
    return ui.label({ text = styles.title(style, title), color = "primary", fontSize = 13 })
end

function styles.noMatches()
    return ui.label({ text = "No matches", color = "on_surface_variant", fontSize = 13 })
end

-- Overlay the count inside the square icon footprint, scaling down for Dashboard cards.
function styles.countedIcon(image, size, count)
    if count < 2 then return image end
    local height, padding, font = 16, 5, 11
    if size <= 20 then
        height, padding, font = 12, 2, 9
    elseif size <= 28 then
        height, padding, font = 14, 3, 10
    end
    return ui.column({ width = size, height = size, gap = -height, align = "end" }, {
        ui.row({ width = size, height = size, align = "center", justify = "center" }, { image }),
        ui.row({ height = height, paddingH = padding, radius = height / 2, fill = "primary", align = "center" }, {
            ui.label({ text = tostring(count), color = "on_primary", fontSize = font }),
        }),
    })
end

return styles
