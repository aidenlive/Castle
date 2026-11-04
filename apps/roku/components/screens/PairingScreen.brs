' Full-screen PIN: the phone's name, four digits in cells, a draining countdown, Back
' to cancel. Drawn over idle or playback, styled by the active look.

sub init()
    m.ready = false
    m.top.visible = false
    m.timer = m.top.createChild("Timer")
    m.timer.repeat = true
    m.timer.duration = 1
    m.timer.observeField("fire", "onTick")
    m.clock = invalid
    m.durationMs = 0
    build()
    m.ready = true
end sub

sub onRestyle()
    if m.ready <> true then return
    build()
    if m.top.visible then showRequest(false)
end sub

sub build()
    if m.root <> invalid then m.top.removeChild(m.root)
    if m.fade <> invalid then m.top.removeChild(m.fade)
    if m.drain <> invalid
        m.drain.control = "stop"
        m.top.removeChild(m.drain)
    end if
    t = UiTokens()
    look = UiLook()
    m.root = m.top.createChild("Group")
    m.root.id = "pairRoot"
    r = m.root
    UiRect(r, CastleWithAlpha(t.color.background, 0.94), 0, 0, UiScreenWidth(), UiScreenHeight())
    if look.id = "cinema"
        UiImage(r, "glow_soft_512.png", "primary", 960 - 800, 560 - 800, 1600, 1600, 0.22)
    else if look.id = "signal"
        UiImage(r, "wave_512.png", "primary", 960 - 640, 560 - 640, 1280, 1280, 0.22)
        UiImage(r, "glow_wide_256.png", "primary", 960 - 600, 560 - 600, 1200, 1200, 0.16)
    end if
    UiHeader(r, "Pairing")

    w = UiScreenWidth()
    m.title = UiLine(r, "", "hero", "text", 144, 236, w - 288, "center")
    UiLine(r, "Type this PIN on your phone", "lead", "textSecondary", 144, 324, w - 288, "center")

    cellW = 216
    cellH = 272
    gap = t.space.gap
    total = 4 * cellW + 3 * gap
    x0 = (w - total) \ 2
    y0 = 412
    role = "pin"
    if look.pinMono then role = "pinMono"
    m.digits = []
    for i = 0 to 3
        cx = x0 + i * (cellW + gap)
        if look.id = "cinema"
            UiBox(r, 32, 0, "text", cx, y0, cellW, cellH, 0.07)
            UiBox(r, 32, 2, "text", cx, y0, cellW, cellH, 0.14)
        else if look.id = "signal"
            UiBox(r, 45, 0, "primarySoft", cx, y0, cellW, cellH, 0.6)
            UiBox(r, 45, 2, "primary", cx, y0, cellW, cellH, 0.8)
        else
            UiBox(r, 16, 2, "borderStrong", cx, y0, cellW, cellH, 1)
            n = UiLine(r, "0" + (i + 1).ToStr(), "meta", "textMuted", cx + 20, y0 + 16, 60, "left")
            n.height = 30
        end if
        d = UiLine(r, "", role, "text", cx, y0, cellW, "center")
        d.height = cellH
        d.vertAlign = "center"
        m.digits.Push(d)
    end for

    barY = y0 + cellH + 64
    UiRect(r, "surface3", x0, barY, total, 6)
    m.fill = UiRect(r, "primary", x0, barY, total, 6)
    m.fill.id = "pairFill"
    m.barW = total
    m.countdown = UiLine(r, "", "label", "textSecondary", x0, barY + 28, 600, "left")
    m.countdown.height = 40
    m.countdown.vertAlign = "center"
    UiKeyHint(r, "Back", "Cancel", x0 + total, barY + 28, "right")

    m.fade = UiFadeAnimation(m.top, "pairRoot", t.motion.durationNormal / 1000)
    m.drain = m.top.createChild("Animation")
    m.drain.easeFunction = "linear"
    m.drainI = m.drain.createChild("FloatFieldInterpolator")
    m.drainI.key = [0.0, 1.0]
    m.drainI.fieldToInterp = "pairFill.width"
    m.drain.duration = 1
end sub

sub onRequest()
    if m.ready <> true then return
    r = m.top.request
    if r = invalid or r.active <> true
        m.timer.control = "stop"
        m.drain.control = "stop"
        m.top.visible = false
        return
    end if
    m.clock = CreateObject("roTimespan")
    m.durationMs = r.expiresInMs
    showRequest(true)
end sub

sub showRequest(fadeIn as boolean)
    r = m.top.request
    if r = invalid or m.clock = invalid then return
    name = r.senderName
    if name = invalid or name = "" then name = "A phone"
    UiFitLine(m.title, name + " wants to cast", ["hero", "heading"], UiScreenWidth() - 288)
    pin = r.pin
    if pin = invalid then pin = ""
    for i = 0 to 3
        UiText(m.digits[i], Mid(pin, i + 1, 1))
    end for
    m.timer.control = "start"
    if not updateCountdown() then return
    remaining = m.durationMs - m.clock.TotalMilliseconds()
    frac = remaining / m.durationMs
    m.drainI.keyValue = [m.barW * frac, 0.0]
    m.drain.duration = remaining / 1000
    UiPlay(m.drain)
    m.top.visible = true
    if fadeIn then UiPlay(m.fade)
end sub

sub onTick()
    updateCountdown()
end sub

function updateCountdown() as boolean
    if m.clock = invalid then return false
    remaining = m.durationMs - m.clock.TotalMilliseconds()
    if remaining <= 0
        m.timer.control = "stop"
        m.drain.control = "stop"
        m.top.visible = false
        m.top.expired = true
        return false
    end if
    UiText(m.countdown, "Expires in " + UiFormatTime(remaining + 999))
    return true
end function
