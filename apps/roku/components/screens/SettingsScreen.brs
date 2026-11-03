' Rows: TV name, one per paired phone (OK removes), Forget all (OK twice), Address, Version.

sub init()
    t = UiTokens()
    x = t.space.safeX
    UiRect(m.top, "background", 0, 0, UiScreenWidth(), UiScreenHeight())
    UiLabel(m.top, "Settings", "tvTitle", "onSurface", x, 80, 0)
    m.hint = UiLabel(m.top, "", "tvCaption", "onSurface3", x, 150, 1200)
    m.list = m.top.createChild("CastleList")
    m.list.translation = [x, 210]
    m.list.rowWidth = 1100
    m.list.visibleRows = 9
    m.list.observeField("selected", "onSelected")
    m.list.observeField("focusIndex", "onFocusMoved")
    m.rows = []
    m.confirmForget = false
end sub

sub takeFocus()
    m.list.setFocus(true)
end sub

sub render()
    rows = []
    rows.Push({ title: "TV name", detail: m.top.receiverName, kind: "name" })
    senders = m.top.senders
    if senders = invalid then senders = []
    if senders.Count() = 0
        rows.Push({ title: "No phones paired yet", detail: "", kind: "none" })
    else
        for each s in senders
            rows.Push({ title: s.senderName, detail: "Remove", kind: "sender", senderId: s.senderId })
        end for
        detail = ""
        if m.confirmForget then detail = "Press OK again"
        rows.Push({ title: "Forget all phones", detail: detail, kind: "forget" })
    end if
    address = "Not connected"
    if m.top.host <> "" then address = m.top.host + ":47630"
    rows.Push({ title: "Address", detail: address, kind: "info" })
    rows.Push({ title: "Version", detail: m.top.appVersion, kind: "info" })
    m.rows = rows
    m.list.items = rows
    onFocusMoved()
end sub

sub onFocusMoved()
    i = m.list.focusIndex
    if i >= m.rows.Count() then return
    k = m.rows[i].kind
    if k <> "forget" and m.confirmForget
        m.confirmForget = false
        render()
        return
    end if
    hints = {
        name: "The name phones see for this TV. OK to change it.",
        sender: "OK removes this phone. It will need to pair again.",
        forget: "Removes every paired phone.",
        none: "Phones appear here after they pair.",
        info: ""
    }
    m.hint.text = hints[k]
end sub

sub onSelected()
    r = m.rows[m.list.selected]
    if r.kind = "name"
        openKeyboard()
    else if r.kind = "sender"
        m.top.action = { action: "removeSender", senderId: r.senderId }
    else if r.kind = "forget"
        if m.confirmForget
            m.confirmForget = false
            m.top.action = { action: "forgetAll" }
        else
            m.confirmForget = true
            render()
        end if
    end if
end sub

sub openKeyboard()
    d = CreateObject("roSGNode", "StandardKeyboardDialog")
    d.title = "TV name"
    d.message = ["Phones show this name when they look for TVs."]
    d.text = m.top.receiverName
    d.buttons = ["Save", "Cancel"]
    d.observeField("buttonSelected", "onKeyboardButton")
    d.observeField("wasClosed", "onKeyboardClosed")
    m.dialog = d
    m.top.getScene().dialog = d
end sub

sub onKeyboardButton()
    d = m.dialog
    if d = invalid then return
    if d.buttonSelected = 0
        name = d.text
        m.top.action = { action: "rename", name: name }
    end if
    d.close = true
end sub

sub onKeyboardClosed()
    m.dialog = invalid
    m.list.setFocus(true)
end sub
