function T_Apply(md as object, c as object) as object
    return CastleModelApply(md, c, "and-1", 1793750400000&)
end function

function T_Ids(md as object) as string
    s = ""
    for each q in md.queue
        if s <> "" then s = s + ","
        s = s + q["id"]
    end for
    return s
end function

function T_Ops(effects as object) as string
    s = ""
    for each e in effects
        if s <> "" then s = s + ","
        s = s + e.op
    end for
    return s
end function

sub T_Schema(md as object, label as string)
    print "SCHEMA Status " + FormatJson(CastleModelStatus(md, 1793750400000&)) + " " + label
end sub

sub TestPlayer()
    now& = 1793750400000&
    md = CastleModel(T_Caps())
    T_Ok(CastleModelStatus(md, now)["bootId"] = invalid, "player: no bootId until one is set")
    md.bootId = CrpBootId("0123456789abcdef")
    T_Eq(CastleModelStatus(md, now)["bootId"], "b-0123456789ab", "player: status carries bootId")
    T_Schema(md, "idle")

    for each t in ["play", "pause"]
        r = T_Apply(md, { "id": "c", "type": t })
        T_Eq(r.err.status, 409, "player: " + t + " with nothing loaded is 409")
    end for
    r = T_Apply(md, { "id": "c", "type": "seek", "positionMs": 1 })
    T_Eq(r.err.code, "conflict", "player: seek with nothing loaded is conflict")
    r = T_Apply(md, { "id": "c", "type": "next" })
    T_Eq(r.err.status, 409, "player: next on empty queue is 409")
    r = T_Apply(md, { "id": "c", "type": "previous" })
    T_Eq(r.err.status, 409, "player: previous on empty queue is 409")
    T_Eq(md.seq, 0, "player: rejected commands do not bump seq")

    r = T_Apply(md, { "id": "c", "type": "load", "items": [T_Item("q1"), T_Item("q2")], "startIndex": 0 })
    T_Ok(r.err = invalid, "player: load accepted")
    T_Eq(T_Ops(r.effects), "start", "player: load starts the item")
    T_Eq(md.state, "loading", "player: load puts state in loading")
    T_Eq(md.seq, 1, "player: load bumps seq")
    T_Eq(md.controller, "and-1", "player: controller is the sender")
    T_Schema(md, "loading")

    r = T_Apply(md, { "id": "c", "type": "load", "items": [T_Item("x"), T_Item("x")] })
    T_Eq(r.err.status, 409, "player: duplicate ids within a load are 409")
    T_Eq(T_Ids(md), "q1,q2", "player: rejected load leaves the queue unchanged")
    r = T_Apply(md, { "id": "c", "type": "load", "items": [T_Item("a")], "startIndex": 3 })
    T_Eq(r.err.field, "startIndex", "player: startIndex past the end is bad_request")
    T_Eq(T_Ids(md), "q1,q2", "player: queue still unchanged")

    tok = md.token
    T_Ok(CastleModelPlayerState(md, tok, "buffering", now&), "player: buffering reported")
    T_Ok(CastleModelPlayerState(md, tok, "playing", now&), "player: playing reported")
    T_Ok(not CastleModelPlayerState(md, tok - 1, "paused", now&), "player: stale player events ignored")
    seq = md.seq
    T_Ok(not CastleModelProgress(md, tok, 500, 60000, now& + 500), "player: progress inside a second does not bump")
    T_Ok(CastleModelProgress(md, tok, 1500, 60000, now& + 1500), "player: progress bumps seq every second while playing")
    T_Eq(md.seq, seq + 1, "player: one bump")
    T_Eq(md.durationMs, 60000, "player: duration from the player")
    T_Schema(md, "playing")

    r = T_Apply(md, { "id": "c", "type": "pause" })
    T_Eq(md.state, "paused", "player: pause")
    T_Ok(not CastleModelProgress(md, md.token, 1600, 60000, now& + 9000), "player: no bumps while paused")
    r = T_Apply(md, { "id": "c", "type": "play" })
    T_Eq(md.state, "playing", "player: play resumes")

    r = T_Apply(md, { "id": "c", "type": "seek", "positionMs": 90000 })
    T_Eq(md.positionMs, 60000, "player: absolute seek clamped to duration")
    r = T_Apply(md, { "id": "c", "type": "seek", "deltaMs": -100000 })
    T_Eq(md.positionMs, 0, "player: relative seek clamped to 0")
    r = T_Apply(md, { "id": "c", "type": "seek", "deltaMs": 20000 })
    T_Eq(r.effects[0].positionMs, 20000, "player: relative seek effect")

    r = T_Apply(md, { "id": "c", "type": "queueAdd", "items": [T_Item("q3")], "position": "next" })
    T_Eq(T_Ids(md), "q1,q3,q2", "player: queueAdd next inserts after current")
    T_Eq(T_Ops(r.effects), "", "player: queueAdd does not interrupt")
    r = T_Apply(md, { "id": "c", "type": "queueAdd", "items": [T_Item("q2")] })
    T_Eq(r.err.status, 409, "player: queueAdd with a queued id is 409")
    r = T_Apply(md, { "id": "c", "type": "queueMove", "itemId": "q2", "toIndex": 1 })
    T_Eq(T_Ids(md), "q1,q2,q3", "player: queueMove reorders")
    T_Eq(md.index, 0, "player: current index follows the item")
    r = T_Apply(md, { "id": "c", "type": "queueMove", "itemId": "q1", "toIndex": 99 })
    T_Eq(T_Ids(md), "q2,q3,q1", "player: queueMove past the end goes last")
    T_Eq(md.index, 2, "player: index follows the moved current item")
    r = T_Apply(md, { "id": "c", "type": "queueMove", "itemId": "nope", "toIndex": 0 })
    T_Eq(r.err.status, 404, "player: queueMove unknown id is 404")
    T_Apply(md, { "id": "c", "type": "queueMove", "itemId": "q1", "toIndex": 0 })

    md.positionMs = 6000
    r = T_Apply(md, { "id": "c", "type": "previous" })
    T_Eq(md.index, 0, "player: previous past 5 s restarts the item")
    T_Eq(md.positionMs, 0, "player: restart from 0")
    r = T_Apply(md, { "id": "c", "type": "next" })
    T_Eq(md.index, 1, "player: next")
    md.positionMs = 4000
    r = T_Apply(md, { "id": "c", "type": "previous" })
    T_Eq(md.index, 0, "player: previous within 5 s goes back")

    r = T_Apply(md, { "id": "c", "type": "jump", "itemId": "q3" })
    T_Eq(md.index, 2, "player: jump")
    r = T_Apply(md, { "id": "c", "type": "jump", "itemId": "nope" })
    T_Eq(r.err.status, 404, "player: jump unknown is 404")
    T_Eq(r.err.field, "itemId", "player: jump 404 names itemId")

    r = T_Apply(md, { "id": "c", "type": "next" })
    T_Eq(md.state, "ended", "player: next on the last item with repeat off ends")
    T_Eq(T_Ops(r.effects), "end", "player: end effect")
    T_Schema(md, "ended")
    r = T_Apply(md, { "id": "c", "type": "play" })
    T_Ok(md.index = 0 and md.state = "loading", "player: play from ended restarts the queue")

    T_Apply(md, { "id": "c", "type": "setRepeat", "mode": "one" })
    effects = CastleModelPlayerEnded(md, md.token, now&)
    T_Ok(md.index = 0 and T_Ops(effects) = "start", "player: repeat one restarts the item when it ends")
    T_Apply(md, { "id": "c", "type": "setRepeat", "mode": "all" })
    T_Apply(md, { "id": "c", "type": "jump", "itemId": "q3" })
    effects = CastleModelPlayerEnded(md, md.token, now&)
    T_Eq(md.index, 0, "player: repeat all wraps to the first item")
    T_Ok(CastleModelPlayerEnded(md, md.token - 1, now&).Count() = 0, "player: stale ended ignored")
    T_Apply(md, { "id": "c", "type": "setRepeat", "mode": "off" })
    effects = CastleModelPlayerEnded(md, md.token, now&)
    T_Eq(md.index, 1, "player: item end advances")

    r = T_Apply(md, { "id": "c", "type": "queueRemove", "itemIds": ["q2"] })
    T_Eq(md.index, 1, "player: removing current plays the item now at that index")
    T_Eq(md.queue[md.index]["id"], "q3", "player: that item is q3")
    T_Eq(T_Ops(r.effects), "start", "player: removal of current starts the next")
    r = T_Apply(md, { "id": "c", "type": "queueRemove", "itemIds": ["q3"] })
    T_Eq(md.index, 0, "player: removing the last current item plays the new last")
    r = T_Apply(md, { "id": "c", "type": "queueRemove", "itemIds": ["nope"] })
    T_Eq(r.err.status, 404, "player: queueRemove unknown is 404")
    r = T_Apply(md, { "id": "c", "type": "queueRemove", "itemIds": ["q1"] })
    T_Eq(md.state, "idle", "player: removing everything goes idle")
    T_Eq(md.queue.Count(), 0, "player: queue empty")

    r = T_Apply(md, { "id": "c", "type": "queueAdd", "items": [T_Item("n1"), T_Item("n2")] })
    T_Ok(md.index = 0 and md.state = "loading", "player: queueAdd while idle plays the first added item")
    T_Apply(md, { "id": "c", "type": "next" })
    T_Apply(md, { "id": "c", "type": "next" })
    T_Eq(md.state, "ended", "player: ended again")
    r = T_Apply(md, { "id": "c", "type": "queueAdd", "items": [T_Item("n3"), T_Item("n4")] })
    T_Eq(md.queue[md.index]["id"], "n3", "player: queueAdd while ended plays the first added item")

    live = T_Item("live")
    live["live"] = true
    T_Apply(md, { "id": "c", "type": "load", "items": [live] })
    r = T_Apply(md, { "id": "c", "type": "seek", "positionMs": 0 })
    T_Eq(r.err.status, 409, "player: seek on a live item is 409")
    T_Ok(md.durationMs = invalid, "player: live has no duration")

    sub1 = T_Item("s1")
    sub1["textTracks"] = [{ "id": "en", "url": "https://h/en.vtt", "language": "en", "format": "webvtt" }]
    T_Apply(md, { "id": "c", "type": "load", "items": [sub1] })
    T_Ok(md.textTrackId = invalid, "player: captions off by default when the TV setting is off")
    r = T_Apply(md, { "id": "c", "type": "setTextTrack", "trackId": "en" })
    T_Eq(md.textTrackId, "en", "player: setTextTrack")
    r = T_Apply(md, { "id": "c", "type": "setTextTrack", "trackId": "fr" })
    T_Eq(r.err.status, 404, "player: unknown text track is 404")
    r = T_Apply(md, { "id": "c", "type": "setTextTrack", "trackId": invalid })
    T_Ok(md.textTrackId = invalid and r.err = invalid, "player: setTextTrack null hides subtitles")
    md.captionsOn = true
    T_Apply(md, { "id": "c", "type": "jump", "itemId": "s1" })
    T_Eq(md.textTrackId, "en", "player: captions on by default when the TV setting is on")

    r = T_Apply(md, { "id": "c", "type": "setAudioTrack", "trackId": "es" })
    T_Eq(r.err.status, 404, "player: unknown audio track is 404")
    CastleModelSetAudioTracks(md, ["en", "es"])
    r = T_Apply(md, { "id": "c", "type": "setAudioTrack", "trackId": "es" })
    T_Eq(md.audioTrackId, "es", "player: setAudioTrack with a known track")

    T_Ok(CastleModelPlayerError(md, md.token, "http_404", CastlePlaybackMessage("http_404"), now&), "player: error reported")
    T_Eq(md.state, "error", "player: error state")
    T_Eq(md.error["itemId"], "s1", "player: error names the item")
    T_Schema(md, "error")
    r = T_Apply(md, { "id": "c", "type": "play" })
    T_Ok(md.state = "loading" and md.error = invalid, "player: play after an error retries the item")

    img = { "id": "p1", "url": "http://h/p1.jpg", "kind": "image", "format": "progressive", "container": "jpeg", "title": "IMG" }
    T_Apply(md, { "id": "c", "type": "load", "items": [img], "autoplay": false })
    T_Eq(md.durationMs, 6000, "player: images default to 6 s")
    T_Ok(md.autoplay = false, "player: autoplay false kept for the controller")

    r = T_Apply(md, { "id": "c", "type": "stop" })
    T_Ok(md.state = "idle" and md.queue.Count() = 0 and md.index = invalid, "player: stop clears to idle")
    T_Schema(md, "stopped")

    r = T_Apply(md, { "id": "c", "type": "setVolume", "level": 0.5 })
    T_Eq(r.err.code, "unsupported_command", "player: setVolume unsupported")
end sub
