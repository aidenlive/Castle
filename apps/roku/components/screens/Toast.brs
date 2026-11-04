' One-line notice, top centre, sized to its text; fades in and out.

sub init()
    m.ready = false
    m.top.visible = false
    m.timer = m.top.createChild("Timer")
    m.timer.duration = UiTokens().motion.toast / 1000
    m.timer.observeField("fire", "hide")
    ' Hides the node once the fade-out has run (a timer, not the animation's state,
    ' so a restarted animation can't hide a fresh toast).
    m.goneTimer = m.top.createChild("Timer")
    m.goneTimer.duration = UiTokens().motion.durationSlow / 1000
    m.goneTimer.observeField("fire", "onGone")
    build()
    m.ready = true
end sub

sub onRestyle()
    if m.ready <> true then return
    build()
    if m.top.visible then layout()
end sub

sub build()
    if m.root <> invalid then m.top.removeChild(m.root)
    if m.anim <> invalid then m.top.removeChild(m.anim)
    t = UiTokens()
    look = UiLook()
    m.root = m.top.createChild("Group")
    m.root.id = "toastRoot"
    h = t.space.row
    m.h = h
    if look.id = "gallery"
        m.bg = UiBox(m.root, 10, 0, "inverseSurface", 0, 0, 200, h, 1)
        m.line = invalid
        m.dot = invalid
        m.label = UiLine(m.root, "", "label", "inverseText", 32, 0, 0, "left")
        m.textX = 32
    else
        m.bg = UiBox(m.root, 35, 0, "surface2", 0, 0, 200, h, 0.98)
        m.line = UiBox(m.root, 35, 2, "text", 0, 0, 200, h, 0.12)
        m.dot = UiDot(m.root, "primary", 36, h \ 2, 14)
        m.label = UiLine(m.root, "", "label", "text", 60, 0, 0, "left")
        m.textX = 60
    end if
    m.label.height = h
    m.label.vertAlign = "center"
    ' Fade and a short drop into place.
    m.anim = m.top.createChild("Animation")
    m.anim.duration = t.motion.durationSlow / 1000
    m.anim.easeFunction = "outCubic"
    m.fadeI = m.anim.createChild("FloatFieldInterpolator")
    m.fadeI.key = [0.0, 1.0]
    m.fadeI.fieldToInterp = "toastRoot.opacity"
    m.moveI = m.anim.createChild("Vector2DFieldInterpolator")
    m.moveI.key = [0.0, 1.0]
    m.moveI.fieldToInterp = "toastRoot.translation"
end sub

sub layout()
    UiText(m.label, m.top.text)
    w = m.textX + UiTextWidth(m.label) + 36
    if w > 1200 then w = 1200
    m.label.width = w - m.textX - 36
    m.bg.width = w
    if m.line <> invalid then m.line.width = w
    m.x = (UiScreenWidth() - w) \ 2
    m.y = UiTokens().space.safeY + 30
    m.root.translation = [m.x, m.y]
end sub

sub show()
    if m.ready <> true then return
    layout()
    m.goneTimer.control = "stop"
    m.top.visible = true
    m.fadeI.keyValue = [0.0, 1.0]
    m.moveI.keyValue = [[m.x, m.y - 24], [m.x, m.y]]
    UiPlay(m.anim)
    m.timer.control = "stop"
    m.timer.control = "start"
end sub

sub hide()
    m.fadeI.keyValue = [1.0, 0.0]
    m.moveI.keyValue = [[m.x, m.y], [m.x, m.y - 12]]
    UiPlay(m.anim)
    m.goneTimer.control = "start"
end sub

sub onGone()
    m.top.visible = false
end sub
