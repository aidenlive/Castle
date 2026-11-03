sub init()
    t = UiTokens()
    m.top.visible = false
    UiRect(m.top, "overlay", 0, 0, UiScreenWidth(), UiScreenHeight())
    w = 1100
    h = 660
    x = (UiScreenWidth() - w) \ 2
    y = (UiScreenHeight() - h) \ 2
    UiRect(m.top, "surface", x, y, w, h)
    m.title = UiLabel(m.top, "", "tvTitle", "onSurface", x + 64, y + 56, w - 128)
    m.title.horizAlign = "center"
    sub1 = UiLabel(m.top, "Type this PIN on your phone", "tvBody", "onSurface2", x + 64, y + 140, w - 128)
    sub1.horizAlign = "center"

    ' The PIN font is monospaced by token; system fonts are not, so each digit gets a fixed cell.
    cellW = 170
    cellH = 210
    gap = t.space.gap
    total = 4 * cellW + 3 * gap
    cx = x + (w - total) \ 2
    m.digits = []
    for i = 0 to 3
        UiRect(m.top, "surface3", cx + i * (cellW + gap), y + 210, cellW, cellH)
        d = m.top.createChild("Label")
        d.font = "font:LargeBoldSystemFont"
        d.font.size = t.type.tvPin.size
        d.color = t.color.onSurface
        d.translation = [cx + i * (cellW + gap), y + 210]
        d.width = cellW
        d.height = cellH
        d.horizAlign = "center"
        d.vertAlign = "center"
        m.digits.Push(d)
    end for
    m.countdown = UiLabel(m.top, "", "tvLabel", "onSurface2", x + 64, y + 470, w - 128)
    m.countdown.horizAlign = "center"
    back = UiLabel(m.top, "Press Back to cancel", "tvCaption", "onSurface3", x + 64, y + 560, w - 128)
    back.horizAlign = "center"

    m.timer = m.top.createChild("Timer")
    m.timer.repeat = true
    m.timer.duration = 1
    m.timer.observeField("fire", "onTick")
    m.deadline = 0
end sub

sub onRequest()
    r = m.top.request
    if r = invalid or r.active <> true
        m.timer.control = "stop"
        m.top.visible = false
        return
    end if
    m.title.text = r.senderName + " wants to cast"
    pin = r.pin
    for i = 0 to 3
        m.digits[i].text = Mid(pin, i + 1, 1)
    end for
    m.clock = CreateObject("roTimespan")
    m.durationMs = r.expiresInMs
    updateCountdown()
    m.timer.control = "start"
    m.top.visible = true
end sub

sub onTick()
    updateCountdown()
end sub

sub updateCountdown()
    remaining = m.durationMs - m.clock.TotalMilliseconds()
    if remaining <= 0
        m.timer.control = "stop"
        m.top.visible = false
        m.top.expired = true
        return
    end if
    m.countdown.text = "Expires in " + UiFormatTime(remaining + 999)
end sub
