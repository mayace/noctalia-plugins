-- This surface draws above windows, but never takes pointer or keyboard input.
local function render(position)
    if not position or not position.current or position.output ~= layer.outputName() then
        layer.render(ui.spacer({ flexGrow = 1 }))
        return
    end
    layer.render(ui.row({ width = 80, height = 24, align = "center", justify = "center",
        fill = "surface/0.95", radius = 12 }, {
        ui.label({ text = string.format("%d / %d", position.current, position.count),
            fontSize = 13, color = "on_surface" }),
    }))
end

noctalia.state.watch("position", render)
render(noctalia.state.get("position"))
