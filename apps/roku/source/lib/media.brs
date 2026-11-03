' MediaItem -> Video ContentNode fields, and Video errors -> PlaybackError.

' Roku streamFormat for an item; "" lets the player detect it.
function CastleStreamFormat(item as object) as string
    f = item["format"]
    if f = "hls" then return "hls"
    if f = "dash" then return "dash"
    c = item["container"]
    if c = "mp4" or c = "mov" then return "mp4"
    if c = "mkv" or c = "webm" then return "mkv"
    if c = "mp3" then return "mp3"
    if c = "flac" then return "flac"
    return ""
end function

' Fields for a ContentNode (setFields). Request headers use the allowlist
' even though validation already enforced it.
function CastleContentFields(item as object, positionMs as dynamic) as object
    f = {
        url: item["url"],
        title: item["title"],
        streamFormat: CastleStreamFormat(item),
        live: item["live"] = true,
        playStart: 0
    }
    if positionMs <> invalid and positionMs > 0 then f.playStart = positionMs / 1000
    if CastleIsString(item["subtitle"]) then f.secondaryTitle = item["subtitle"]
    if CrpIsUrl(item["artworkUrl"]) then f.hdPosterUrl = item["artworkUrl"]
    headers = []
    h = item["headers"]
    if CastleIsObject(h)
        for each name in ["Referer", "User-Agent", "Origin", "Cookie"]
            for each k in h.Keys()
                if k = name and CastleIsString(h[k]) then headers.Push(name + ": " + CastleSsdpSafe(h[k]))
            end for
        end for
    end if
    if headers.Count() > 0 then f.httpHeaders = headers
    tracks = []
    tt = item["textTracks"]
    if CastleIsArray(tt)
        for each t in tt
            label = t["label"]
            if not CastleIsString(label) then label = t["language"]
            tracks.Push({ Language: t["language"], TrackName: t["url"], Description: label })
        end for
    end if
    if tracks.Count() > 0 then f.subtitleTracks = tracks
    return f
end function

' The subtitle TrackName (URL) for a CRP text track id, or "" if unknown.
function CastleTextTrackUrl(item as dynamic, trackId as dynamic) as string
    if item = invalid or not CastleIsString(trackId) then return ""
    tt = item["textTracks"]
    if not CastleIsArray(tt) then return ""
    for each t in tt
        if t["id"] = trackId then return t["url"]
    end for
    return ""
end function

' Audio track ids offered to senders: the language code, or "a<n>" when a
' track has none or it repeats.
function CastleAudioTrackIds(available as dynamic) as object
    ids = []
    if not CastleIsArray(available) then return ids
    for i = 0 to available.Count() - 1
        t = available[i]
        lang = ""
        if CastleIsObject(t) and CastleIsString(t["Language"]) then lang = LCase(t["Language"])
        id = lang
        if not CrpIsId(id) or CastleContains(ids, id) then id = "a" + (i + 1).ToStr()
        ids.Push(id)
    end for
    return ids
end function

function CastlePlaybackMessage(code as string) as string
    messages = {
        network: "The TV couldn't reach the video. Check that the phone and TV are on the same Wi-Fi.",
        http_403: "The server refused this video. It may need a sign-in that Castle can't pass on.",
        http_404: "The video is no longer at that address.",
        timeout: "The video took too long to start.",
        unsupported_format: "This TV can't play this format.",
        decode: "This TV couldn't decode the video.",
        drm: "This video is protected and can only play in its own app.",
        unknown: "Playback failed."
    }
    msg = messages[code]
    if msg = invalid then return messages.unknown
    return msg
end function

' Video.errorCode, errorStr and errorInfo -> { code, message }.
' Roku codes: 0 network, -1 HTTP, -2 timeout, -3 unknown, -4 no stream,
' -5 unknown or unsupported media, -6 DRM.
function CastleMapVideoError(errorCode as integer, errorStr as dynamic, errorInfo as dynamic) as object
    text = ""
    if CastleIsString(errorStr) then text = LCase(errorStr)
    if CastleIsObject(errorInfo)
        for each k in ["category", "errmsg", "dbgmsg"]
            v = errorInfo[k]
            if CastleIsString(v) then text = text + " " + LCase(v)
        end for
    end if
    code = "unknown"
    if errorCode = 0
        code = "network"
    else if errorCode = -1
        code = "network"
        if Instr(1, text, "403") > 0 or Instr(1, text, "401") > 0 then code = "http_403"
        if Instr(1, text, "404") > 0 or Instr(1, text, "410") > 0 then code = "http_404"
    else if errorCode = -2
        code = "timeout"
    else if errorCode = -4
        code = "unsupported_format"
    else if errorCode = -5
        code = "unsupported_format"
        if Instr(1, text, "decod") > 0 then code = "decode"
    else if errorCode = -6
        code = "drm"
    end if
    if code = "unknown" and Instr(1, text, "drm") > 0 then code = "drm"
    return { code: code, message: CastlePlaybackMessage(code) }
end function
