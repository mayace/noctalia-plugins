local dashboard = require("./dashboard.luau")
onFrameTick = dashboard.onFrameTick
onConfigChanged = dashboard.onConfigChanged
onKey = dashboard.onKey
onPinHover = dashboard.onPinHover
onWindowHover = dashboard.onWindowHover
dashboard.start(false)
