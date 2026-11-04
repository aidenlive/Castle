' Title, scrubber and queue position over the video, on a soft bottom scrim.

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
    look = UiLook()
    x = look.marginX
    w = UiScreenWidth() - 2 * x
    top = 680
    s = m.top.createChild("Poster")
    s.uri = "pkg:/images/ui/scrim_bottom.png"
    s.translation = [0, 520]
    s.width = UiScreenWidth()
    s.height = UiScreenHeight() - 520

    ' State: a glass chip with a dot (Cinema), a mono tag in the primary (Signal) or muted (Gallery).
    m.chip = invalid
    if look.id = "cinema"
        m.chip = UiBox(m.top, 16, 0, "text", x, top, 200, 44, 0.14)
        UiDot(m.top, "primary", x + 26, top + 22, 14)
        m.state = UiLine(m.top, "", "label", "text", x + 44, top, 400, "left")
    else
        color = "textMuted"
        if look.id = "signal" then color = "primaryText"
        m.state = UiLine(m.top, "", "meta", color, x, top, 400, "left")
    end if
    m.state.height = 44
    m.state.vertAlign = "center"
    m.position = UiLine(m.top, "", "meta", "textSecondary", x, top, w, "right")
    m.position.height = 44
    m.position.vertAlign = "center"

    m.title = UiLine(m.top, "", "hero", "text", x, top + 60, w, "left")
    m.subtitle = UiLine(m.top, "", "body", "textSecondary", x, top + 148, w, "left")

    barY = top + 216
    m.barX = x
    m.barW = w
    m.headD = 0
    if look.id = "gallery"
        m.track = UiRect(m.top, "borderStrong", x, barY, w, 2)
        m.fill = UiRect(m.top, "primary", x, barY, 0, 2)
        m.head = UiRect(m.top, "text", x, barY - 13, 4, 28)
        m.headW = 4
        m.headY = barY - 13
    else
        m.track = UiRect(m.top, CastleWithAlpha(UiTokens().color.text, 0.24), x, barY - 2, w, 6)
        m.fill = UiRect(m.top, "primary", x, barY - 2, 0, 6)
        headColor = "text"
        if look.id = "signal" then headColor = "primary"
        m.head = UiDot(m.top, headColor, x, barY + 1, 24)
        m.headW = 24
        m.headY = barY + 1 - 12
    end if
    m.elapsed = UiLine(m.top, "", "meta", "textSecondary", x, barY + 28, 400, "left")
    m.remaining = UiLine(m.top, "", "meta", "textSecondary", x + w - 400, barY + 28, 400, "right")
    UiKeyHint(m.top, "Up", "Queue", 940, barY + 24, "right")
    UiKeyHint(m.top, "*", "Subtitles and repeat", 980, barY + 24, "left")
    render()
end sub

sub render()
    if m.title = invalid then return
    v = m.top.view
    ' Assocarray fields start as {}: nothing to show until the player publishes a view.
    if v = invalid or v.state = invalid then return
    labels = { loading: "Loading", buffering: "Buffering", playing: "Playing", paused: "Paused", ended: "Finished", error: "Error", idle: "" }
    state = labels[v.state]
    if state = invalid then state = ""
    if UiLook().id = "cinema"
        UiText(m.state, state)
        m.chip.width = 44 + UiTextWidth(m.state) + 22
        m.chip.visible = state <> ""
    else
        UiText(m.state, UCase(state))
    end if
    UiText(m.title, v.title)
    UiText(m.subtitle, v.subtitle)
    if v.count > 1 and v.index <> invalid
        UiText(m.position, (v.index + 1).ToStr() + " / " + v.count.ToStr())
    else
        UiText(m.position, "")
    end if

    shownMs = v.positionMs
    if m.top.previewMs >= 0 then shownMs = m.top.previewMs
    dur = v.durationMs
    showBar = not v.live and dur <> invalid and dur > 0
    m.track.visible = showBar
    m.fill.visible = showBar
    m.head.visible = showBar
    if v.live
        UiText(m.elapsed, "LIVE")
        UiText(m.remaining, "")
    else if showBar
        frac = shownMs / dur
        if frac > 1 then frac = 1
        if frac < 0 then frac = 0
        fw = Int(m.barW * frac)
        m.fill.width = fw
        m.head.translation = [m.barX + fw - m.headW \ 2, m.headY]
        UiText(m.elapsed, UiFormatTime(shownMs))
        UiText(m.remaining, "-" + UiFormatTime(dur - shownMs))
    else
        UiText(m.elapsed, UiFormatTime(shownMs))
        UiText(m.remaining, "")
    end if
end sub
