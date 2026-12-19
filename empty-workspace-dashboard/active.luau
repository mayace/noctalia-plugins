local dashboard = require("./dashboard.luau")
onFrameTick = dashboard.onFrameTick
onConfigChanged = dashboard.onConfigChanged
onKey = dashboard.onKey
onPinHover = dashboard.onPinHover
onWindowHover = dashboard.onWindowHover
onWindowMenuAction = dashboard.onWindowMenuAction
onDockMenuAction = dashboard.onDockMenuAction
onWindowDragStart = dashboard.onWindowDragStart
onWindowDragEnd = dashboard.onWindowDragEnd
dashboard.start(false)
