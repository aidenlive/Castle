' Side panel (queue, options) or centred dialog (confirm) around a CastleList.

sub init()
    m.ready = false
    m.back = m.top.createChild("Group")
    m.list = m.top.createChild("CastleList")
    m.list.observeField("selected", "onSelected")
    m.ready = true
    layout()
end sub

sub onRestyle()
    if m.ready <> true then return
    layout()
    m.list.restyle = true
end sub

sub layout()
    if m.ready <> true then return
    UiClear(m.back)
    t = UiTokens()
    look = UiLook()
    b = m.back
    if m.top.placement = "center"
        w = 960
        rows = m.top.items
        n = 2
        if rows <> invalid then n = rows.Count()
        h = 240 + n * (t.space.row + 8)
        x = (UiScreenWidth() - w) \ 2
        y = (UiScreenHeight() - h) \ 2
        UiRect(b, CastleWithAlpha(t.color.background, 0.72), 0, 0, UiScreenWidth(), UiScreenHeight())
        if look.id = "gallery"
            UiBox(b, look.cardRadius, 0, "background", x, y, w, h, 1)
            UiBox(b, look.cardRadius, 2, "borderStrong", x, y, w, h, 1)
        else
            UiBox(b, look.cardRadius, 0, "surface", x, y, w, h, 1)
            UiBox(b, look.cardRadius, 2, "text", x, y, w, h, look.panelLine)
        end if
        UiLine(b, m.top.heading, "heading", "text", x + 64, y + 56, w - 128, "left")
        UiLabel(b, m.top.message, "body", "textSecondary", x + 64, y + 124, w - 128)
        m.list.translation = [x + 64, y + 200]
        m.list.rowWidth = w - 128
        m.list.visibleRows = 6
    else
        w = 800
        x = UiScreenWidth() - w
        pad = 64
        if look.id = "gallery"
            UiRect(b, "background", x, 0, w, UiScreenHeight())
            UiRect(b, "borderStrong", x, 0, 2, UiScreenHeight())
        else
            ' Rounded on the left; the right corners sit off screen.
            UiBox(b, look.cardRadius, 0, "surface", x, -60, w + 60, UiScreenHeight() + 120, 0.97)
            UiBox(b, look.cardRadius, 2, "text", x, -60, w + 60, UiScreenHeight() + 120, look.panelLine)
        end if
        if look.id = "cinema" then UiImage(b, "glow_wide_256.png", "primary", x + w - 500, -400, 900, 900, 0.10)
        top = look.marginTop
        UiLine(b, UCase(m.top.heading), "meta", "textMuted", x + pad, top, w - 2 * pad, "left")
        UiLabel(b, m.top.message, "lead", "text", x + pad, top + 44, w - 2 * pad)
        m.list.translation = [x + pad - 32, top + 150]
        m.list.rowWidth = w - 2 * pad + 32 - look.marginX + pad
        m.list.visibleRows = 9
    end if
end sub

sub onItems()
    m.list.items = m.top.items
    layout()
end sub

sub onFocusIndex()
    m.list.focusIndex = m.top.focusIndex
end sub

sub takeFocus()
    m.list.setFocus(true)
end sub

sub onSelected()
    m.top.selected = m.list.selected
end sub
