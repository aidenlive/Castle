' Playback model: queue, state rules (crp-v1.md §6 "State rules"), seq and
' status assembly (§5). Pure: PlayerController executes the returned effects
' on the Video and Poster nodes and reports player events back.
'
' Effects: { op: "start", index, positionMs, autoplay, token } | "play" | "pause" |
' "stop" | "end" | { op: "seek", positionMs } | { op: "textTrack", trackId } |
' { op: "audioTrack", trackId }

function CastleModel(caps as object) as object
    return {
        caps: caps,
        queue: [],
        index: invalid,
        state: "idle",
        repeat: "off",
        textTrackId: invalid,
        audioTrackId: invalid,
        controller: invalid,
        error: invalid,
        positionMs: 0,
        durationMs: invalid,
        bufferedMs: invalid,
        live: false,
        seq: 0,
        lastBumpMs: 0,
        updatedAt: 0,
        autoplay: true,
        audioTracks: [],
        captionsOn: false,
        token: 0,
        bootId: "",
        tickMs: 1000
    }
end function

sub CastleModelBump(md as object, nowMs as longinteger)
    md.seq = md.seq + 1
    md.lastBumpMs = nowMs
    md.updatedAt = nowMs
end sub

function CastleModelItem(md as object) as dynamic
    if md.index = invalid then return invalid
    return md.queue[md.index]
end function

function CastleModelFind(md as object, id as string) as integer
    for i = 0 to md.queue.Count() - 1
        if md.queue[i]["id"] = id then return i
    end for
    return -1
end function

sub CastleModelStart(md as object, index as integer, positionMs as dynamic, autoplay as boolean, effects as object)
    item = md.queue[index]
    md.token = md.token + 1
    md.index = index
    md.positionMs = positionMs
    md.state = "loading"
    md.error = invalid
    md.live = (item["live"] = true)
    md.bufferedMs = invalid
    md.audioTrackId = invalid
    md.audioTracks = []
    md.autoplay = autoplay
    md.textTrackId = invalid
    tracks = item["textTracks"]
    if md.captionsOn and CastleIsArray(tracks) and tracks.Count() > 0 then md.textTrackId = tracks[0]["id"]
    if md.live
        md.durationMs = invalid
    else if item["kind"] = "image"
        d = item["imageDurationMs"]
        if d = invalid then d = 6000
        md.durationMs = d
    else if CrpIsMillis(item["durationMs"])
        md.durationMs = item["durationMs"]
    else
        md.durationMs = invalid
    end if
    effects.Push({ op: "start", index: index, positionMs: positionMs, autoplay: autoplay, token: md.token })
end sub

sub CastleModelClear(md as object, effects as object)
    md.token = md.token + 1
    md.state = "idle"
    md.positionMs = 0
    md.durationMs = invalid
    md.bufferedMs = invalid
    md.live = false
    md.index = invalid
    md.queue = []
    md.error = invalid
    md.textTrackId = invalid
    md.audioTrackId = invalid
    md.audioTracks = []
    effects.Push({ op: "stop" })
end sub

' Moves on after an item ends (user = false) or on `next` (user = true).
sub CastleModelAdvance(md as object, user as boolean, effects as object)
    if md.repeat = "one" and not user and md.index <> invalid
        CastleModelStart(md, md.index, 0, true, effects)
        return
    end if
    nxt = 0
    if md.index <> invalid then nxt = md.index + 1
    if nxt < md.queue.Count()
        CastleModelStart(md, nxt, 0, true, effects)
    else if md.repeat = "all" and md.queue.Count() > 0
        CastleModelStart(md, 0, 0, true, effects)
    else
        md.token = md.token + 1
        md.state = "ended"
        if md.durationMs <> invalid then md.positionMs = md.durationMs
        effects.Push({ op: "end" })
    end if
end sub

function CastleModelConflict(message as string) as object
    return CrpErr(409, "conflict", message, invalid)
end function

' Items must not repeat an id already queued, nor within themselves.
function CastleModelDuplicate(existing as object, items as object) as dynamic
    ids = {}
    ids.SetModeCaseSensitive()
    for each q in existing
        ids[q["id"]] = true
    end for
    for each it in items
        if ids.DoesExist(it["id"]) then return CrpErr(409, "conflict", "Item " + it["id"] + " is already in the queue.", "items")
        ids[it["id"]] = true
    end for
    return invalid
end function

' c is a schema-valid Command whose media has passed CrpCheckSupport.
' Returns { err, effects }. A command with err changed nothing.
function CastleModelApply(md as object, c as object, senderId as dynamic, nowMs as longinteger) as object
    effects = []
    r = { err: invalid, effects: effects }
    t = c["type"]
    hasItem = md.index <> invalid

    if t = "load"
        items = c["items"]
        e = CastleModelDuplicate([], items)
        if e <> invalid then return { err: e, effects: [] }
        start = 0
        if c["startIndex"] <> invalid then start = c["startIndex"]
        if start >= items.Count() then return { err: CrpBad("startIndex", "startIndex is past the end of items."), effects: [] }
        startPos = 0
        if c["startPositionMs"] <> invalid then startPos = c["startPositionMs"]
        autoplay = true
        if c["autoplay"] = false then autoplay = false
        md.queue = []
        md.queue.Append(items)
        CastleModelStart(md, start, startPos, autoplay, effects)
    else if t = "play"
        if md.state = "ended"
            if md.queue.Count() = 0 then return { err: CastleModelConflict("The queue is empty."), effects: [] }
            CastleModelStart(md, 0, 0, true, effects)
        else
            if not hasItem then return { err: CastleModelConflict("Nothing is loaded."), effects: [] }
            if md.state = "error"
                CastleModelStart(md, md.index, 0, true, effects)
            else
                if md.state = "paused" then md.state = "playing"
                md.autoplay = true
                effects.Push({ op: "play" })
            end if
        end if
    else if t = "pause"
        if not hasItem then return { err: CastleModelConflict("Nothing is loaded."), effects: [] }
        if md.state = "playing" or md.state = "buffering" then md.state = "paused"
        md.autoplay = false
        effects.Push({ op: "pause" })
    else if t = "stop"
        CastleModelClear(md, effects)
    else if t = "seek"
        if not hasItem then return { err: CastleModelConflict("Nothing is loaded."), effects: [] }
        if md.live then return { err: CastleModelConflict("Live streams can't be seeked."), effects: [] }
        if c.DoesExist("positionMs") then target = c["positionMs"] else target = md.positionMs + c["deltaMs"]
        if md.durationMs <> invalid and target > md.durationMs then target = md.durationMs
        if target < 0 then target = 0
        md.positionMs = target
        effects.Push({ op: "seek", positionMs: target })
    else if t = "next"
        if md.queue.Count() = 0 then return { err: CastleModelConflict("The queue is empty."), effects: [] }
        CastleModelAdvance(md, true, effects)
    else if t = "previous"
        if md.queue.Count() = 0 then return { err: CastleModelConflict("The queue is empty."), effects: [] }
        if md.index = invalid
            CastleModelStart(md, 0, 0, true, effects)
        else if md.positionMs > 5000 or md.index = 0
            CastleModelStart(md, md.index, 0, true, effects)
        else
            CastleModelStart(md, md.index - 1, 0, true, effects)
        end if
    else if t = "jump"
        i = CastleModelFind(md, c["itemId"])
        if i < 0 then return { err: CrpErr(404, "not_found", "No queue item " + c["itemId"] + ".", "itemId"), effects: [] }
        CastleModelStart(md, i, 0, true, effects)
    else if t = "queueAdd"
        items = c["items"]
        e = CastleModelDuplicate(md.queue, items)
        if e <> invalid then return { err: e, effects: [] }
        if md.queue.Count() + items.Count() > 200 then return { err: CrpErr(409, "conflict", "The queue holds at most 200 items.", "items"), effects: [] }
        at = md.queue.Count()
        if c["position"] = "next" and md.index <> invalid then at = md.index + 1
        nq = []
        for i = 0 to at - 1
            nq.Push(md.queue[i])
        end for
        nq.Append(items)
        for i = at to md.queue.Count() - 1
            nq.Push(md.queue[i])
        end for
        md.queue = nq
        if md.state = "idle" or md.state = "ended"
            CastleModelStart(md, at, 0, true, effects)
        end if
    else if t = "queueRemove"
        ids = c["itemIds"]
        drop = {}
        drop.SetModeCaseSensitive()
        for each id in ids
            if CastleModelFind(md, id) < 0 then return { err: CrpErr(404, "not_found", "No queue item " + id + ".", "itemIds"), effects: [] }
            drop[id] = true
        end for
        currentId = invalid
        cur = CastleModelItem(md)
        if cur <> invalid then currentId = cur["id"]
        oldIndex = md.index
        nq = []
        for each q in md.queue
            if not drop.DoesExist(q["id"]) then nq.Push(q)
        end for
        md.queue = nq
        if nq.Count() = 0
            CastleModelClear(md, effects)
        else if currentId <> invalid and drop.DoesExist(currentId)
            ni = oldIndex
            if ni > nq.Count() - 1 then ni = nq.Count() - 1
            CastleModelStart(md, ni, 0, true, effects)
        else if currentId <> invalid
            md.index = CastleModelFind(md, currentId)
        end if
    else if t = "queueMove"
        from = CastleModelFind(md, c["itemId"])
        if from < 0 then return { err: CrpErr(404, "not_found", "No queue item " + c["itemId"] + ".", "itemId"), effects: [] }
        currentId = invalid
        cur = CastleModelItem(md)
        if cur <> invalid then currentId = cur["id"]
        moving = md.queue[from]
        rest = []
        for i = 0 to md.queue.Count() - 1
            if i <> from then rest.Push(md.queue[i])
        end for
        dest = c["toIndex"]
        if dest > rest.Count() then dest = rest.Count()
        nq = []
        for i = 0 to dest - 1
            nq.Push(rest[i])
        end for
        nq.Push(moving)
        for i = dest to rest.Count() - 1
            nq.Push(rest[i])
        end for
        md.queue = nq
        if currentId <> invalid then md.index = CastleModelFind(md, currentId)
    else if t = "setRepeat"
        md.repeat = c["mode"]
    else if t = "setTextTrack"
        id = c["trackId"]
        if id <> invalid
            if not hasItem then return { err: CastleModelConflict("Nothing is loaded."), effects: [] }
            found = false
            tracks = CastleModelItem(md)["textTracks"]
            if CastleIsArray(tracks)
                for each tr in tracks
                    if tr["id"] = id then found = true
                end for
            end if
            if not found then return { err: CrpErr(404, "not_found", "No text track " + id + ".", "trackId"), effects: [] }
        end if
        md.textTrackId = id
        effects.Push({ op: "textTrack", trackId: id })
    else if t = "setAudioTrack"
        id = c["trackId"]
        if not CastleContains(md.audioTracks, id) then return { err: CrpErr(404, "not_found", "No audio track " + id + ".", "trackId"), effects: [] }
        md.audioTrackId = id
        effects.Push({ op: "audioTrack", trackId: id })
    else
        return { err: CrpErr(400, "unsupported_command", "This TV doesn't support " + t + ".", "type"), effects: [] }
    end if

    if senderId <> invalid then md.controller = senderId
    CastleModelBump(md, nowMs)
    return r
end function

' ---- player events -------------------------------------------------------------

function CastleModelPlayerState(md as object, token as integer, state as string, nowMs as longinteger) as boolean
    if token <> md.token then return false
    if md.state = "idle" or md.state = "ended" or md.state = "error" then return false
    if md.state = state then return false
    md.state = state
    CastleModelBump(md, nowMs)
    return true
end function

function CastleModelPlayerEnded(md as object, token as integer, nowMs as longinteger) as object
    effects = []
    if token <> md.token then return effects
    CastleModelAdvance(md, false, effects)
    CastleModelBump(md, nowMs)
    return effects
end function

function CastleModelPlayerError(md as object, token as integer, code as string, message as string, nowMs as longinteger) as boolean
    if token <> md.token then return false
    item = CastleModelItem(md)
    md.state = "error"
    md.error = { "code": code, "message": message }
    if item <> invalid then md.error["itemId"] = item["id"]
    CastleModelBump(md, nowMs)
    return true
end function

' Position and duration from the player. Returns true when seq was bumped
' (at most every tickMs while playing, so long-polls see fresh positions).
function CastleModelProgress(md as object, token as integer, positionMs as integer, durationMs as integer, nowMs as longinteger) as boolean
    if token <> md.token then return false
    if positionMs >= 0 then md.positionMs = positionMs
    if durationMs > 0 and not md.live then md.durationMs = durationMs
    if md.state = "playing" and nowMs - md.lastBumpMs >= md.tickMs
        CastleModelBump(md, nowMs)
        return true
    end if
    return false
end function

sub CastleModelSetAudioTracks(md as object, ids as object)
    md.audioTracks = ids
end sub

' ---- status --------------------------------------------------------------------------

function CastleModelStatus(md as object, nowMs as longinteger) as object
    item = CastleModelItem(md)
    itemId = invalid
    if item <> invalid then itemId = item["id"]
    st = {
        "seq": md.seq,
        "state": md.state,
        "positionMs": md.positionMs,
        "durationMs": md.durationMs,
        "bufferedMs": md.bufferedMs,
        "live": md.live,
        "index": md.index,
        "itemId": itemId,
        "queue": md.queue,
        "repeat": md.repeat,
        "textTrackId": md.textTrackId,
        "audioTrackId": md.audioTrackId,
        "controller": md.controller,
        "error": md.error,
        "updatedAt": nowMs
    }
    if md.bootId <> "" then st["bootId"] = md.bootId
    return st
end function
