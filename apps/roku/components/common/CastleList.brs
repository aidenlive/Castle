' items: [{ title, detail }]. Rows are tokens.space.row tall.

sub init()
    m.rows = []
    m.first = 0
end sub

sub onItems()
    for each r in m.rows
        m.top.removeChild(r.group)
    end for
    m.rows = []
    t = UiTokens()
    rowH = t.space.row
    w = m.top.rowWidth
    n = m.top.visibleRows
    items = m.top.items
    if items = invalid then items = []
    if n > items.Count() then n = items.Count()
    for i = 0 to n - 1
        g = m.top.createChild("Group")
        g.translation = [0, i * (rowH + 8)]
        bg = UiRect(g, "surface2", 0, 0, w, rowH)
        bar = UiRect(g, "primary", 0, 0, 8, rowH)
        title = UiLabel(g, "", "tvBody", "onSurface", 32, 0, 0)
        title.height = rowH
        title.vertAlign = "center"
        title.width = w - 64
        detail = UiLabel(g, "", "tvLabel", "onSurface2", 32, 0, 0)
        detail.height = rowH
        detail.vertAlign = "center"
        detail.horizAlign = "right"
        detail.width = w - 64
        m.rows.Push({ group: g, bg: bg, bar: bar, title: title, detail: detail })
    end for
    if m.top.focusIndex >= items.Count() and items.Count() > 0 then m.top.focusIndex = items.Count() - 1
    render()
end sub

sub render()
    items = m.top.items
    if items = invalid then return
    t = UiTokens()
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
            r.title.text = it.title
            r.detail.text = ""
            if it.detail <> invalid then r.detail.text = it.detail
            focused = idx = f and m.top.active
            if focused
                r.bg.color = t.color.primary
                r.title.color = t.color.onPrimary
                r.detail.color = t.color.onPrimary
                r.bar.visible = false
            else
                r.bg.color = t.color.surface2
                r.title.color = t.color.onSurface
                r.detail.color = t.color.onSurface2
                r.bar.visible = idx = f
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
