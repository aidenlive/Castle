' Pages: main (rows), look (three cards), colour (fifteen swatches).
' Main rows: Look, Colour, Ambient motion, TV name, one per paired phone (OK removes),
' Forget all (OK twice), Address, Version.
' Look, colour and motion go out as { action: "appearance", look, color, motion };
' MainScene saves them and restyles every screen, this one included, at once.

sub init()
    m.ready = false
    m.page = "main"
    m.mainFocus = 0
    m.lookFocus = 0
    m.colorFocus = 0
    m.rows = []
    m.confirmForget = false
    m.hasFocus = false
    build()
    m.top.observeField("visible", "onVisible")
    m.ready = true
end sub

' Settings opens on the main page every time.
sub onVisible()
    if m.ready <> true or m.top.visible then return
    m.hasFocus = false
    m.confirmForget = false
    if m.page <> "main"
        m.page = "main"
        buildPage()
    end if
end sub

sub onRestyle()
    if m.ready <> true then return
    build()
    if m.hasFocus then takeFocus()
end sub

sub takeFocus()
    m.hasFocus = true
    if m.page = "main" and m.list <> invalid
        m.list.setFocus(true)
    else
        m.top.setFocus(true)
    end if
end sub

' ---- frame -------------------------------------------------------------------------

sub build()
    if m.list <> invalid then m.mainFocus = m.list.focusIndex
    m.list = invalid
    UiClear(m.top)
    look = UiLook()
    UiRect(m.top, "background", 0, 0, UiScreenWidth(), UiScreenHeight())
    UiAmbient(m.top, "screen")
    m.meta = UiHeader(m.top, "")
    m.titleY = 220
    if look.id = "gallery" then m.titleY = 240
    m.titleLabel = UiLine(m.top, "", "title", "text", look.marginX, m.titleY, 1200, "left")
    m.titleLabel.height = look.title
    m.titleLabel.vertAlign = "center"
    m.contentY = m.titleY + look.title + 48
    m.footer = UiFooter(m.top, "", "Back", "Close")
    m.content = m.top.createChild("Group")
    buildPage()
end sub

sub buildPage()
    UiClear(m.content)
    m.list = invalid
    titles = { main: "Settings", look: "Look", colour: "Colour" }
    UiText(m.titleLabel, titles[m.page])
    if m.page = "look"
        buildLookPage()
    else if m.page = "colour"
        buildColourPage()
    else
        buildMainPage()
    end if
    renderFrame()
end sub

sub renderFrame()
    if m.meta = invalid then return
    UiText(m.meta, UCase(m.top.receiverName))
    foot = "Castle " + m.top.appVersion
    if m.page = "look" then foot = "Left and Right choose, OK uses it."
    if m.page = "colour" then foot = "Arrows choose, OK uses it. Phones keep their own colour."
    UiText(m.footer, foot)
end sub

sub render()
    if m.ready <> true then return
    renderFrame()
    if m.page = "main" then renderMain()
end sub

' ---- main page --------------------------------------------------------------------------

sub buildMainPage()
    look = UiLook()
    t = UiTokens()
    pitch = t.space.row + 8
    if look.numbered then pitch = t.space.row + 4
    bottom = UiScreenHeight() - look.marginBottom - 40 - 48
    m.list = m.content.createChild("CastleList")
    m.list.translation = [look.marginX - 32, m.contentY]
    m.list.rowWidth = 1040
    m.list.visibleRows = (bottom - m.contentY) \ pitch
    m.list.observeField("selected", "onSelected")
    m.list.observeField("focusIndex", "onFocusMoved")
    colX = 1296
    m.hintTitle = UiLine(m.content, "", "meta", "textMuted", colX, m.contentY + 18, 480, "left")
    m.hint = UiLabel(m.content, "", "lead", "textSecondary", colX, m.contentY + 60, 480)
    renderMain()
    if m.mainFocus < m.rows.Count() then m.list.focusIndex = m.mainFocus
end sub

sub renderMain()
    if m.list = invalid then return
    a = UiAppearance()
    t = UiTokens()
    rows = []
    rows.Push({ title: "Look", detail: CastleLookName(a.look), kind: "look" })
    rows.Push({ title: "Colour", detail: CastleFamilyName(a.color), kind: "colour", swatch: t.color.primary })
    motion = "Off"
    if a.motion then motion = "On"
    rows.Push({ title: "Ambient motion", detail: motion, kind: "motion" })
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
    if m.list = invalid then return
    i = m.list.focusIndex
    if i >= m.rows.Count() then return
    m.mainFocus = i
    k = m.rows[i].kind
    if k <> "forget" and m.confirmForget
        m.confirmForget = false
        renderMain()
        return
    end if
    hints = {
        look: "Cinema, Signal or Gallery. Changes how every screen here looks.",
        colour: "The colour of the mark, the glow and the focus. Fifteen to choose from.",
        motion: "The slow glow and ring movement on the idle screen. OK turns it on or off.",
        name: "The name phones see for this TV. OK to change it.",
        sender: "OK removes this phone. It will need to pair again.",
        forget: "Removes every paired phone.",
        none: "Phones appear here after they pair.",
        info: ""
    }
    UiText(m.hintTitle, UCase(m.rows[i].title))
    UiText(m.hint, hints[k])
end sub

sub onSelected()
    r = m.rows[m.list.selected]
    if r.kind = "look"
        m.lookFocus = indexOf(CastleLookIds(), UiAppearance().look)
        openPage("look")
    else if r.kind = "colour"
        m.colorFocus = indexOf(CastleColorFamilies(), UiAppearance().color)
        openPage("colour")
    else if r.kind = "motion"
        a = UiAppearance()
        emitAppearance(a.look, a.color, not a.motion)
    else if r.kind = "name"
        openKeyboard()
    else if r.kind = "sender"
        m.top.action = { action: "removeSender", senderId: r.senderId }
    else if r.kind = "forget"
        if m.confirmForget
            m.confirmForget = false
            m.top.action = { action: "forgetAll" }
        else
            m.confirmForget = true
            renderMain()
        end if
    end if
end sub

sub openPage(page as string)
    if m.list <> invalid then m.mainFocus = m.list.focusIndex
    m.page = page
    buildPage()
    takeFocus()
end sub

sub emitAppearance(look as string, color as string, motion as boolean)
    m.top.action = { action: "appearance", look: look, color: color, motion: motion }
end sub

function indexOf(list as object, v as string) as integer
    for i = 0 to list.Count() - 1
        if list[i] = v then return i
    end for
    return 0
end function

' ---- look page ------------------------------------------------------------------------

sub buildLookPage()
    look = UiLook()
    ids = CastleLookIds()
    current = UiAppearance().look
    cw = 480
    ch = 270
    gap = 56
    y = m.contentY + 20
    m.lookRings = []
    for i = 0 to ids.Count() - 1
        x = look.marginX + i * (cw + gap)
        ring = UiBox(m.content, 40, 4, "focus", x - 12, y - 12, cw + 24, ch + 24, 1)
        m.lookRings.Push(ring)
        card = m.content.createChild("Group")
        card.translation = [x, y]
        card.clippingRect = [0, 0, cw, ch]
        drawLookPreview(card, ids[i], cw, ch)
        UiLine(m.content, CastleLookName(ids[i]), "heading", "text", x, y + ch + 32, cw, "left")
        UiLabel(m.content, CastleLookBlurb(ids[i]), "body", "textSecondary", x, y + ch + 92, cw)
        if ids[i] = current
            UiDot(m.content, "primary", x + 8, y + ch + 172, 16)
            tag = UiLine(m.content, UCase("In use"), "meta", "primaryText", x + 28, y + ch + 158, 300, "left")
            tag.height = 28
            tag.vertAlign = "center"
        end if
    end for
    renderLookFocus()
end sub

' A small, static picture of each look's idle screen.
sub drawLookPreview(g as object, id as string, w as integer, h as integer)
    t = UiTokens()
    UiBox(g, 24, 0, "background", 0, 0, w, h, 1)
    if id = "cinema"
        UiImage(g, "glow_soft_256.png", "primary", 0, 60, 380, 380, 0.45)
        UiImage(g, "glow_wide_256.png", t.glowPartner, 200, -200, 300, 300, 0.25)
        UiImage(g, "mark_40.png", "primary", 28, 24, 28, 28, 1)
        UiLine(g, "Ready when", "labelLarge", "text", 28, 104, 300, "left")
        UiLine(g, "you are.", "labelLarge", "text", 28, 140, 300, "left")
        UiBox(g, 16, 0, "text", 320, 74, 128, 124, 0.08)
        UiBox(g, 10, 0, "inverseSurface", 344, 90, 80, 80, 1)
    else if id = "signal"
        UiImage(g, "rings_signal.png", "primary", 160, 0, 320, 270, 1)
        UiImage(g, "mark_40.png", "primary", 28, 24, 28, 28, 1)
        UiLine(g, "Living Room", "labelLarge", "text", 28, 104, 260, "left")
        UiLine(g, "is listening.", "labelLarge", "text", 28, 140, 260, "left")
        UiBox(g, 16, 0, "inverseSurface", 305, 95, 80, 80, 1)
    else
        UiImage(g, "mark_40.png", "primary", 28, 24, 24, 24, 1)
        UiRect(g, "border", 28, 64, w - 56, 2)
        UiRect(g, "border", 28, h - 40, w - 56, 2)
        UiLine(g, "Cast", "subheading", "text", 28, 104, 260, "left")
        UiLine(g, "something.", "subheading", "text", 28, 142, 260, "left")
        UiBox(g, 10, 2, "border", 330, 84, 112, 112, 1)
        UiBox(g, 10, 0, "inverseSurface", 346, 100, 80, 80, 1)
    end if
    UiBox(g, 24, 2, "text", 0, 0, w, h, 0.12)
end sub

sub renderLookFocus()
    for i = 0 to m.lookRings.Count() - 1
        m.lookRings[i].visible = i = m.lookFocus
    end for
end sub

' ---- colour page ------------------------------------------------------------------------

sub buildColourPage()
    look = UiLook()
    t = UiTokens()
    fams = CastleColorFamilies()
    current = UiAppearance().color
    d = 88
    pitch = 136
    x0 = look.marginX
    y0 = m.contentY + 20
    m.swatchRings = []
    for i = 0 to fams.Count() - 1
        cx = x0 + (i mod 5) * pitch + d \ 2 + 12
        cy = y0 + (i \ 5) * pitch + d \ 2 + 12
        m.swatchRings.Push(UiBox(m.content, 56, 4, "focus", cx - 57, cy - 57, 114, 114, 1))
        UiDot(m.content, t.primaries[fams[i]].primary, cx, cy, d)
        if fams[i] = current then UiDot(m.content, t.primaries[fams[i]].onPrimary, cx, cy, 22)
    end for
    ' Preview of the focused colour before it is chosen.
    px = 1016
    pw = UiScreenWidth() - look.marginX - px
    ph = 3 * pitch - 24
    card = m.content.createChild("Group")
    card.translation = [px, y0]
    card.clippingRect = [0, 0, pw, ph]
    UiBox(card, look.cardRadius, 0, "surface", 0, 0, pw, ph, 1)
    ' Centred below the card so the clipped corners stay dark.
    m.pvGlow = UiImage(card, "glow_soft_256.png", "primary", pw \ 2 - 340, ph - 260, 680, 680, 0.5)
    m.pvMark = UiImage(card, "mark_40.png", "primary", 48, 44, 40, 40, 1)
    w = UiLabel(card, "Castle", "label", "text", 104, 44, 0)
    w.height = 40
    w.vertAlign = "center"
    m.swatchName = UiLine(card, "", "hero", "text", 48, 110, pw - 96, "left")
    m.swatchState = UiLine(card, "", "meta", "textMuted", 48, 196, pw - 96, "left")
    m.pvButton = UiBox(card, 35, 0, "primary", 48, ph - 120, 220, 72, 1)
    m.pvButtonText = UiLine(card, "Cast", "labelLarge", "onPrimary", 48, ph - 120, 220, "center")
    m.pvButtonText.height = 72
    m.pvButtonText.vertAlign = "center"
    m.pvDot = UiDot(card, "primary", 308, ph - 84, 14)
    m.pvText = UiLine(card, "Playing", "label", "primaryText", 328, ph - 104, 300, "left")
    m.pvText.height = 40
    m.pvText.vertAlign = "center"
    UiBox(card, look.cardRadius, 2, "text", 0, 0, pw, ph, look.panelLine)
    renderColourFocus()
end sub

sub renderColourFocus()
    fams = CastleColorFamilies()
    p = UiTokens().primaries[fams[m.colorFocus]]
    for i = 0 to m.swatchRings.Count() - 1
        m.swatchRings[i].visible = i = m.colorFocus
    end for
    UiText(m.swatchName, CastleFamilyName(fams[m.colorFocus]))
    state = "OK to use"
    if fams[m.colorFocus] = UiAppearance().color then state = "In use"
    UiText(m.swatchState, UCase(state))
    m.pvGlow.blendColor = p.primary
    m.pvMark.blendColor = p.primary
    m.pvButton.blendColor = p.primary
    m.pvButtonText.color = p.onPrimary
    m.pvDot.blendColor = p.primary
    m.pvText.color = p.primaryText
end sub

' ---- keys ------------------------------------------------------------------------------

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.page = "main" then return false
    if key = "back"
        target = m.page
        m.page = "main"
        buildPage()
        for i = 0 to m.rows.Count() - 1
            if m.rows[i].kind = target then m.list.focusIndex = i
        end for
        takeFocus()
        return true
    end if
    if m.page = "look"
        n = CastleLookIds().Count()
        if key = "left" and m.lookFocus > 0 then m.lookFocus = m.lookFocus - 1
        if key = "right" and m.lookFocus < n - 1 then m.lookFocus = m.lookFocus + 1
        if key = "OK"
            a = UiAppearance()
            emitAppearance(CastleLookIds()[m.lookFocus], a.color, a.motion)
            return true
        end if
        renderLookFocus()
        return true
    end if
    ' colour: 5 x 3 grid
    n = CastleColorFamilies().Count()
    f = m.colorFocus
    if key = "left" and f mod 5 > 0 then f = f - 1
    if key = "right" and f mod 5 < 4 and f + 1 < n then f = f + 1
    if key = "up" and f - 5 >= 0 then f = f - 5
    if key = "down" and f + 5 < n then f = f + 5
    if key = "OK"
        a = UiAppearance()
        emitAppearance(a.look, CastleColorFamilies()[f], a.motion)
        return true
    end if
    m.colorFocus = f
    renderColourFocus()
    return true
end function

' ---- TV name ------------------------------------------------------------------------------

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
    takeFocus()
end sub
