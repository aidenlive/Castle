' Look and colour (ADR 0012, ADR 0013): parsing, persistence format and the colour
' set a look is drawn with. Pure functions except CastleAppearanceLoad/Save, which
' wrap the registry.

' Cinema is the default; the order is the order Settings shows.
function CastleLookIds() as object
    return ["cinema", "signal", "gallery"]
end function

function CastleLookName(id as string) as string
    names = { cinema: "Cinema", signal: "Signal", gallery: "Gallery" }
    n = names[id]
    if n = invalid then return "Cinema"
    return n
end function

function CastleLookBlurb(id as string) as string
    blurbs = { cinema: "Dark, lit by an ambient glow.", signal: "Rings spreading from the code.", gallery: "Editorial type and hairlines." }
    b = blurbs[id]
    if b = invalid then return ""
    return b
end function

' The fifteen primary families in hue order: three rows of five read as a spectrum.
function CastleColorFamilies() as object
    return ["red", "orange", "amber", "yellow", "lime", "green", "emerald", "teal", "cyan", "sky", "blue", "indigo", "violet", "purple", "pink"]
end function

function CastleFamilyName(family as string) as string
    if family = "" then return ""
    return UCase(Left(family, 1)) + Mid(family, 2)
end function

' Cinema's second, smaller glow: the family two steps along the hue wheel
' (pink gives orange, as in docs/design/looks/A-tv).
function CastleGlowPartner(family as string) as string
    fams = CastleColorFamilies()
    for i = 0 to fams.Count() - 1
        if fams[i] = family then return fams[(i + 2) mod fams.Count()]
    end for
    return "orange"
end function

function CastleAppearanceDefault(tokens as object) as object
    return { look: "cinema", color: tokens.primaryDefault, motion: true }
end function

' raw: the stored JSON string, an object, or invalid. Unknown or missing values
' fall back to the defaults one by one, so a bad field never loses the others.
function CastleAppearanceParse(raw as dynamic, tokens as object) as object
    a = CastleAppearanceDefault(tokens)
    v = raw
    if CastleIsString(v)
        if v.Trim() = "" then return a
        v = ParseJson(v)
    end if
    if not CastleIsObject(v) then return a
    look = v["look"]
    if CastleIsString(look)
        look = LCase(look.Trim())
        if CastleContains(CastleLookIds(), look) then a.look = look
    end if
    c = v["color"]
    if CastleIsString(c)
        c = LCase(c.Trim())
        if tokens.primaries.DoesExist(c) then a.color = c
    end if
    if CastleIsBool(v["motion"]) then a.motion = v["motion"]
    return a
end function

function CastleAppearanceJson(a as object) as string
    return FormatJson({ "look": a.look, "color": a.color, "motion": a.motion })
end function

' Changes whenever anything that affects drawing changes.
function CastleAppearanceKey(a as object) as string
    motion = "0"
    if a.motion = true then motion = "1"
    return a.look + "/" + a.color + "/" + motion
end function

' The dark scheme with the primary roles taken from the chosen family.
function CastleThemeColors(tokens as object, family as string) as object
    out = {}
    for each k in tokens.color
        out[k] = tokens.color[k]
    end for
    p = tokens.primaries[family]
    if p = invalid then p = tokens.primaries[tokens.primaryDefault]
    for each k in p
        out[k] = p[k]
    end for
    out.focusField = p.primary
    return out
end function

' "0xRRGGBBAA" with the alpha replaced; alpha 0..1.
function CastleWithAlpha(color as string, alpha as float) as string
    if alpha < 0 then alpha = 0
    if alpha > 1 then alpha = 1
    a = Int(alpha * 255 + 0.5)
    hex = "0123456789ABCDEF"
    return Left(color, 8) + Mid(hex, (a \ 16) + 1, 1) + Mid(hex, (a mod 16) + 1, 1)
end function

' Largest QR image (quiet zone included) each look's frame holds.
function CastleQrTargetPx(look as string) as integer
    if look = "gallery" then return 408
    return 304
end function

' True when every character is in the bundled fonts (fonts/, cut by
' tools/make-fonts.py, which prints these ranges). Other text uses the system font.
function CastleBrandFontCovers(text as string) as boolean
    r = [&h20, &h7E, &hA0, &hAC, &hAE, &h107, &h10A, &h11B, &h11E, &h123, &h126, &h131, &h136, &h137, &h139, &h148, &h14A, &h15B, &h15E, &h165, &h168, &h17E, &h18F, &h18F, &h192, &h192, &h1FC, &h1FD, &h218, &h21B, &h237, &h237, &h2013, &h2014, &h2018, &h201A, &h201C, &h201E, &h2020, &h2022, &h2026, &h2026, &h2030, &h2030, &h2039, &h203A, &h2044, &h2044, &h20AC, &h20AC, &h2122, &h2122, &h2190, &h2193]
    for each cp in CastleCodePoints(text)
        if cp <> 10 and (cp < &h20 or cp > &h7E)
            found = false
            i = 0
            while i < r.Count() and not found
                if cp >= r[i] and cp <= r[i + 1] then found = true
                i = i + 2
            end while
            if not found then return false
        end if
    end for
    return true
end function

' Registry: section "castle", key "appearance".
function CastleAppearanceLoad(tokens as object) as object
    sec = CreateObject("roRegistrySection", "castle")
    if sec.Exists("appearance") then return CastleAppearanceParse(sec.Read("appearance"), tokens)
    return CastleAppearanceDefault(tokens)
end function

sub CastleAppearanceSave(a as object)
    sec = CreateObject("roRegistrySection", "castle")
    sec.Write("appearance", CastleAppearanceJson(a))
    sec.Flush()
end sub
