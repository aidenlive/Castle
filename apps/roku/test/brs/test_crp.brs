' Runs every fixture in packages/contracts/fixtures/messages.json whose type
' the receiver parses, through the hand-written validators.
sub TestCrpFixtures()
    doc = ParseJson(ReadAsciiFile("pkg:/fixtures/messages.json"))
    T_Ok(doc <> invalid, "fixtures: messages.json loaded")
    if doc = invalid then return
    counted = 0
    for each c in doc["cases"]
        t = c["type"]
        e = "skip"
        if t = "Command"
            e = CrpValidateCommand(c["message"])
        else if t = "MediaItem"
            e = CrpValidateMediaItem(c["message"], "")
        else if t = "PairConfirmRequest"
            e = CrpValidatePairConfirm(c["message"])
        else if t = "PairStartRequest"
            e = CrpValidatePairStart(c["message"])
        end if
        if not CastleIsString(e)
            counted = counted + 1
            if c["valid"]
                detail = ""
                if e <> invalid then detail = " (" + e.code + " " + T_Show(e.field) + ": " + e.message + ")"
                T_Ok(e = invalid, "fixture " + t + " accepts: " + c["name"] + detail)
            else
                T_Ok(e <> invalid, "fixture " + t + " rejects: " + c["name"])
            end if
        end if
    end for
    T_Ok(counted >= 29, "fixtures: at least 29 receiver-side cases ran (" + counted.ToStr() + ")")
end sub

function T_Item(id as string) as object
    return { "id": id, "url": "https://h/" + id + ".m3u8", "kind": "video", "format": "hls", "title": "T " + id }
end function

function T_Caps() as object
    return {
        "kinds": ["video", "audio", "image"], "formats": ["hls", "dash", "progressive"],
        "containers": ["mp4", "mov", "mkv", "ts", "mp3", "aac", "flac", "jpeg", "png", "gif"],
        "videoCodecs": ["h264"], "audioCodecs": ["aac"], "textTrackFormats": ["webvtt", "srt", "ttml"],
        "maxVideoHeight": 1080, "queue": true, "seek": true, "volume": false, "requestHeaders": true
    }
end function

sub TestCrpRules()
    e = CrpValidateCommand({ "id": "x", "type": "rewind" })
    T_Eq(e.code, "unsupported_command", "crp: unknown type is unsupported_command")
    T_Eq(e.status, 400, "crp: unknown type is 400")
    e = CrpValidateCommand({ "type": "rewind" })
    T_Eq(e.code, "unsupported_command", "crp: unknown type checked before required id")
    e = CrpValidateCommand({ "id": "x", "type": 5 })
    T_Eq(e.code, "bad_request", "crp: non-string type is bad_request")
    e = CrpValidateCommand(ParseJson("[1]"))
    T_Eq(e.code, "bad_request", "crp: array body is bad_request")

    e = CrpValidateCommand({ "id": "c", "type": "load", "items": [{ "id": "f", "url": "file:///x.mp4", "kind": "video", "format": "progressive", "container": "mp4", "title": "x" }] })
    T_Eq(e.field, "items[0].url", "crp: file URL names items[0].url")
    e = CrpValidateCommand({ "id": "c", "type": "load", "items": [T_Item("a"), { "id": "b", "url": "https://h/b", "kind": "video", "format": "hls", "title": "" }] })
    T_Eq(e.field, "items[1].title", "crp: empty title names items[1].title")
    it = T_Item("a")
    it["headers"] = { "Authorization": "x" }
    e = CrpValidateMediaItem(it, "items[0]")
    T_Eq(e.field, "items[0].headers.Authorization", "crp: disallowed header named")
    it = T_Item("a")
    it["headers"] = { "referer": "x" }
    T_Ok(CrpValidateMediaItem(it, "") <> invalid, "crp: header names are case-sensitive")
    it = T_Item("a")
    it["textTracks"] = [{ "id": "en", "url": "https://h/en.vtt", "language": "e", "format": "webvtt" }]
    e = CrpValidateMediaItem(it, "")
    T_Eq(e.field, "textTracks[0].language", "crp: short language rejected")
    it = T_Item("a")
    it["imageDurationMs"] = 999
    T_Ok(CrpValidateMediaItem(it, "") <> invalid, "crp: imageDurationMs under 1000 rejected")
    it = T_Item(String(65, "a"))
    T_Ok(CrpValidateMediaItem(it, "") <> invalid, "crp: 65-character id rejected")
    it = T_Item("a")
    it["url"] = "https://h/" + String(2040, "a")
    T_Ok(CrpValidateMediaItem(it, "") <> invalid, "crp: URL over 2048 characters rejected")
    it = T_Item("a")
    it["durationMs"] = invalid
    it["futureField"] = { "x": 1 }
    T_Ok(CrpValidateMediaItem(it, "") = invalid, "crp: null duration and unknown fields accepted")

    caps = T_Caps()
    webm = { "id": "w", "url": "http://h/w.webm", "kind": "video", "format": "progressive", "container": "webm", "title": "w" }
    e = CrpCheckCommandSupport({ "id": "c", "type": "load", "items": [T_Item("a"), webm] }, caps)
    T_Eq(e.status, 415, "crp: unsupported container is 415")
    T_Eq(e.field, "items[1].container", "crp: 415 names the container field")
    e = CrpCheckCommandSupport({ "id": "c", "type": "setVolume", "level": 0.5 }, caps)
    T_Eq(e.code, "unsupported_command", "crp: setVolume without volume capability")
    T_Ok(CrpCheckCommandSupport({ "id": "c", "type": "play" }, caps) = invalid, "crp: play needs no capability")

    e = CrpValidatePairConfirm({ "senderId": "a", "senderName": "A", "platform": "ios", "pairingId": "p-1" })
    T_Ok(e <> invalid, "crp: pairingId without pin rejected")
    e = CrpValidatePairConfirm({ "senderId": "a", "senderName": "A", "platform": "ios", "pairingId": "p-1", "code": "7K3M9QX2TA" })
    T_Ok(e = invalid, "crp: code with a stray pairingId accepted (schema oneOf)")
    e = CrpValidatePairConfirm({ "senderId": "a", "senderName": "A", "platform": "ios", "pairingId": "p-1", "pin": "04a7" })
    T_Ok(e <> invalid, "crp: non-digit PIN rejected")

    q = CrpStatusQuery({ "since": "41", "waitMs": "99999" })
    T_Eq(q.since, 41, "crp: since parsed")
    T_Eq(q.waitMs, 25000, "crp: waitMs clamped to 25000")
    q = CrpStatusQuery({})
    T_Ok(q.since = invalid and q.waitMs = 0, "crp: no query means immediate")
    q = CrpStatusQuery({ "since": "-1" })
    T_Eq(q.error.field, "since", "crp: negative since rejected")

    T_Eq(CrpErrorJson(CrpErr(415, "unsupported_media", "No.", "items[0].container")), "{""error"":{""code"":""unsupported_media"",""field"":""items[0].container"",""message"":""No.""}}", "crp: error body with field")
    T_Eq(CrpErrorJson(CrpErr(401, "unauthorized", "No.", invalid)), "{""error"":{""code"":""unauthorized"",""message"":""No.""}}", "crp: error body without field")

    T_Eq(CrpReceiverId("YJ00AB123456"), "rk-YJ00AB123456", "crp: receiver id from serial")
    T_Eq(CrpReceiverId("a b/c"), "rk-abc", "crp: receiver id keeps only Id characters")
    url = CrpPairUrl("rk-YJ00AB123456", "192.168.1.40", 47630, "7K3M9QX2TA", "Living Room")
    T_Eq(url, "castle://pair?r=rk-YJ00AB123456&h=192.168.1.40&p=47630&c=7K3M9QX2TA&n=Living%20Room", "crp: pair URL percent-encodes the name")

    info = CrpInfoJson({ id: "rk-1", name: "Den", model: "4802X", appVersion: "0.1.0", caps: caps, nowMs: 1793750400000& })
    print "SCHEMA Info " + info
end sub
