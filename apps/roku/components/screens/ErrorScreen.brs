sub init()
    t = UiTokens()
    x = t.space.safeX
    w = 1300
    UiRect(m.top, "background", 0, 0, UiScreenWidth(), UiScreenHeight())
    UiRect(m.top, "error", x, 300, 12, 300)
    UiLabel(m.top, "This can't play on the TV", "tvTitle", "onSurface", x + 48, 300, w)
    m.message = UiLabel(m.top, "", "tvBody", "onSurface", x + 48, 380, w)
    m.item = UiLabel(m.top, "", "tvCaption", "onSurface3", x + 48, 500, w)
    btn = UiRect(m.top, "primary", x + 48, 560, 200, t.space.row)
    l = UiLabel(m.top, "OK", "tvLabel", "onPrimary", x + 48, 560, 0)
    l.width = 200
    l.height = t.space.row
    l.horizAlign = "center"
    l.vertAlign = "center"
    btn.id = "ok"
end sub

sub render()
    e = m.top.error
    if e = invalid then return
    m.message.text = e.message
    if e.title <> invalid and e.title <> "" then m.item.text = e.title else m.item.text = ""
end sub
