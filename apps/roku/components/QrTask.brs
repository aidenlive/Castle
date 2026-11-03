sub init()
    m.top.functionName = "runQr"
end sub

sub runQr()
    port = CreateObject("roMessagePort")
    m.top.observeField("text", port)
    m.count = 0
    m.last = ""
    tokens = CastleTokens()
    ' Dark modules on a light field: scanners read this polarity everywhere.
    m.light = CastleColorRgb(tokens.color.inverseSurface)
    m.dark = CastleColorRgb(tokens.color.onInverseSurface)
    if m.top.text <> "" then render(m.top.text)
    while true
        msg = wait(0, port)
        if type(msg) = "roSGNodeEvent" then render(m.top.text)
    end while
end sub

sub render(text as string)
    if text = "" or text = m.last then return
    m.last = text
    q = CastleQrEncode(CastleUtf8Bytes(text))
    if q = invalid
        print "castle: pairing URL too long for a QR code"
        m.top.image = { uri: "", px: 0 }
        return
    end if
    ' Whole pixels per module, about 440 px wide with a 4-module quiet zone.
    scale = 440 \ (q.size + 8)
    if scale < 4 then scale = 4
    png = CastlePngFromQr(q, scale, 4, m.light, m.dark)
    ba = CreateObject("roByteArray")
    for each b in png
        ba.Push(b)
    end for
    m.count = m.count + 1
    path = "tmp:/castle-qr-" + m.count.ToStr() + ".png"
    if not ba.WriteFile(path)
        print "castle: could not write "; path
        return
    end if
    previous = m.top.image
    m.top.image = { uri: path, px: (q.size + 8) * scale }
    if CastleIsObject(previous) and CastleIsString(previous.uri) and previous.uri <> ""
        CreateObject("roFileSystem").Delete(previous.uri)
    end if
end sub
