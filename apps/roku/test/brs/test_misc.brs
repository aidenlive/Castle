sub TestSsdp()
    crlf = Chr(13) + Chr(10)
    s = CastleSsdpParseSearch("M-SEARCH * HTTP/1.1" + crlf + "HOST: 239.255.255.250:1900" + crlf + "MAN: ""ssdp:discover""" + crlf + "MX: 2" + crlf + "ST: urn:castle-cast:service:receiver:1" + crlf + crlf)
    T_Ok(s <> invalid, "ssdp: M-SEARCH parsed")
    T_Eq(s.mx, 2, "ssdp: MX")
    T_Ok(CastleSsdpWanted(s.st), "ssdp: our ST wanted")
    T_Ok(CastleSsdpWanted("ssdp:all"), "ssdp: ssdp:all wanted")
    T_Ok(not CastleSsdpWanted("roku:ecp"), "ssdp: other ST ignored")
    s = CastleSsdpParseSearch("m-search * http/1.1" + crlf + "st: ssdp:all" + crlf + crlf)
    T_Eq(s.st, "ssdp:all", "ssdp: header names case-insensitive")
    T_Ok(CastleSsdpParseSearch("NOTIFY * HTTP/1.1" + crlf + "NT: x" + crlf + crlf) = invalid, "ssdp: NOTIFY is not a search")

    d = { receiverId: "rk-YJ00AB123456", location: "http://192.168.1.40:47630/crp/v1/info", server: "Roku/14.5 UPnP/1.1 Castle/0.1.0", name: "Living Room" }
    expected = "HTTP/1.1 200 OK" + crlf + "CACHE-CONTROL: max-age=1800" + crlf + "ST: urn:castle-cast:service:receiver:1" + crlf + "USN: uuid:rk-YJ00AB123456::urn:castle-cast:service:receiver:1" + crlf + "LOCATION: http://192.168.1.40:47630/crp/v1/info" + crlf + "SERVER: Roku/14.5 UPnP/1.1 Castle/0.1.0" + crlf + "X-CRP-NAME: Living Room" + crlf + crlf
    T_Eq(CastleSsdpResponse(d), expected, "ssdp: response headers exactly as crp-v1.md §2")
    n = CastleSsdpNotify(d, true)
    T_Ok(Left(n, 19) = "NOTIFY * HTTP/1.1" + crlf, "ssdp: NOTIFY start line")
    T_Ok(Instr(1, n, "NTS: ssdp:alive" + crlf) > 0 and Instr(1, n, "NT: urn:castle-cast:service:receiver:1" + crlf) > 0, "ssdp: NOTIFY NT and NTS")
    T_Ok(Instr(1, n, "CACHE-CONTROL: max-age=1800" + crlf) > 0 and Instr(1, n, "X-CRP-NAME: Living Room" + crlf) > 0, "ssdp: NOTIFY carries cache and name")
    T_Ok(Instr(1, CastleSsdpNotify(d, false), "NTS: ssdp:byebye") > 0, "ssdp: byebye")
    d.name = "Evil" + crlf + "X: y"
    T_Ok(Instr(1, CastleSsdpResponse(d), "X-CRP-NAME: EvilX: y" + crlf) > 0, "ssdp: line breaks stripped from the name")
end sub

sub TestMedia()
    it = { "id": "w-9", "url": "https://m/x.m3u8", "kind": "video", "format": "hls", "title": "Talk", "subtitle": "Org", "live": true, "headers": { "Referer": "https://example.org/talks", "Cookie": "a=b" }, "textTracks": [{ "id": "en", "url": "https://m/en.vtt", "language": "en", "label": "English", "format": "webvtt" }] }
    f = CastleContentFields(it, 0)
    T_Eq(f.streamFormat, "hls", "media: hls")
    T_Ok(f.live = true, "media: live flag")
    T_Eq(FormatJson(f.httpHeaders), "[""Referer: https://example.org/talks"",""Cookie: a=b""]", "media: headers in allowlist order")
    T_Eq(f.subtitleTracks[0].TrackName, "https://m/en.vtt", "media: subtitle track URL")
    T_Eq(f.subtitleTracks[0].Description, "English", "media: subtitle label")
    T_Eq(CastleTextTrackUrl(it, "en"), "https://m/en.vtt", "media: text track id to URL")
    T_Eq(CastleTextTrackUrl(it, "fr"), "", "media: unknown track")
    p = { "id": "a", "url": "http://h/a.mov", "kind": "video", "format": "progressive", "container": "mov", "title": "A" }
    f = CastleContentFields(p, 61500)
    T_Eq(f.streamFormat, "mp4", "media: mov plays as mp4")
    T_Eq(f.playStart, 61.5, "media: start position in seconds")
    T_Eq(CastleStreamFormat({ "format": "progressive", "container": "ts" }), "", "media: ts is auto-detected")
    T_Eq(CastleStreamFormat({ "format": "dash" }), "dash", "media: dash")

    ids = CastleAudioTrackIds([{ "Language": "eng", "Track": "1" }, { "Language": "eng", "Track": "2" }, { "Track": "3" }])
    T_Eq(FormatJson(ids), "[""eng"",""a2"",""a3""]", "media: audio track ids unique")

    T_Eq(CastleMapVideoError(-1, "HTTP status 403 Forbidden", invalid).code, "http_403", "errors: HTTP 403")
    T_Eq(CastleMapVideoError(-1, "", { "errmsg": "http error 404" }).code, "http_404", "errors: HTTP 404 from errorInfo")
    T_Eq(CastleMapVideoError(-1, "connection refused", invalid).code, "network", "errors: other HTTP failure is network")
    T_Eq(CastleMapVideoError(0, "", invalid).code, "network", "errors: 0 is network")
    T_Eq(CastleMapVideoError(-2, "", invalid).code, "timeout", "errors: timeout")
    T_Eq(CastleMapVideoError(-5, "", invalid).code, "unsupported_format", "errors: unsupported media")
    T_Eq(CastleMapVideoError(-5, "decoder failure", invalid).code, "decode", "errors: decode")
    T_Eq(CastleMapVideoError(-6, "", invalid).code, "drm", "errors: drm")
    T_Eq(CastleMapVideoError(-3, "", invalid).code, "unknown", "errors: unknown")
    T_Ok(Len(CastleMapVideoError(-6, "", invalid).message) > 10, "errors: message fit for a person")
end sub

' Emits matrices and a PNG for test/run.js to compare with the npm qrcode package.
sub TestQr()
    doc = ParseJson(ReadAsciiFile("pkg:/fixtures/qr-cases.json"))
    T_Ok(doc <> invalid, "qr: cases loaded")
    if doc = invalid then return
    for each c in doc["cases"]
        mask = -1
        if c["mask"] <> invalid then mask = c["mask"]
        q = CastleQrEncode(CastleUtf8Bytes(c["text"]), mask)
        if q = invalid
            print "QR " + FormatJson({ "name": c["name"], "error": "too long" })
        else
            bits = ""
            for each v in q.modules
                bits = bits + v.ToStr()
            end for
            print "QR " + FormatJson({ "name": c["name"], "version": q.version, "mask": q.mask, "size": q.size, "bits": bits })
        end if
    end for
    T_Ok(CastleQrEncode(CastleUtf8Bytes(String(413, "a"))) = invalid, "qr: over 412 bytes is refused")

    q = CastleQrEncode(CastleUtf8Bytes("castle://pair?r=rk-YJ00AB123456&h=192.168.1.40&p=47630&c=7K3M9QX2TA&n=Living%20Room"))
    png = CastlePngFromQr(q, 4, 4, CastleColorRgb("0xEEEEEEFF"), CastleColorRgb("0x121212FF"))
    print "PNG " + FormatJson({ "size": q.size, "scale": 4, "quiet": 4, "hex": CastleHex(png) })
    T_Eq(T_U32Hex(CastleCrc32(CastleAsciiBytes("IEND"))), "ae426082", "png: CRC-32 of IEND")
    T_Eq(T_U32Hex(CastleAdler32(CastleAsciiBytes("Wikipedia"))), "11e60398", "png: Adler-32 of Wikipedia")
end sub

function T_U32Hex(halves as object) as string
    return CastleHex([halves[0] >> 8, halves[0] and 255, halves[1] >> 8, halves[1] and 255])
end function
