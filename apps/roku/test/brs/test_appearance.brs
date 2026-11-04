' Look and colour settings: parsing, persistence format, theme colours, font coverage.
sub TestAppearance()
    t = CastleTokens()

    d = CastleAppearanceParse(invalid, t)
    T_Eq(d.look, "cinema", "appearance: default look is Cinema")
    T_Eq(d.color, "pink", "appearance: default colour is the tokens' primaryDefault")
    T_Ok(d.motion = true, "appearance: motion on by default")
    T_Eq(CastleAppearanceParse("", t).look, "cinema", "appearance: empty string gives defaults")
    T_Eq(CastleAppearanceParse("{not json", t).color, "pink", "appearance: bad JSON gives defaults")
    T_Eq(CastleAppearanceParse("[1,2]", t).look, "cinema", "appearance: non-object JSON gives defaults")

    a = CastleAppearanceParse("{""look"":""signal"",""color"":""teal"",""motion"":false}", t)
    T_Eq(a.look, "signal", "appearance: look parsed")
    T_Eq(a.color, "teal", "appearance: colour parsed")
    T_Ok(a.motion = false, "appearance: motion parsed")
    a = CastleAppearanceParse("{""look"":"" Gallery "",""color"":""VIOLET""}", t)
    T_Eq(a.look, "gallery", "appearance: look case and spaces ignored")
    T_Eq(a.color, "violet", "appearance: colour case ignored")
    a = CastleAppearanceParse("{""look"":""neon"",""color"":""teal"",""motion"":""no""}", t)
    T_Eq(a.look, "cinema", "appearance: unknown look falls back alone")
    T_Eq(a.color, "teal", "appearance: other fields kept when one is bad")
    T_Ok(a.motion = true, "appearance: non-boolean motion ignored")
    T_Eq(CastleAppearanceParse("{""color"":""cobalt""}", t).color, "pink", "appearance: unknown colour falls back")
    T_Eq(CastleAppearanceParse("{""look"":5,""color"":null}", t).look, "cinema", "appearance: wrong types ignored")
    T_Eq(CastleAppearanceParse({ look: "signal", color: "lime", motion: false }, t).color, "lime", "appearance: object input")

    src = { look: "gallery", color: "amber", motion: false }
    back = CastleAppearanceParse(CastleAppearanceJson(src), t)
    T_Ok(back.look = "gallery" and back.color = "amber" and back.motion = false, "appearance: JSON round trip")
    T_Eq(CastleAppearanceKey(src), "gallery/amber/0", "appearance: key")
    T_Ok(CastleAppearanceKey(src) <> CastleAppearanceKey({ look: "gallery", color: "amber", motion: true }), "appearance: key changes with motion")

    fams = CastleColorFamilies()
    T_Eq(fams.Count(), 15, "appearance: fifteen families")
    allKnown = true
    for each f in fams
        if not t.primaries.DoesExist(f) then allKnown = false
    end for
    T_Ok(allKnown and t.primaries.Count() = fams.Count(), "appearance: families are exactly the tokens' primaries")
    T_Eq(CastleLookIds().Count(), 3, "appearance: three looks")
    T_Eq(CastleLookIds()[0], "cinema", "appearance: Cinema first")
    T_Eq(CastleLookName("signal"), "Signal", "appearance: look name")
    T_Eq(CastleLookName("x"), "Cinema", "appearance: unknown look name")
    T_Eq(CastleFamilyName("emerald"), "Emerald", "appearance: family name")

    c = CastleThemeColors(t, "teal")
    T_Eq(c.primary, t.primaries.teal.primary, "theme: primary from the family")
    T_Eq(c.onPrimary, t.primaries.teal.onPrimary, "theme: onPrimary from the family")
    T_Eq(c.primarySoft, t.primaries.teal.primarySoft, "theme: primarySoft from the family")
    T_Eq(c.focusField, t.primaries.teal.primary, "theme: focus field follows the primary")
    T_Eq(c.background, t.color.background, "theme: neutral roles unchanged")
    T_Eq(t.color.primary, t.primaries.pink.primary, "theme: tokens not modified")
    T_Eq(CastleThemeColors(t, "nope").primary, t.primaries.pink.primary, "theme: unknown family uses the default")

    T_Eq(CastleGlowPartner("pink"), "orange", "glow: pink pairs with orange (A-tv)")
    T_Eq(CastleGlowPartner("purple"), "red", "glow: partner wraps around the wheel")
    T_Eq(CastleWithAlpha("0xFB64B6FF", 0), "0xFB64B600", "alpha: 0")
    T_Eq(CastleWithAlpha("0xFB64B6FF", 0.5), "0xFB64B680", "alpha: half")
    T_Eq(CastleWithAlpha("0x000000A3", 2), "0x000000FF", "alpha: clamped")
    T_Eq(CastleQrTargetPx("gallery"), 408, "qr: Gallery frame")
    T_Eq(CastleQrTargetPx("cinema"), 304, "qr: Cinema frame")

    T_Ok(CastleBrandFontCovers("Living Room"), "font: ASCII covered")
    T_Ok(CastleBrandFontCovers("Café — día, Łódź"), "font: Latin accents and dashes covered")
    T_Ok(CastleBrandFontCovers("Ready when" + Chr(10) + "you are."), "font: line breaks allowed")
    T_Ok(not CastleBrandFontCovers("Гостиная"), "font: Cyrillic falls back to the system font")
    T_Ok(not CastleBrandFontCovers("客厅"), "font: CJK falls back")
    T_Ok(not CastleBrandFontCovers("TV " + Chr(&h1F4FA)), "font: emoji falls back")
    T_Ok(CastleBrandFontCovers(""), "font: empty string")
end sub
