' A plain sentence, the item's title and one OK button. OK or Back returns to idle.

sub init()
    m.ready = false
    build()
    m.ready = true
end sub

sub onRestyle()
    if m.ready <> true then return
    build()
end sub

sub build()
    UiClear(m.top)
    t = UiTokens()
    look = UiLook()
    x = look.marginX
    UiRect(m.top, "background", 0, 0, UiScreenWidth(), UiScreenHeight())
    if look.id = "cinema"
        UiImage(m.top, "glow_soft_512.png", "error", 350 - 1030, 830 - 1030, 2060, 2060, 0.16)
    else if look.id = "signal"
        UiImage(m.top, "rings_signal.png", "error", 640, 0, 1280, 1080, 0.45)
    end if
    UiHeader(m.top, "Playback")

    ' Fixed rows, so nothing depends on measuring text: tag (with the item), one-line
    ' headline, a message of at most three lines, the button.
    UiDot(m.top, "error", x + 8, 330 + 14, 16)
    m.tag = UiLine(m.top, "", "meta", "errorText", x + 32, 330, 1400, "left")
    m.tag.height = 28
    m.tag.vertAlign = "center"
    m.headline = UiLine(m.top, "", "title", "text", x, 380, UiScreenWidth() - 2 * x, "left")
    m.headline.height = look.title
    m.headline.vertAlign = "center"
    UiFitLine(m.headline, "This can't play on the TV", ["title", "hero"], UiScreenWidth() - 2 * x)
    msgY = 380 + look.title + 40
    m.message = UiLabel(m.top, "", "lead", "textSecondary", x, msgY, 1200)
    m.message.maxLines = 3
    m.buttonY = msgY + 3 * 48 + 48
    m.button = m.top.createChild("Group")
    bw = 240
    bh = t.space.row
    fillKey = "primary"
    textKey = "onPrimary"
    if look.focus = "invert"
        fillKey = "inverseSurface"
        textKey = "inverseText"
    end if
    UiBox(m.button, 45, 4, "focus", -10, -10, bw + 20, bh + 20, 1)
    UiBox(m.button, 35, 0, fillKey, 0, 0, bw, bh, 1)
    l = UiLine(m.button, "OK", "labelLarge", textKey, 0, 0, bw, "center")
    l.height = bh
    l.vertAlign = "center"
    m.button.translation = [x, m.buttonY]
    UiFooter(m.top, "The phone gets the same reason.", "OK", "Back to the code")
    render()
end sub

sub render()
    if m.message = invalid then return
    e = m.top.error
    msg = ""
    title = ""
    if e <> invalid
        if e.message <> invalid then msg = e.message
        if e.title <> invalid then title = e.title
    end if
    UiText(m.message, msg)
    tag = "Can't play"
    if title <> "" then tag = tag + " · " + title
    UiText(m.tag, UCase(tag))
end sub
