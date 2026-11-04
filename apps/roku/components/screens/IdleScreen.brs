' Idle screen, one composition per look (docs/design/looks/{A,B,C}-tv.dc.html):
' Cinema "Ready when you are." with an ambient glow and the QR card; Signal rings
' spreading from the QR code; Gallery editorial grid with the QR in a hairline frame.
' Node budget: about 30 nodes, at most 3 alpha images and 2 animations.

sub init()
    m.ready = false
    m.anims = []
    build()
    m.top.observeField("visible", "onVisible")
    m.ready = true
end sub

sub onRestyle()
    if m.ready <> true then return
    build()
end sub

sub build()
    stopAmbient()
    UiClear(m.top)
    m.anims = []
    look = UiLook()
    if look.id = "signal"
        buildSignal(look)
    else if look.id = "gallery"
        buildGallery(look)
    else
        buildCinema(look)
    end if
    render()
    renderQr()
    onVisible()
end sub

' ---- Cinema ----------------------------------------------------------------------

sub buildCinema(look as object)
    x = look.marginX
    amb = UiAmbient(m.top, "idle")
    UiBrand(m.top, x, look.marginTop, 64)
    m.meta = UiLine(m.top, "", "meta", "textMuted", x, 360, 980, "left")
    l1 = UiLine(m.top, "Ready when", "display", "text", x, 412, 1100, "left")
    l1.height = look.display
    l1.vertAlign = "center"
    l2 = UiLine(m.top, "you are.", "display", "text", x, 412 + look.display, 1100, "left")
    l2.height = look.display
    l2.vertAlign = "center"
    m.leadY = 412 + 2 * look.display + 36
    m.lead = UiLabel(m.top, "", "lead", "textSecondary", x, m.leadY, 860)
    m.notice = UiLabel(m.top, "", "body", "warningText", x, m.leadY + 160, 860)

    ' QR card: 480 wide, 40 padding, glass fill and hairline.
    cardX = UiScreenWidth() - x - 480
    cardY = 300
    UiBox(m.top, look.cardRadius, 0, "text", cardX, cardY, 480, 508, look.panelFill)
    UiBox(m.top, look.cardRadius, 2, "text", cardX, cardY, 480, 508, look.panelLine)
    m.qrFrame = { x: cardX + 80, y: cardY + 40, size: 320, radius: look.boxRadius }
    buildQrFrame()
    UiLine(m.top, "Scan to pair", "labelLarge", "text", cardX, cardY + 388, 480, "center")
    UiLine(m.top, "with your phone's camera", "caption", "textMuted", cardX, cardY + 436, 480, "center")

    m.address = UiFooter(m.top, "", "*", "Settings")

    if look.motion
        ' Slow drift of both glows, out of step with each other.
        a = amb.glowA.translation
        b = amb.glowB.translation
        amb.glowA.id = "idleGlowA"
        amb.glowB.id = "idleGlowB"
        m.anims.Push(loopAnim(26, [
            driftVec("idleGlowA.translation", a, [90, -60]),
            driftFloat("idleGlowA.opacity", 0.28, 0.06)
        ]))
        m.anims.Push(loopAnim(19, [
            driftVec("idleGlowB.translation", b, [-80, 50]),
            driftFloat("idleGlowB.opacity", 0.16, -0.05)
        ]))
    end if
end sub

' ---- Signal -------------------------------------------------------------------------

sub buildSignal(look as object)
    x = look.marginX
    cx = 1380
    cy = 540
    amb = UiAmbient(m.top, "idle")
    UiImage(m.top, "glow_wide_256.png", "primary", cx - 450, cy - 450, 900, 900, 0.14)
    if look.motion
        wave = UiImage(m.top, "wave_512.png", "primary", cx - 380, cy - 380, 760, 760, 0)
        wave.scaleRotateCenter = [380.0, 380.0]
        wave.id = "idleWave"
        amb.rings.id = "idleRings"
    end if
    UiBrand(m.top, x, look.marginTop, 64)

    m.nameLine = UiLine(m.top, "", "display", "text", x, 380, 1000, "left")
    m.nameLine.height = look.display
    m.nameLine.vertAlign = "center"
    l2 = UiLine(m.top, "is listening.", "display", "text", x, 380 + look.display, 1000, "left")
    l2.height = look.display
    l2.vertAlign = "center"
    m.leadY = 380 + 2 * look.display + 36
    m.lead = UiLabel(m.top, "Open Castle on any phone in the house and send something here.", "lead", "textSecondary", x, m.leadY, 760)
    m.notice = UiLabel(m.top, "", "body", "warningText", x, m.leadY + 160, 760)

    m.qrFrame = { x: cx - 160, y: cy - 160, size: 320, radius: look.boxRadius }
    buildQrFrame()
    UiLine(m.top, "Scan to pair", "body", "textSecondary", cx - 160, 730, 320, "center")
    m.address = UiFooter(m.top, "", "*", "Settings")

    if look.motion
        ' A pulse leaves the code every 4.5 s; the rings breathe.
        m.anims.Push(loopAnim(4.5, [
            waveScale("idleWave.scale"),
            waveFade("idleWave.opacity")
        ]))
        m.anims.Push(loopAnim(9, [driftFloat("idleRings.opacity", 1.0, -0.3)]))
    end if
end sub

' ---- Gallery -------------------------------------------------------------------------

sub buildGallery(look as object)
    x = look.marginX
    m.meta = UiHeader(m.top, "")
    ' Middle band between the header rule (204) and the footer rule (912).
    lineH = Int(look.display * 0.92)
    top = 558 - (2 * lineH + 48 + 48) \ 2
    l1 = UiLine(m.top, "Cast", "display", "text", x, top, 1100, "left")
    l1.height = lineH
    l1.vertAlign = "center"
    l2 = UiLine(m.top, "something.", "display", "text", x, top + lineH, 1100, "left")
    l2.height = lineH
    l2.vertAlign = "center"
    m.leadY = top + 2 * lineH + 48
    m.lead = UiLabel(m.top, "", "lead", "textSecondary", x, m.leadY, 820)
    m.notice = UiLabel(m.top, "", "body", "warningText", x, m.leadY + 110, 820)

    cardX = UiScreenWidth() - x - 520
    cardY = 558 - 298
    UiBox(m.top, look.cardRadius, 2, "border", cardX, cardY, 520, 596, 1)
    UiBox(m.top, 10, 2, "surface3", cardX + 48, cardY + 48, 44, 44, 1)
    n = UiLine(m.top, "01", "meta", "textMuted", cardX + 48, cardY + 48, 44, "center")
    n.height = 44
    n.vertAlign = "center"
    s = UiLine(m.top, "Scan to pair", "labelLarge", "text", cardX + 108, cardY + 48, 360, "left")
    s.height = 44
    s.vertAlign = "center"
    m.qrFrame = { x: cardX + 48, y: cardY + 124, size: 424, radius: look.boxRadius }
    buildQrFrame()
    UiFooter(m.top, "Photos, videos and streams from any phone in the house", "*", "Settings")
end sub

' ---- QR --------------------------------------------------------------------------------

' Light field the same colour as the QR image's quiet zone, so the two read as one.
sub buildQrFrame()
    f = m.qrFrame
    UiBox(m.top, f.radius, 0, "inverseSurface", f.x, f.y, f.size, f.size, 1)
    m.qrPoster = m.top.createChild("Poster")
    m.qrPoster.loadDisplayMode = "noScale"
    m.qrHint = UiLine(m.top, "Making a pairing code", "caption", "inverseText", f.x, f.y, f.size, "center")
    m.qrHint.height = f.size
    m.qrHint.vertAlign = "center"
end sub

sub renderQr()
    if m.qrPoster = invalid then return
    q = m.top.qr
    if q = invalid or q.uri = invalid or q.uri = ""
        m.qrPoster.visible = false
        m.qrHint.visible = true
        return
    end if
    f = m.qrFrame
    px = q.px
    if px > f.size then px = f.size
    m.qrPoster.width = px
    m.qrPoster.height = px
    m.qrPoster.translation = [f.x + (f.size - px) \ 2, f.y + (f.size - px) \ 2]
    m.qrPoster.uri = q.uri
    m.qrPoster.visible = true
    m.qrHint.visible = false
end sub

' ---- text --------------------------------------------------------------------------------

sub render()
    if m.lead = invalid then return
    look = UiLook()
    name = m.top.receiverName
    address = "Not connected to a network"
    if m.top.host <> "" then address = m.top.host + ":47630"
    if look.id = "cinema"
        UiText(m.meta, UCase("This TV · " + name))
        UiText(m.lead, "Open Castle on your phone and choose " + name + ". Photos, videos and streams play here.")
        UiText(m.address, address)
    else if look.id = "signal"
        ' The name leads the headline; long names step down so it stays one line.
        UiFitLine(m.nameLine, name, ["display", "hero", "heading"], 1040)
        UiText(m.address, UCase(address))
    else
        UiText(m.meta, UCase(name + " · " + address))
        UiText(m.lead, "Open Castle on your phone and choose " + name + ".")
    end if
    UiText(m.notice, m.top.notice)
    ' The notice sits under the lead, however many lines the lead took.
    r = m.lead.boundingRect()
    if r <> invalid and r.height > 0 then m.notice.translation = [m.notice.translation[0], m.leadY + Int(r.height) + 24]
end sub

' ---- motion --------------------------------------------------------------------------------

sub onVisible()
    if m.anims = invalid then return
    for each a in m.anims
        if m.top.visible then a.control = "start" else a.control = "stop"
    end for
end sub

sub stopAmbient()
    if m.anims = invalid then return
    for each a in m.anims
        a.control = "stop"
    end for
end sub

function loopAnim(seconds as float, interps as object) as object
    a = m.top.createChild("Animation")
    a.duration = seconds
    a.repeat = true
    a.easeFunction = "linear"
    for each i in interps
        a.appendChild(i)
    end for
    return a
end function

' Out and back along a half cosine, so the turns are as slow as the ends: base -> base + delta -> base.
function driftKeys() as object
    keys = []
    for k = 0 to 12
        keys.Push(k / 12)
    end for
    return keys
end function

function driftAmount(k as float) as float
    return (1 - Cos(2 * 3.14159265 * k)) / 2
end function

function driftVec(field as string, base as object, delta as object) as object
    i = CreateObject("roSGNode", "Vector2DFieldInterpolator")
    keys = driftKeys()
    values = []
    for each k in keys
        f = driftAmount(k)
        values.Push([base[0] + delta[0] * f, base[1] + delta[1] * f])
    end for
    i.key = keys
    i.keyValue = values
    i.fieldToInterp = field
    return i
end function

function driftFloat(field as string, base as float, delta as float) as object
    i = CreateObject("roSGNode", "FloatFieldInterpolator")
    keys = driftKeys()
    values = []
    for each k in keys
        values.Push(base + delta * driftAmount(k))
    end for
    i.key = keys
    i.keyValue = values
    i.fieldToInterp = field
    return i
end function

' Signal's pulse: grows from the code's edge to the outer ring, decelerating, and fades.
function waveScale(field as string) as object
    i = CreateObject("roSGNode", "Vector2DFieldInterpolator")
    keys = []
    values = []
    for k = 0 to 8
        p = k / 8
        e = 1 - (1 - p) * (1 - p)
        s = 0.6 + 1.8 * e
        keys.Push(p)
        values.Push([s, s])
    end for
    i.key = keys
    i.keyValue = values
    i.fieldToInterp = field
    return i
end function

function waveFade(field as string) as object
    i = CreateObject("roSGNode", "FloatFieldInterpolator")
    i.key = [0.0, 0.12, 0.6, 1.0]
    i.keyValue = [0.0, 0.5, 0.2, 0.0]
    i.fieldToInterp = field
    return i
end function
