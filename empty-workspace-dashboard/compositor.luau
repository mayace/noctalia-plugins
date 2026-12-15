local name = noctalia.compositor.name()
if name == "umbriel" then return require("./umbriel.luau") end
if name == "niri" then return require("./niri.luau") end
return {}
