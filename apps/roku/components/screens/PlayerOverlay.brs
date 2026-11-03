sub init()
    t = UiTokens()
    x = t.space.safeX
    w = UiScreenWidth() - 2 * x
    top = 760
    UiRect(m.top, "overlay", 0, top, UiScreenWidth(), UiScreenHeight() - top)
    m.state = UiLabel(m.top, "", "tvLabel", "primary", x, top + 32, 0)
    m.position = UiLabel(m.top, "", "tvLabel", "onSurface2", x, top + 32, w)
    m.position.horizAlign = "right"
    m.title = UiLabel(m.top, "", "tvHeading", "onSurface", x, top + 72, 0)
    m.title.width = w
    m.title.wrap = false
    m.subtitle = UiLabel(m.top, "", "tvBody", "onSurface2", x, top + 124, 0)
    m.subtitle.width = w
    m.subtitle.wrap = false
    barY = top + 190
    m.barX = x
    m.barW = w
    m.track = UiRect(m.top, "outlineStrong", x, barY, w, 8)
    m.fill = UiRect(m.top, "primary", x, barY, 0, 8)
    m.head = UiRect(m.top, "focus", x, barY - 8, 8, 24)
    m.elapsed = UiLabel(m.top, "", "tvCaption", "onSurface2", x, barY + 24, 0)
    m.remaining = UiLabel(m.top, "", "tvCaption", "onSurface2", x, barY + 24, w)
    m.remaining.horizAlign = "right"
    m.hint = UiLabel(m.top, "Up for the queue  ·  * for subtitles and repeat", "tvCaption", "onSurface3", x, barY + 24, w)
    m.hint.horizAlign = "center"
end sub

sub render()
    v = m.top.view
    if v = invalid then return
    labels = { loading: "Loading", buffering: "Buffering", playing: "Playing", paused: "Paused", ended: "Finished", error: "Error", idle: "" }
    m.state.text = labels[v.state]
    if m.state.text = invalid then m.state.text = ""
    m.title.text = v.title
    m.subtitle.text = v.subtitle
    if v.count > 1 and v.index <> invalid
        m.position.text = (v.index + 1).ToStr() + " of " + v.count.ToStr()
    else
        m.position.text = ""
    end if

    shownMs = v.positionMs
    if m.top.previewMs >= 0 then shownMs = m.top.previewMs
    dur = v.durationMs
    showBar = not v.live and dur <> invalid and dur > 0
    m.track.visible = showBar
    m.fill.visible = showBar
    m.head.visible = showBar
    if v.live
        m.elapsed.text = "Live"
        m.remaining.text = ""
    else if showBar
        frac = shownMs / dur
        if frac > 1 then frac = 1
        if frac < 0 then frac = 0
        fw = Int(m.barW * frac)
        m.fill.width = fw
        m.head.translation = [m.barX + fw - 4, m.head.translation[1]]
        m.elapsed.text = UiFormatTime(shownMs)
        m.remaining.text = "-" + UiFormatTime(dur - shownMs)
    else
        m.elapsed.text = UiFormatTime(shownMs)
        m.remaining.text = ""
    end if
end sub
