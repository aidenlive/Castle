' View helpers. Colours come from CastleTokens() with the person's primary applied
' (source/lib/appearance.brs); the active look comes from m.global.appearance, which
' main.brs sets before the scene exists and MainScene updates from Settings.
'
' The looks' layout constants (margins, display sizes, radii) are the measurements of
' docs/design/looks/{A,B,C}-tv.dc.html; they live here, in one table, and nowhere else.

function UiAppearance() as object
    g = m.global
    if g <> invalid and g.hasField("appearance")
        a = g.appearance
        if a <> invalid and a.look <> invalid then return a
    end if
    if m.uiFallbackAppearance = invalid then m.uiFallbackAppearance = CastleAppearanceLoad(CastleTokens())
    return m.uiFallbackAppearance
end function

function UiTokens() as object
    a = UiAppearance()
    key = CastleAppearanceKey(a)
    if m.uiTokens = invalid or m.uiTokensKey <> key
        base = CastleTokens()
        base.color = CastleThemeColors(base, a.color)
        base.glowPartner = base.primaries[CastleGlowPartner(a.color)].primary
        m.uiTokens = base
        m.uiTokensKey = key
        m.uiLook = invalid
    end if
    return m.uiTokens
end function

' Per-look composition. marginX/top/bottom are the references' frame (144/108/96),
' inside the title-safe area of tokens.space.
function UiLook() as object
    UiTokens()
    if m.uiLook <> invalid then return m.uiLook
    a = UiAppearance()
    look = {
        id: a.look,
        motion: a.motion = true,
        marginX: 144,
        marginTop: 108,
        marginBottom: 96,
        display: 112,
        title: 88,
        cardRadius: 40,
        boxRadius: 24,
        rowRadius: 16,
        panelFill: 0.06,
        panelLine: 0.10,
        focus: "fill",
        numbered: false,
        metaMono: true,
        pinMono: false
    }
    if a.look = "signal"
        look.display = 104
        look.boxRadius = 40
        look.rowRadius = 35
        look.pinMono = true
    else if a.look = "gallery"
        look.display = 168
        look.title = 120
        look.cardRadius = 32
        look.boxRadius = 16
        look.rowRadius = 10
        look.panelFill = 0
        look.focus = "invert"
        look.numbered = true
    end if
    m.uiLook = look
    return look
end function

' ---- type ------------------------------------------------------------------------

' role -> { file, size, system }. Token roles keep their token sizes; the rest are the
' references' sizes.
function UiTypeSpec(role as string) as object
    t = UiTokens().type
    specs = {
        display: { face: "display", size: UiLook().display },
        title: { face: "display", size: UiLook().title },
        hero: { face: "display", size: t.tvDisplay.size },
        pin: { face: "display", size: 152 },
        pinMono: { face: "mono", size: 136 },
        wordmark: { face: "medium", size: 40 },
        heading: { face: "medium", size: t.tvTitle.size },
        subheading: { face: "medium", size: t.tvHeading.size },
        lead: { face: "regular", size: t.tvHeading.size },
        body: { face: "regular", size: t.tvBody.size },
        labelLarge: { face: "medium", size: 30 },
        label: { face: "medium", size: t.tvLabel.size },
        caption: { face: "regular", size: 24 },
        meta: { face: "mono", size: t.tvCaption.size },
        tvDisplay: { face: "display", size: t.tvDisplay.size },
        tvTitle: { face: "medium", size: t.tvTitle.size },
        tvHeading: { face: "medium", size: t.tvHeading.size },
        tvBody: { face: "regular", size: t.tvBody.size },
        tvLabel: { face: "medium", size: t.tvLabel.size },
        tvCaption: { face: "regular", size: t.tvCaption.size },
        tvPin: { face: "mono", size: t.tvPin.size }
    }
    s = specs[role]
    if s = invalid then s = specs.body
    return s
end function

' One Font node per face and size, shared by every label in the component.
function UiFontNode(role as string) as object
    s = UiTypeSpec(role)
    key = s.face + s.size.ToStr()
    if m.uiFonts = invalid then m.uiFonts = {}
    f = m.uiFonts[key]
    if f <> invalid then return f
    files = { display: "DMSans-Display.ttf", medium: "DMSans-Medium.ttf", regular: "DMSans-Regular.ttf", mono: "JetBrainsMono-Medium.ttf" }
    f = CreateObject("roSGNode", "Font")
    f.uri = "pkg:/fonts/" + files[s.face]
    f.size = s.size
    m.uiFonts[key] = f
    return f
end function

' Sets the text and picks the font that can draw it: the bundled fonts, or the system
' font for text they don't cover (a name in another script).
sub UiText(label as object, text as dynamic)
    if text = invalid then text = ""
    role = label.uiRole
    if role = invalid or role = "" then role = "body"
    if CastleBrandFontCovers(text)
        label.font = UiFontNode(role)
    else
        s = UiTypeSpec(role)
        if s.face = "regular" then label.font = "font:MediumSystemFont" else label.font = "font:MediumBoldSystemFont"
        label.font.size = s.size
    end if
    label.text = text
end sub

function UiLabel(parent as object, text as string, role as string, colorKey as string, x as integer, y as integer, width as integer) as object
    l = parent.createChild("Label")
    l.addFields({ uiRole: role })
    l.color = UiColor(colorKey)
    UiText(l, text)
    l.translation = [x, y]
    if width > 0
        l.width = width
        l.wrap = true
    end if
    return l
end function

' One-line label, ellipsised at width; align "left" | "center" | "right".
function UiLine(parent as object, text as string, role as string, colorKey as string, x as integer, y as integer, width as integer, align as string) as object
    l = UiLabel(parent, text, role, colorKey, x, y, 0)
    l.width = width
    l.wrap = false
    l.horizAlign = align
    return l
end function

' Width the label's text takes, for placing things beside it.
function UiTextWidth(label as object) as integer
    r = label.boundingRect()
    if r <> invalid and r.width > 0 then return Int(r.width)
    return Int(Len(label.text) * UiTypeSpec(label.uiRole).size * 0.55)
end function

' Height the label's text takes; estimated from its wrap width when the label has not
' been laid out yet.
function UiTextHeight(label as object) as integer
    r = label.boundingRect()
    if r <> invalid and r.height > 0 then return Int(r.height)
    size = UiTypeSpec(label.uiRole).size
    lines = 1
    if label.wrap and label.width > 0 then lines = Int(Len(label.text) * size * 0.47 / label.width) + 1
    return Int(lines * size * 1.3)
end function

' Steps the size down until one line fits in maxWidth (for names inside headlines).
sub UiFitLine(label as object, text as string, roles as object, maxWidth as integer)
    for each role in roles
        label.uiRole = role
        UiText(label, text)
        if UiTextWidth(label) <= maxWidth then return
    end for
end sub

' ---- colour and shapes ----------------------------------------------------------------

' A token name, or a literal "0x..." colour already taken from the tokens.
function UiColor(key as string) as string
    if Left(key, 2) = "0x" then return key
    c = UiTokens().color[key]
    if c = invalid then return UiTokens().color.text
    return c
end function

function UiRect(parent as object, colorKey as string, x as integer, y as integer, w as integer, h as integer) as object
    r = parent.createChild("Rectangle")
    r.color = UiColor(colorKey)
    r.translation = [x, y]
    r.width = w
    r.height = h
    return r
end function

' A white-on-transparent image from images/ui tinted with a colour.
function UiImage(parent as object, name as string, colorKey as string, x as integer, y as integer, w as integer, h as integer, opacity as float) as object
    p = parent.createChild("Poster")
    p.uri = "pkg:/images/ui/" + name
    p.blendColor = UiColor(colorKey)
    p.translation = [x, y]
    p.width = w
    p.height = h
    p.opacity = opacity
    return p
end function

' Rounded rectangle (9-patch). stroke 0 = filled, 2 or 4 = outline.
function UiBox(parent as object, radius as integer, stroke as integer, colorKey as string, x as integer, y as integer, w as integer, h as integer, opacity as float) as object
    r = UiRadius(radius)
    name = "rr" + r.ToStr()
    if stroke = 2 then name = name + "_s2"
    if stroke = 4 then name = name + "_s4"
    return UiImage(parent, name + ".9.png", colorKey, x, y, w, h, opacity)
end function

' Nearest radius images/ui has.
function UiRadius(r as integer) as integer
    best = 10
    for each have in [10, 16, 24, 32, 35, 40, 45, 56]
        if Abs(have - r) < Abs(best - r) then best = have
    end for
    return best
end function

function UiDot(parent as object, colorKey as string, cx as integer, cy as integer, d as integer) as object
    return UiImage(parent, "dot_128.png", colorKey, cx - d \ 2, cy - d \ 2, d, d, 1)
end function

' The Castle mark in the primary (32-unit grid of px pixels), with the wordmark.
function UiBrand(parent as object, x as integer, y as integer, px as integer) as object
    g = parent.createChild("Group")
    g.translation = [x, y]
    file = "mark_64.png"
    if px <= 40 then file = "mark_40.png" else if px <= 56 then file = "mark_56.png"
    UiImage(g, file, "primary", 0, 0, px, px, 1)
    w = UiLabel(g, "Castle", "wordmark", "text", px + 20, 0, 0)
    w.height = px
    w.vertAlign = "center"
    return g
end function

' A remote key drawn as a keycap followed by what it does. Returns the total width.
' align "right" ends the group at x.
function UiKeyHint(parent as object, key as string, text as string, x as integer, y as integer, align as string) as integer
    look = UiLook()
    g = parent.createChild("Group")
    capH = 40
    capLabel = UiLine(g, key, "meta", "textSecondary", 0, 0, 0, "center")
    kw = UiTextWidth(capLabel) + 24
    if kw < capH then kw = capH
    capLabel.width = kw
    capLabel.height = capH
    capLabel.vertAlign = "center"
    UiBox(g, 10, 2, "borderStrong", 0, 0, kw, capH, 1)
    role = "caption"
    color = "textMuted"
    if look.id = "signal"
        role = "meta"
        text = UCase(text)
    end if
    l = UiLabel(g, text, role, color, kw + 14, 0, 0)
    l.height = capH
    l.vertAlign = "center"
    total = kw + 14 + UiTextWidth(l)
    if align = "right" then x = x - total
    g.translation = [x, y]
    return total
end function

' ---- frame shared by full screens --------------------------------------------------------

' The look's ambient layer: Cinema glows, Signal rings, Gallery nothing. Returns the
' nodes an idle animation may move: { glowA, glowB, rings, wave }.
function UiAmbient(parent as object, kind as string) as object
    t = UiTokens()
    look = UiLook()
    out = {}
    if look.id = "cinema"
        ' docs/design/looks/A-tv: primary glow lower left (r 550, blur 160, 28%),
        ' partner glow top right (r 350, 16%).
        a = 0.28
        b = 0.16
        if kind <> "idle"
            a = 0.18
            b = 0.10
        end if
        out.glowA = UiImage(parent, "glow_soft_512.png", "primary", 350 - 1030, 830 - 1030, 2060, 2060, a)
        out.glowB = UiImage(parent, "glow_wide_512.png", t.glowPartner, 1370 - 830, 50 - 830, 1660, 1660, b)
    else if look.id = "signal"
        o = 1.0
        if kind <> "idle" then o = 0.5
        out.rings = UiImage(parent, "rings_signal.png", "primary", 640, 0, 1280, 1080, o)
    end if
    return out
end function

' Header row: mark + wordmark on the left, mono meta on the right. Gallery rules it off.
function UiHeader(parent as object, meta as string) as object
    look = UiLook()
    px = 64
    if look.id = "gallery" then px = 56
    UiBrand(parent, look.marginX, look.marginTop, px)
    w = UiScreenWidth() - 2 * look.marginX
    m2 = UiLine(parent, UCase(meta), "meta", "textMuted", look.marginX + 400, look.marginTop, w - 400, "right")
    m2.height = px
    m2.vertAlign = "center"
    if look.id = "gallery" then UiRect(parent, "border", look.marginX, look.marginTop + px + 40, w, 2)
    return m2
end function

' Footer: text on the left, a key hint on the right, on the references' baseline.
function UiFooter(parent as object, text as string, key as string, keyText as string) as object
    look = UiLook()
    y = UiScreenHeight() - look.marginBottom - 40
    w = UiScreenWidth() - 2 * look.marginX
    if look.id = "gallery" then UiRect(parent, "border", look.marginX, y - 32, w, 2)
    role = "caption"
    if look.id = "signal" then role = "meta"
    l = UiLine(parent, text, role, "textMuted", look.marginX, y, w - 520, "left")
    l.height = 40
    l.vertAlign = "center"
    if key <> "" then UiKeyHint(parent, key, keyText, UiScreenWidth() - look.marginX, y, "right")
    return l
end function

' ---- motion -------------------------------------------------------------------------

' Fades target (a node with an id, sibling of the animation) from 0 to 1.
function UiFadeAnimation(parent as object, targetId as string, seconds as float) as object
    a = parent.createChild("Animation")
    a.duration = seconds
    a.easeFunction = "outCubic"
    i = a.createChild("FloatFieldInterpolator")
    i.key = [0.0, 1.0]
    i.keyValue = [0.0, 1.0]
    i.fieldToInterp = targetId + ".opacity"
    return a
end function

sub UiPlay(anim as object)
    if anim = invalid then return
    anim.control = "stop"
    anim.control = "start"
end sub

sub UiClear(node as object)
    n = node.getChildCount()
    if n > 0 then node.removeChildrenIndex(n, 0)
end sub

function UiFormatTime(ms as dynamic) as string
    if ms = invalid or ms < 0 then return "--:--"
    total = Int(ms / 1000)
    h = Int(total / 3600)
    mi = Int((total mod 3600) / 60)
    s = total mod 60
    ss = s.ToStr()
    if s < 10 then ss = "0" + ss
    if h > 0
        mm = mi.ToStr()
        if mi < 10 then mm = "0" + mm
        return h.ToStr() + ":" + mm + ":" + ss
    end if
    return mi.ToStr() + ":" + ss
end function

function UiScreenWidth() as integer
    return 1920
end function

function UiScreenHeight() as integer
    return 1080
end function
