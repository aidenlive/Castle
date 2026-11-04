' items: [{ title, detail, swatch? }]. swatch is a colour drawn as a dot before the title.
' Rows are tokens.space.row tall. Focus: Cinema and Signal fill the row with the
' primary; Gallery inverts it (light row, dark text) and numbers the rows.

sub init()
    m.rows = []
    m.first = 0
end sub

sub onRestyle()
    onItems()
end sub

sub onItems()
    for each r in m.rows
        m.top.removeChild(r.group)
    end for
    m.rows = []
    t = UiTokens()
    look = UiLook()
    rowH = t.space.row
    pitch = rowH + 8
    if look.numbered then pitch = rowH + 4
    w = m.top.rowWidth
    n = m.top.visibleRows
    items = m.top.items
    if items = invalid then items = []
    if n > items.Count() then n = items.Count()
    for i = 0 to n - 1
        g = m.top.createChild("Group")
        g.translation = [0, i * pitch]
        row = { group: g }
        row.bg = UiBox(g, look.rowRadius, 0, "primary", 0, 0, w, rowH, 1)
        row.line = invalid
        if look.id = "signal" then row.line = UiBox(g, look.rowRadius, 2, "text", 0, 0, w, rowH, 0.14)
        if look.numbered then row.line = UiRect(g, "border", 0, rowH + 1, w, 2)
        x = 32
        row.num = invalid
        if look.numbered
            row.num = UiLine(g, "", "meta", "textMuted", x, 0, 48, "left")
            row.num.height = rowH
            row.num.vertAlign = "center"
            x = x + 64
        end if
        row.swatch = UiDot(g, "primary", x + 16, rowH \ 2, 32)
        row.titleX = x
        row.title = UiLine(g, "", "body", "text", x, 0, w - x - 32, "left")
        row.title.height = rowH
        row.title.vertAlign = "center"
        row.detail = UiLine(g, "", "label", "textSecondary", 32, 0, w - 64, "right")
        row.detail.height = rowH
        row.detail.vertAlign = "center"
        m.rows.Push(row)
    end for
    if m.top.focusIndex >= items.Count() and items.Count() > 0 then m.top.focusIndex = items.Count() - 1
    render()
end sub

sub render()
    items = m.top.items
    if items = invalid then return
    t = UiTokens()
    look = UiLook()
    c = t.color
    f = m.top.focusIndex
    n = m.rows.Count()
    if f < m.first then m.first = f
    if f >= m.first + n then m.first = f - n + 1
    if m.first < 0 then m.first = 0
    for i = 0 to n - 1
        r = m.rows[i]
        idx = m.first + i
        if idx < items.Count()
            it = items[idx]
            r.group.visible = true
            hasSwatch = it.swatch <> invalid
            r.swatch.visible = hasSwatch
            tx = r.titleX
            if hasSwatch
                r.swatch.blendColor = it.swatch
                tx = tx + 52
            end if
            r.title.translation = [tx, 0]
            UiText(r.title, it.title)
            detail = ""
            if it.detail <> invalid then detail = it.detail
            UiText(r.detail, detail)
            if r.num <> invalid
                num = (idx + 1).ToStr()
                if idx + 1 < 10 then num = "0" + num
                UiText(r.num, num)
            end if
            focused = idx = f and m.top.active
            fg = c.text
            fg2 = c.textSecondary
            if focused
                r.bg.visible = true
                r.bg.opacity = 1
                if look.focus = "invert"
                    r.bg.blendColor = c.inverseSurface
                    fg = c.inverseText
                    fg2 = c.inverseText
                else
                    r.bg.blendColor = c.primary
                    fg = c.onPrimary
                    fg2 = c.onPrimary
                end if
                if r.line <> invalid then r.line.visible = false
            else
                ' Cinema rows sit on a faint glass fill; the others are bare.
                r.bg.blendColor = c.text
                r.bg.opacity = 0.05
                r.bg.visible = look.id = "cinema" or (idx = f and look.id <> "gallery")
                if idx = f and not m.top.active then r.bg.opacity = 0.12
                if r.line <> invalid then r.line.visible = true
            end if
            r.title.color = fg
            r.detail.color = fg2
            if r.num <> invalid
                if focused then r.num.color = fg else r.num.color = c.textMuted
            end if
        else
            r.group.visible = false
        end if
    end for
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    items = m.top.items
    if items = invalid or items.Count() = 0 then return false
    if key = "up"
        if m.top.focusIndex > 0 then m.top.focusIndex = m.top.focusIndex - 1
        return true
    else if key = "down"
        if m.top.focusIndex < items.Count() - 1 then m.top.focusIndex = m.top.focusIndex + 1
        return true
    else if key = "OK"
        m.top.selected = m.top.focusIndex
        return true
    end if
    return false
end function
