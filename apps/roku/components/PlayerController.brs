' Executes CastleModel effects on SceneGraph nodes and feeds player events back.
' Runs on the render thread; every call here is short.

sub init()
    t = CastleTokens()
    m.top.findNode("backdrop").color = t.color.background
    m.video = m.top.findNode("video")
    m.photo = m.top.findNode("photo")
    m.audioCard = m.top.findNode("audioCard")
    m.art = m.top.findNode("art")
    m.slideTimer = m.top.findNode("slideTimer")
    m.tick = m.top.findNode("tick")
    m.audioTitle = UiLabel(m.audioCard, "", "tvTitle", "onSurface", 196, 840, 1528)
    m.audioTitle.horizAlign = "center"

    di = CreateObject("roDeviceInfo")
    m.model = CastleModel(CastleCapabilities(di))
    m.model.captionsOn = LCase(di.GetCaptionsMode()) = "on"
    m.token = 0
    m.videoArmed = false
    m.audioList = []
    m.slide = { startedAt: 0, remainingMs: 0, running: false }
    m.queueSig = "-"

    m.video.notificationInterval = 1
    m.video.observeField("state", "onVideoState")
    m.video.observeField("position", "onVideoPosition")
    m.video.observeField("availableAudioTracks", "onAudioTracks")
    m.photo.observeField("loadStatus", "onPhotoStatus")
    m.slideTimer.observeField("fire", "onSlideEnd")
    m.tick.observeField("fire", "onTick")
    publish(true)
end sub

sub onBootId()
    m.model.bootId = m.top.bootId
    publish(true)
end sub

' ---- commands -----------------------------------------------------------------

' req: { senderId, json } from CrpServerTask (already schema-validated).
' Returns { status, json } for the HTTP response.
function applyRemote(req as object) as object
    c = ParseJson(req.json)
    if not CastleIsObject(c) then return { status: 400, json: CrpErrorJson(CrpBad("", "Body is not valid JSON.")) }
    now = CastleNowMs()
    r = CastleModelApply(m.model, c, req.senderId, now)
    if r.err <> invalid then return { status: r.err.status, json: CrpErrorJson(r.err) }
    runEffects(r.effects)
    publish(true)
    return { status: 200, json: FormatJson({ "id": c["id"], "ok": true, "status": CastleModelStatus(m.model, now) }) }
end function

' Remote-control actions on the TV: same rules, the controller is unchanged.
function applyLocal(c as object) as boolean
    c["id"] = "local"
    r = CastleModelApply(m.model, c, invalid, CastleNowMs())
    if r.err <> invalid then return false
    runEffects(r.effects)
    publish(true)
    return true
end function

sub runEffects(effects as object)
    for each e in effects
        if e.op = "start"
            startItem(e)
        else if e.op = "play"
            if isImage() then resumeSlide() else m.video.control = "resume"
        else if e.op = "pause"
            if isImage() then pauseSlide() else m.video.control = "pause"
        else if e.op = "stop" or e.op = "end"
            stopAll()
        else if e.op = "seek"
            if isImage() then seekSlide(e.positionMs) else m.video.seek = e.positionMs / 1000
        else if e.op = "textTrack"
            applyTextTrack()
        else if e.op = "audioTrack"
            ids = CastleAudioTrackIds(m.audioList)
            for i = 0 to ids.Count() - 1
                if ids[i] = e.trackId then m.video.audioTrack = m.audioList[i].Track
            end for
        end if
    end for
end sub

function currentItem() as dynamic
    return CastleModelItem(m.model)
end function

function isImage() as boolean
    item = currentItem()
    return item <> invalid and item["kind"] = "image"
end function

sub stopAll()
    m.token = m.model.token
    m.slideTimer.control = "stop"
    m.slide.running = false
    m.tick.control = "stop"
    m.video.control = "stop"
    m.video.visible = false
    m.photo.visible = false
    m.audioCard.visible = false
end sub

sub startItem(e as object)
    item = m.model.queue[e.index]
    m.token = e.token
    m.slideTimer.control = "stop"
    m.slide.running = false
    m.videoArmed = false
    m.audioList = []

    if item["kind"] = "image"
        m.video.control = "stop"
        m.video.visible = false
        m.audioCard.visible = false
        m.photo.visible = true
        m.photo.uri = ""
        m.photo.uri = item["url"]
        m.slide.remainingMs = m.model.durationMs - e.positionMs
        if m.slide.remainingMs < 0 then m.slide.remainingMs = 0
        m.tick.control = "start"
        return
    end if

    m.tick.control = "stop"
    m.photo.visible = false
    content = CreateObject("roSGNode", "ContentNode")
    content.setFields(CastleContentFields(item, e.positionMs))
    m.video.content = content
    if item["kind"] = "audio"
        m.video.visible = false
        m.audioCard.visible = true
        m.art.uri = ""
        if CrpIsUrl(item["artworkUrl"]) then m.art.uri = item["artworkUrl"]
        UiText(m.audioTitle, item["title"])
    else
        m.audioCard.visible = false
        m.video.visible = true
    end if
    m.video.control = "play"
    applyTextTrack()
end sub

sub applyTextTrack()
    url = CastleTextTrackUrl(currentItem(), m.model.textTrackId)
    if url <> ""
        m.video.subtitleTrack = url
        m.video.globalCaptionMode = "On"
    else if m.model.textTrackId = invalid and m.video.content <> invalid
        tracks = m.video.content.subtitleTracks
        if tracks <> invalid and tracks.Count() > 0 then m.video.globalCaptionMode = "Off"
    end if
end sub

' ---- video events --------------------------------------------------------------

sub onVideoState()
    if isImage() then return
    s = m.video.state
    now = CastleNowMs()
    changed = false
    if s = "buffering"
        m.videoArmed = true
        changed = CastleModelPlayerState(m.model, m.token, "buffering", now)
    else if s = "playing"
        m.videoArmed = true
        if not m.model.autoplay
            ' Started with autoplay false, or paused while buffering: hold it.
            m.video.control = "pause"
        else
            changed = CastleModelPlayerState(m.model, m.token, "playing", now)
        end if
    else if s = "paused"
        changed = CastleModelPlayerState(m.model, m.token, "paused", now)
    else if s = "finished"
        if m.videoArmed
            m.videoArmed = false
            runEffects(CastleModelPlayerEnded(m.model, m.token, now))
            changed = true
        end if
    else if s = "error"
        e = CastleMapVideoError(m.video.errorCode, m.video.errorStr, m.video.errorInfo)
        print "castle: playback error "; m.video.errorCode; " "; m.video.errorStr
        changed = CastleModelPlayerError(m.model, m.token, e.code, e.message, now)
    end if
    if changed then publish(true)
end sub

sub onVideoPosition()
    if isImage() then return
    dur = -1
    if m.video.duration <> invalid and m.video.duration > 0 then dur = Int(m.video.duration * 1000)
    bumped = CastleModelProgress(m.model, m.token, Int(m.video.position * 1000), dur, CastleNowMs())
    publish(bumped)
end sub

sub onAudioTracks()
    m.audioList = m.video.availableAudioTracks
    CastleModelSetAudioTracks(m.model, CastleAudioTrackIds(m.audioList))
end sub

' ---- slideshow ----------------------------------------------------------------------

sub onPhotoStatus()
    if not isImage() then return
    s = m.photo.loadStatus
    now = CastleNowMs()
    if s = "ready"
        if m.model.state <> "loading" then return
        if not m.model.autoplay
            CastleModelPlayerState(m.model, m.token, "paused", now)
        else
            CastleModelPlayerState(m.model, m.token, "playing", now)
            resumeSlide()
        end if
        publish(true)
    else if s = "failed"
        if CastleModelPlayerError(m.model, m.token, "network", "The TV couldn't load this photo.", now) then publish(true)
    end if
end sub

sub resumeSlide()
    if m.slide.running then return
    if m.slide.remainingMs <= 0 then m.slide.remainingMs = 1
    m.slide.startedAt = CastleNowMs()
    m.slide.running = true
    m.slideTimer.duration = m.slide.remainingMs / 1000
    m.slideTimer.control = "start"
end sub

sub pauseSlide()
    if not m.slide.running then return
    m.slideTimer.control = "stop"
    m.slide.remainingMs = m.slide.remainingMs - (CastleNowMs() - m.slide.startedAt)
    m.slide.running = false
end sub

sub seekSlide(positionMs as integer)
    wasRunning = m.slide.running
    m.slideTimer.control = "stop"
    m.slide.running = false
    m.slide.remainingMs = m.model.durationMs - positionMs
    if wasRunning then resumeSlide()
end sub

sub onSlideEnd()
    if not isImage() then return
    m.slide.running = false
    runEffects(CastleModelPlayerEnded(m.model, m.token, CastleNowMs()))
    publish(true)
end sub

' Image position for status, once a second.
sub onTick()
    if not isImage() or m.model.durationMs = invalid then return
    elapsed = m.model.durationMs - m.slide.remainingMs
    if m.slide.running then elapsed = elapsed + (CastleNowMs() - m.slide.startedAt)
    if elapsed > m.model.durationMs then elapsed = m.model.durationMs
    publish(CastleModelProgress(m.model, m.token, elapsed, -1, CastleNowMs()))
end sub

' ---- output ----------------------------------------------------------------------------

' Sends status to the server when seq changed; the view updates every call.
sub publish(full as boolean)
    md = m.model
    if full
        m.top.status = { seq: md.seq, json: FormatJson(CastleModelStatus(md, CastleNowMs())) }
        sig = ""
        if md.index <> invalid then sig = md.index.ToStr()
        q = []
        for each it in md.queue
            q.Push({ id: it["id"], title: it["title"], kind: it["kind"] })
            sig = sig + "|" + it["id"]
        end for
        if sig <> m.queueSig
            m.queueSig = sig
            m.top.queueView = q
        end if
    end if
    item = currentItem()
    v = {
        state: md.state,
        positionMs: md.positionMs,
        durationMs: md.durationMs,
        live: md.live,
        index: md.index,
        count: md.queue.Count(),
        repeat: md.repeat,
        textTrackId: md.textTrackId,
        error: md.error,
        title: "",
        subtitle: "",
        kind: "",
        textTracks: []
    }
    if item <> invalid
        v.title = item["title"]
        if CastleIsString(item["subtitle"]) then v.subtitle = item["subtitle"]
        v.kind = item["kind"]
        tracks = item["textTracks"]
        if CastleIsArray(tracks)
            for each tr in tracks
                label = tr["label"]
                if not CastleIsString(label) then label = tr["language"]
                v.textTracks.Push({ id: tr["id"], label: label })
            end for
        end if
    end if
    m.top.view = v
end sub
