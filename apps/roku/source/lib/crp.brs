' CRP v1 message validation, written by hand against
' packages/contracts/schema/crp-v1.schema.json. Validators return invalid when
' the value is valid, else an error { status, code, message, field }.

function CrpCommandTypes() as object
    return ["load", "play", "pause", "stop", "seek", "next", "previous", "jump", "queueAdd", "queueRemove", "queueMove", "setRepeat", "setTextTrack", "setAudioTrack", "setVolume"]
end function

function CrpErr(status as integer, code as string, message as string, field as dynamic) as object
    return { status: status, code: code, message: message, field: field }
end function

function CrpBad(field as string, message as string) as object
    return CrpErr(400, "bad_request", message, field)
end function

function CrpErrorJson(e as object) as string
    body = { "code": e.code, "message": e.message }
    if e.field <> invalid and e.field <> "" then body["field"] = e.field
    return FormatJson({ "error": body })
end function

' ---- primitives -------------------------------------------------------------

function CrpIsId(v as dynamic) as boolean
    if not CastleIsString(v) then return false
    n = Len(v)
    if n < 1 or n > 64 then return false
    g = GetGlobalAA()
    if g.crpIdRe = invalid then g.crpIdRe = CreateObject("roRegex", "^[A-Za-z0-9._:-]+$", "")
    return g.crpIdRe.IsMatch(v)
end function

function CrpIsUrl(v as dynamic) as boolean
    if not CastleIsString(v) then return false
    if Len(v) > 2048 then return false
    return CastleStartsWith(v, "http://") or CastleStartsWith(v, "https://")
end function

function CrpIsMillis(v as dynamic) as boolean
    return CastleIsInteger(v) and v >= 0
end function

function CrpStrLen(v as dynamic, minLen as integer, maxLen as integer) as boolean
    if not CastleIsString(v) then return false
    n = Len(v)
    return n >= minLen and n <= maxLen
end function

' Required properties exist (null counts as present, as in JSON Schema).
function CrpMissing(o as object, names as object, base as string) as dynamic
    for each n in names
        if not o.DoesExist(n) then return CrpBad(base + n, base + n + " is required.")
    end for
    return invalid
end function

function CrpPrefix(base as string) as string
    if base = "" then return ""
    return base + "."
end function

' ---- media ------------------------------------------------------------------

function CrpValidateTextTrack(t as dynamic, path as string) as dynamic
    if not CastleIsObject(t) then return CrpBad(path, path + " must be an object.")
    p = path + "."
    e = CrpMissing(t, ["id", "url", "language", "format"], p)
    if e <> invalid then return e
    if not CrpIsId(t["id"]) then return CrpBad(p + "id", p + "id must be 1-64 characters of A-Z a-z 0-9 . _ : -")
    if not CrpIsUrl(t["url"]) then return CrpBad(p + "url", p + "url must be an http or https URL.")
    if not CrpStrLen(t["language"], 2, 35) then return CrpBad(p + "language", p + "language must be 2-35 characters.")
    if t.DoesExist("label") and not CrpStrLen(t["label"], 0, 100) then return CrpBad(p + "label", p + "label must be at most 100 characters.")
    if not CastleContains(["webvtt", "srt", "ttml"], t["format"]) then return CrpBad(p + "format", p + "format must be webvtt, srt or ttml.")
    return invalid
end function

function CrpValidateMediaItem(it as dynamic, path as string) as dynamic
    if not CastleIsObject(it) then return CrpBad(path, path + " must be an object.")
    p = CrpPrefix(path)
    e = CrpMissing(it, ["id", "url", "kind", "format", "title"], p)
    if e <> invalid then return e
    if not CrpIsId(it["id"]) then return CrpBad(p + "id", p + "id must be 1-64 characters of A-Z a-z 0-9 . _ : -")
    if not CrpIsUrl(it["url"]) then return CrpBad(p + "url", p + "url must be an http or https URL of at most 2048 characters.")
    if not CastleContains(["video", "audio", "image"], it["kind"]) then return CrpBad(p + "kind", p + "kind must be video, audio or image.")
    if not CastleContains(["hls", "dash", "progressive"], it["format"]) then return CrpBad(p + "format", p + "format must be hls, dash or progressive.")
    if it.DoesExist("container")
        if not CastleContains(["mp4", "mov", "mkv", "webm", "ts", "mp3", "aac", "flac", "wav", "jpeg", "png", "gif", "heic"], it["container"]) then return CrpBad(p + "container", p + "container is not a known container.")
    else if it["format"] = "progressive"
        return CrpBad(p + "container", p + "container is required for progressive items.")
    end if
    if it.DoesExist("mimeType") and not CrpStrLen(it["mimeType"], 0, 127) then return CrpBad(p + "mimeType", p + "mimeType must be at most 127 characters.")
    if not CrpStrLen(it["title"], 1, 200) then return CrpBad(p + "title", p + "title must be 1-200 characters.")
    if it.DoesExist("subtitle") and not CrpStrLen(it["subtitle"], 0, 200) then return CrpBad(p + "subtitle", p + "subtitle must be at most 200 characters.")
    if it.DoesExist("artworkUrl") and not CrpIsUrl(it["artworkUrl"]) then return CrpBad(p + "artworkUrl", p + "artworkUrl must be an http or https URL.")
    if it.DoesExist("durationMs")
        d = it["durationMs"]
        if not CastleIsNull(d) and not CrpIsMillis(d) then return CrpBad(p + "durationMs", p + "durationMs must be a non-negative integer or null.")
    end if
    if it.DoesExist("live") and not CastleIsBool(it["live"]) then return CrpBad(p + "live", p + "live must be true or false.")
    if it.DoesExist("imageDurationMs")
        v = it["imageDurationMs"]
        if not CastleIsInteger(v) or v < 1000 or v > 600000 then return CrpBad(p + "imageDurationMs", p + "imageDurationMs must be 1000-600000.")
    end if
    if it.DoesExist("headers")
        h = it["headers"]
        if not CastleIsObject(h) then return CrpBad(p + "headers", p + "headers must be an object.")
        for each k in h.Keys()
            if not CastleContains(["Referer", "User-Agent", "Origin", "Cookie"], k) then return CrpBad(p + "headers." + k, "Only Referer, User-Agent, Origin and Cookie headers are allowed.")
            if not CrpStrLen(h[k], 0, 4096) then return CrpBad(p + "headers." + k, p + "headers." + k + " must be a string of at most 4096 characters.")
        end for
    end if
    if it.DoesExist("textTracks")
        tt = it["textTracks"]
        if not CastleIsArray(tt) or tt.Count() > 32 then return CrpBad(p + "textTracks", p + "textTracks must be an array of at most 32 tracks.")
        for i = 0 to tt.Count() - 1
            e = CrpValidateTextTrack(tt[i], p + "textTracks[" + i.ToStr() + "]")
            if e <> invalid then return e
        end for
    end if
    if it.DoesExist("origin") and not CastleContains(["local", "web", "network"], it["origin"]) then return CrpBad(p + "origin", p + "origin must be local, web or network.")
    return invalid
end function

function CrpValidateItems(items as dynamic, field as string) as dynamic
    if not CastleIsArray(items) or items.Count() < 1 or items.Count() > 200 then return CrpBad(field, field + " must be an array of 1-200 items.")
    for i = 0 to items.Count() - 1
        e = CrpValidateMediaItem(items[i], field + "[" + i.ToStr() + "]")
        if e <> invalid then return e
    end for
    return invalid
end function

' 415 when this receiver cannot play an otherwise valid item.
function CrpCheckSupport(items as object, field as string, caps as object) as dynamic
    for i = 0 to items.Count() - 1
        it = items[i]
        at = field + "[" + i.ToStr() + "]"
        if not CastleContains(caps["kinds"], it["kind"]) then return CrpErr(415, "unsupported_media", "This TV can't show " + it["kind"] + ".", at + ".kind")
        if not CastleContains(caps["formats"], it["format"]) then return CrpErr(415, "unsupported_media", "This TV can't play " + UCase(it["format"]) + ".", at + ".format")
        if it.DoesExist("container") and not CastleContains(caps["containers"], it["container"]) then return CrpErr(415, "unsupported_media", "This TV can't play " + UCase(it["container"]) + " files.", at + ".container")
        if it.DoesExist("headers") and not caps["requestHeaders"] then return CrpErr(415, "unsupported_media", "This TV can't send request headers.", at + ".headers")
        if it.DoesExist("textTracks")
            tt = it["textTracks"]
            for j = 0 to tt.Count() - 1
                if not CastleContains(caps["textTrackFormats"], tt[j]["format"]) then return CrpErr(415, "unsupported_media", "This TV can't show " + UCase(tt[j]["format"]) + " subtitles.", at + ".textTracks[" + j.ToStr() + "].format")
            end for
        end if
    end for
    return invalid
end function

' ---- commands -----------------------------------------------------------------

' Schema validation of a Command. Unknown types are 400 unsupported_command,
' checked before anything else (crp-v1.md Versioning).
function CrpValidateCommand(c as dynamic) as dynamic
    if not CastleIsObject(c) then return CrpBad("", "Body must be a JSON object.")
    t = c["type"]
    if CastleIsString(t) and not CastleContains(CrpCommandTypes(), t) then return CrpErr(400, "unsupported_command", "Unknown command type " + t + ".", "type")
    e = CrpMissing(c, ["id", "type"], "")
    if e <> invalid then return e
    if not CrpIsId(c["id"]) then return CrpBad("id", "id must be 1-64 characters of A-Z a-z 0-9 . _ : -")
    if not CastleIsString(t) then return CrpBad("type", "type must be a string.")

    if t = "load"
        e = CrpMissing(c, ["items"], "")
        if e = invalid then e = CrpValidateItems(c["items"], "items")
        if e <> invalid then return e
        if c.DoesExist("startIndex") and not (CastleIsInteger(c["startIndex"]) and c["startIndex"] >= 0) then return CrpBad("startIndex", "startIndex must be a non-negative integer.")
        if c.DoesExist("startPositionMs") and not CrpIsMillis(c["startPositionMs"]) then return CrpBad("startPositionMs", "startPositionMs must be a non-negative integer.")
        if c.DoesExist("autoplay") and not CastleIsBool(c["autoplay"]) then return CrpBad("autoplay", "autoplay must be true or false.")
    else if t = "seek"
        hasPos = c.DoesExist("positionMs")
        hasDelta = c.DoesExist("deltaMs")
        if hasPos = hasDelta then return CrpBad("positionMs", "seek needs exactly one of positionMs or deltaMs.")
        if hasPos and not CrpIsMillis(c["positionMs"]) then return CrpBad("positionMs", "positionMs must be a non-negative integer.")
        if hasDelta and not CastleIsInteger(c["deltaMs"]) then return CrpBad("deltaMs", "deltaMs must be an integer.")
    else if t = "jump"
        if not CrpIsId(c["itemId"]) then return CrpBad("itemId", "jump needs an itemId.")
    else if t = "queueAdd"
        e = CrpMissing(c, ["items"], "")
        if e = invalid then e = CrpValidateItems(c["items"], "items")
        if e <> invalid then return e
        if c.DoesExist("position") and not CastleContains(["end", "next"], c["position"]) then return CrpBad("position", "position must be end or next.")
    else if t = "queueRemove"
        ids = c["itemIds"]
        if not CastleIsArray(ids) or ids.Count() < 1 then return CrpBad("itemIds", "itemIds must be a non-empty array.")
        for i = 0 to ids.Count() - 1
            if not CrpIsId(ids[i]) then return CrpBad("itemIds[" + i.ToStr() + "]", "itemIds must hold item ids.")
        end for
    else if t = "queueMove"
        if not CrpIsId(c["itemId"]) then return CrpBad("itemId", "queueMove needs an itemId.")
        if not (CastleIsInteger(c["toIndex"]) and c["toIndex"] >= 0) then return CrpBad("toIndex", "toIndex must be a non-negative integer.")
    else if t = "setRepeat"
        if not CastleContains(["off", "one", "all"], c["mode"]) then return CrpBad("mode", "mode must be off, one or all.")
    else if t = "setTextTrack"
        if not c.DoesExist("trackId") then return CrpBad("trackId", "trackId is required; use null to hide subtitles.")
        if not CastleIsNull(c["trackId"]) and not CrpIsId(c["trackId"]) then return CrpBad("trackId", "trackId must be a track id or null.")
    else if t = "setAudioTrack"
        if not CrpIsId(c["trackId"]) then return CrpBad("trackId", "setAudioTrack needs a trackId.")
    else if t = "setVolume"
        lv = c["level"]
        if not CastleIsNumber(lv) or lv < 0 or lv > 1 then return CrpBad("level", "level must be a number from 0 to 1.")
    end if
    return invalid
end function

' Command checks that depend on this receiver's capabilities, after the schema.
function CrpCheckCommandSupport(c as object, caps as object) as dynamic
    t = c["type"]
    if t = "setVolume" and not caps["volume"] then return CrpErr(400, "unsupported_command", "This TV doesn't let Castle change the volume.", "type")
    if t = "load" or t = "queueAdd" then return CrpCheckSupport(c["items"], "items", caps)
    return invalid
end function

' ---- pairing ------------------------------------------------------------------

function CrpValidateSender(b as dynamic) as dynamic
    if not CastleIsObject(b) then return CrpBad("", "Body must be a JSON object.")
    e = CrpMissing(b, ["senderId", "senderName", "platform"], "")
    if e <> invalid then return e
    if not CrpIsId(b["senderId"]) then return CrpBad("senderId", "senderId must be 1-64 characters of A-Z a-z 0-9 . _ : -")
    if not CrpStrLen(b["senderName"], 1, 100) then return CrpBad("senderName", "senderName must be 1-100 characters.")
    if not CastleContains(["android", "ios", "ipados", "roku", "web", "desktop", "other"], b["platform"]) then return CrpBad("platform", "platform is not a known platform.")
    return invalid
end function

function CrpValidatePairStart(b as dynamic) as dynamic
    return CrpValidateSender(b)
end function

function CrpValidatePairConfirm(b as dynamic) as dynamic
    e = CrpValidateSender(b)
    if e <> invalid then return e
    hasCode = b.DoesExist("code")
    hasPin = b.DoesExist("pin")
    if hasCode and hasPin then return CrpBad("code", "Send either a PIN or a code, not both.")
    if hasCode
        if not CrockfordIsCode(b["code"]) then return CrpBad("code", "code must be 10 Crockford base32 characters.")
        return invalid
    end if
    if not b.DoesExist("pairingId") or not b.DoesExist("pin") then return CrpBad("pin", "pair/confirm needs pairingId and pin, or code.")
    if not CrpIsId(b["pairingId"]) then return CrpBad("pairingId", "pairingId is not a pairing id.")
    p = b["pin"]
    if not CastleIsString(p) or Len(p) <> 4 or CastleParseDigits(p, 4) = invalid then return CrpBad("pin", "pin must be 4 digits.")
    return invalid
end function

' ---- status query ---------------------------------------------------------------

' GET /status query: { since: LongInteger or invalid, waitMs } or an error.
function CrpStatusQuery(query as object) as object
    since = invalid
    waitMs = 0
    if query.DoesExist("since")
        since = CastleParseDigits(query["since"], 15)
        if since = invalid then return { error: CrpBad("since", "since must be a non-negative integer.") }
    end if
    if query.DoesExist("waitMs")
        w = CastleParseDigits(query["waitMs"], 9)
        if w = invalid then return { error: CrpBad("waitMs", "waitMs must be a non-negative integer.") }
        if w > 25000 then w = 25000
        waitMs = w
    end if
    return { error: invalid, since: since, waitMs: waitMs }
end function

' ---- info -----------------------------------------------------------------------

' facts: { id, name, model, appVersion, caps, nowMs, bootId (optional) }
function CrpInfoJson(facts as object) as string
    info = {
        "protocol": "crp",
        "versions": [1],
        "receiver": { "id": facts.id, "name": facts.name, "platform": "roku", "model": facts.model, "appVersion": facts.appVersion },
        "capabilities": facts.caps,
        "pairing": { "required": true, "methods": ["pin", "code"] },
        "serverTime": facts.nowMs
    }
    if CastleIsString(facts.bootId) and facts.bootId <> "" then info["bootId"] = facts.bootId
    return FormatJson(info)
end function

'"b-" and 12 hex digits, new each time the channel starts (crp-v1.md §5).
function CrpBootId(randomHex as string) as string
    return "b-" + Left(randomHex, 12)
end function

' Receiver ids match the schema Id pattern: "rk-" plus the serial's safe characters.
function CrpReceiverId(serial as string) as string
    s = ""
    allowed = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._:-"
    for i = 1 to Len(serial)
        ch = Mid(serial, i, 1)
        if Instr(1, allowed, ch) > 0 then s = s + ch
    end for
    if s = "" then s = "unknown"
    return Left("rk-" + s, 64)
end function

function CrpPairUrl(receiverId as string, host as string, port as integer, code as string, name as string) as string
    return "castle://pair?r=" + CastleUriEncode(receiverId) + "&h=" + CastleUriEncode(host) + "&p=" + port.ToStr() + "&c=" + CastleUriEncode(code) + "&n=" + CastleUriEncode(name)
end function
