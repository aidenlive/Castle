sub init()
    t = UiTokens()
    m.top.visible = false
    w = 640
    x = UiScreenWidth() - t.space.safeX - w
    y = t.space.safeY
    UiRect(m.top, "inverseSurface", x, y, w, t.space.row + 16)
    m.label = UiLabel(m.top, "", "tvLabel", "onInverseSurface", x + 32, y, 0)
    m.label.width = w - 64
    m.label.height = t.space.row + 16
    m.label.vertAlign = "center"
    m.timer = m.top.createChild("Timer")
    m.timer.duration = t.motion.toast / 1000
    m.timer.observeField("fire", "hide")
end sub

sub show()
    m.label.text = m.top.text
    m.top.visible = true
    m.timer.control = "stop"
    m.timer.control = "start"
end sub

sub hide()
    m.top.visible = false
end sub
