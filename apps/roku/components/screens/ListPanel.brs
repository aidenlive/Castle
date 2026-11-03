sub init()
    m.bg = m.top.createChild("Rectangle")
    m.headingLabel = UiLabel(m.top, "", "tvHeading", "onSurface", 0, 0, 0)
    m.messageLabel = UiLabel(m.top, "", "tvBody", "onSurface2", 0, 0, 0)
    m.list = m.top.createChild("CastleList")
    m.list.observeField("selected", "onSelected")
    layout()
end sub

sub layout()
    t = UiTokens()
    m.bg.color = t.color.surface2
    if m.top.placement = "center"
        w = 900
        rows = m.top.items
        n = 2
        if rows <> invalid then n = rows.Count()
        h = 260 + n * (t.space.row + 8)
        x = (UiScreenWidth() - w) \ 2
        y = (UiScreenHeight() - h) \ 2
        m.bg.translation = [x, y]
        m.bg.width = w
        m.bg.height = h
        m.headingLabel.translation = [x + 56, y + 48]
        m.messageLabel.translation = [x + 56, y + 108]
        m.messageLabel.width = w - 112
        m.list.translation = [x + 56, y + 170]
        m.list.rowWidth = w - 112
        m.list.visibleRows = 6
    else
        w = 760
        x = UiScreenWidth() - w
        m.bg.translation = [x, 0]
        m.bg.width = w
        m.bg.height = UiScreenHeight()
        m.headingLabel.translation = [x + 56, t.space.safeY + 30]
        m.messageLabel.translation = [x + 56, t.space.safeY + 86]
        m.messageLabel.width = w - 112
        m.list.translation = [x + 56, t.space.safeY + 150]
        m.list.rowWidth = w - 112 - t.space.safeX + 56
        m.list.visibleRows = 10
    end if
    m.headingLabel.text = m.top.heading
    m.messageLabel.text = m.top.message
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
