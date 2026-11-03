' Device APIs used by the Task threads: randomness, SHA-256, HMAC, network
' address, capabilities and identity. Needs Roku OS (not the brs interpreter).

function CastleBytesFromString(s as string) as object
    ba = CreateObject("roByteArray")
    ba.FromAsciiString(s)
    return ba
end function

function CastleSha256Hex(ba as object) as string
    d = CreateObject("roEVPDigest")
    d.Setup("sha256")
    return LCase(d.Process(ba))
end function

' 64 hex digits from the system UUID generator, hashed together.
function CastleRandomHex() as string
    di = CreateObject("roDeviceInfo")
    seed = di.GetRandomUUID() + di.GetRandomUUID() + di.GetRandomUUID() + CastleNowMs().ToStr() + Rnd(1000000).ToStr()
    return CastleSha256Hex(CastleBytesFromString(seed))
end function

' keyBytes: array of byte values. Returns lowercase hex, or "" on failure.
function CastleHmacSha256Hex(keyBytes as object, message as string) as string
    key = CreateObject("roByteArray")
    for each b in keyBytes
        key.Push(b)
    end for
    h = CreateObject("roHMAC")
    if h.Setup("sha256", key) <> 0 then return ""
    result = h.Process(CastleBytesFromString(message))
    if result = invalid then return ""
    return LCase(result.ToHexString())
end function

function CastleLocalIp(di as object) as string
    ips = di.GetIPAddrs()
    if ips = invalid then return ""
    for each k in ["eth0", "eth1", "wlan0"]
        v = ips[k]
        if CastleIsString(v) and v <> "" then return v
    end for
    for each k in ips
        v = ips[k]
        if CastleIsString(v) and v <> "" then return v
    end for
    return ""
end function

function CastleCanDecodeVideo(di as object, codec as string) as boolean
    r = di.CanDecodeVideo({ Codec: codec })
    return CastleIsObject(r) and r.result = true
end function

function CastleCanDecodeAudio(di as object, codec as string) as boolean
    r = di.CanDecodeAudio({ Codec: codec })
    return CastleIsObject(r) and r.result = true
end function

function CastleMaxVideoHeight(di as object) as integer
    mode = di.GetVideoMode()
    digits = ""
    if CastleIsString(mode)
        for i = 1 to Len(mode)
            ch = Mid(mode, i, 1)
            if ch < "0" or ch > "9" then exit for
            digits = digits + ch
        end for
    end if
    if digits <> "" then return digits.ToInt()
    ui = di.GetUIResolution()
    if CastleIsObject(ui) and ui.height <> invalid then return ui.height
    return 1080
end function

' CRP Capabilities from what this model reports it can decode.
function CastleCapabilities(di as object) as object
    video = []
    for each pair in [["h264", "mpeg4 avc"], ["hevc", "hevc"], ["vp9", "vp9"], ["av1", "av1"], ["mpeg2", "mpeg2"]]
        if CastleCanDecodeVideo(di, pair[1]) then video.Push(pair[0])
    end for
    audio = []
    for each codec in ["aac", "ac3", "eac3", "mp3", "flac", "alac", "opus", "vorbis", "lpcm"]
        if CastleCanDecodeAudio(di, codec) then audio.Push(codec)
    end for
    containers = ["mp4", "mov", "mkv", "ts"]
    if CastleContains(audio, "mp3") then containers.Push("mp3")
    if CastleContains(audio, "aac") then containers.Push("aac")
    if CastleContains(audio, "flac") then containers.Push("flac")
    if CastleContains(audio, "lpcm") then containers.Push("wav")
    containers.Append(["jpeg", "png", "gif"])
    return {
        "kinds": ["video", "audio", "image"],
        "formats": ["hls", "dash", "progressive"],
        "containers": containers,
        "videoCodecs": video,
        "audioCodecs": audio,
        "textTrackFormats": ["webvtt", "srt", "ttml"],
        "maxVideoHeight": CastleMaxVideoHeight(di),
        "queue": true,
        "seek": true,
        "volume": false,
        "requestHeaders": true
    }
end function

function CastleAppVersion() as string
    a = CreateObject("roAppInfo")
    return a.GetValue("major_version") + "." + a.GetValue("minor_version") + "." + a.GetValue("build_version")
end function

' { id, model, defaultName, appVersion, server }
function CastleReceiverFacts() as object
    di = CreateObject("roDeviceInfo")
    serial = di.GetDeviceUniqueId()
    if not CastleIsString(serial) or serial = "" then serial = di.GetChannelClientId()
    name = di.GetFriendlyName()
    if not CastleIsString(name) or name = "" then name = di.GetModelDisplayName()
    if not CastleIsString(name) or name = "" then name = "Roku TV"
    os = di.GetOSVersion()
    osText = "0.0"
    if CastleIsObject(os) and os.major <> invalid then osText = os.major + "." + os.minor
    appVersion = CastleAppVersion()
    return {
        id: CrpReceiverId(serial),
        model: di.GetModel(),
        defaultName: Left(name, 100),
        appVersion: appVersion,
        server: "Roku/" + osText + " UPnP/1.1 Castle/" + appVersion
    }
end function
