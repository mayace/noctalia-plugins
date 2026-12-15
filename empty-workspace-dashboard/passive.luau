local dashboard = require("./dashboard.luau")
onFrameTick = dashboard.onFrameTick
onConfigChanged = dashboard.onConfigChanged
dashboard.start(true)
