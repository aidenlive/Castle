' CRP request routing without sockets. CrpServerTask parses bytes into a
' request, calls CrpRoute, and carries out the returned action:
'   { kind: "respond", status, json }
'   { kind: "hold", since, waitMs }               long-poll
'   { kind: "command", key, senderId, json }      forward to PlayerController
' UI-facing changes are queued in ctx.events: { type: "pin" | "hidePin" |
' "paired" | "senders" | "code" }.
' crypto: { sha256Hex(bytes), hmacHex(keyBytes, text), randomHex() } so that
' tests can supply their own (Roku: roEVPDigest, roHMAC; see device.brs).

function CrpRouterNew(facts as object, caps as object, name as string, host as string, port as integer, senders as object, crypto as object, nowMs as longinteger) as object
    ctx = {
        facts: facts,
        caps: caps,
        name: name,
        host: host,
        port: port,
        crypto: crypto,
        pairing: CastlePairing(),
        pinShown: false,
        replay: CrpReplayCache(),
        cmdCache: {},
        statusSeq: -1,
        statusJson: "",
        pollCount: 0,
        maxPolls: 4,
        senders: [],
        keys: {},
        events: []
    }
    ctx.cmdCache.SetModeCaseSensitive()
    CrpRouterSetSenders(ctx, senders, false)
    CrpRouterRotateCode(ctx, nowMs)
    return ctx
end function

sub CrpRouterSetSenders(ctx as object, list as object, announce as boolean)
    ctx.senders = list
    keys = {}
    keys.SetModeCaseSensitive()
    for each s in list
        k = CastleBase64UrlDecode(s["secret"])
        if k <> invalid and k.Count() = 32 then keys[s["senderId"]] = k
    end for
    ctx.keys = keys
    if announce then ctx.events.Push({ type: "senders" })
end sub

sub CrpRouterSetStatus(ctx as object, seq as dynamic, json as string)
    ctx.statusSeq = seq
    ctx.statusJson = json
end sub

sub CrpRouterRotateCode(ctx as object, nowMs as longinteger)
    CastlePairingSetCode(ctx.pairing, CrockfordFromHex(ctx.crypto.randomHex(), 10), nowMs)
    ctx.events.Push({ type: "code" })
end sub

function CrpRouterPairUrl(ctx as object) as string
    return CrpPairUrl(ctx.facts.id, ctx.host, ctx.port, ctx.pairing.code.value, ctx.name)
end function

function CrpRespond(status as integer, json as string) as object
    return { kind: "respond", status: status, json: json }
end function

function CrpRespondError(e as object) as object
    return CrpRespond(e.status, CrpErrorJson(e))
end function

' req: { method, target, path, query, headers, body (bytes), bodyText }
function CrpRoute(ctx as object, req as object, nowMs as longinteger) as object
    route = req.method + " " + req.path
    if route = "GET /crp/v1/info"
        return CrpRespond(200, CrpInfoJson({ id: ctx.facts.id, name: ctx.name, model: ctx.facts.model, appVersion: ctx.facts.appVersion, caps: ctx.caps, nowMs: nowMs, bootId: ctx.facts.bootId }))
    else if route = "POST /crp/v1/pair/start"
        return CrpRoutePairStart(ctx, req, nowMs)
    else if route = "POST /crp/v1/pair/confirm"
        return CrpRoutePairConfirm(ctx, req, nowMs)
    else if route = "DELETE /crp/v1/pair"
        a = CrpAuthenticate(ctx, req, nowMs)
        if a.err <> invalid then return CrpRespondError(a.err)
        CrpRouterSetSenders(ctx, CastleStoreRemove(ctx.senders, a.senderId), true)
        return CrpRespond(204, "")
    else if route = "GET /crp/v1/status"
        a = CrpAuthenticate(ctx, req, nowMs)
        if a.err <> invalid then return CrpRespondError(a.err)
        return CrpRouteStatus(ctx, req)
    else if route = "POST /crp/v1/commands"
        a = CrpAuthenticate(ctx, req, nowMs)
        if a.err <> invalid then return CrpRespondError(a.err)
        return CrpRouteCommand(ctx, req, a.senderId, nowMs)
    end if
    return CrpRespondError(CrpErr(404, "not_found", "No route for " + req.method + " " + req.path + ".", invalid))
end function

function CrpParseBody(req as object) as object
    v = invalid
    if req.bodyText <> "" then v = ParseJson(req.bodyText)
    if v = invalid then return { err: CrpBad("", "Body is not valid JSON.") }
    return { err: invalid, value: v }
end function

' { senderId } or { err } (crp-v1.md §4)
function CrpAuthenticate(ctx as object, req as object, nowMs as longinteger) as object
    h = req.headers
    sid = h["x-crp-sender"]
    ts = h["x-crp-timestamp"]
    sig = h["x-crp-signature"]
    if sid = invalid or ts = invalid or sig = invalid then return { err: CrpErr(401, "unauthorized", "Pair with this TV first.", invalid) }
    key = ctx.keys[sid]
    if key = invalid then return { err: CrpErr(401, "unauthorized", "Pair with this TV first.", invalid) }
    if not CrpTimestampOk(ts, nowMs) then return { err: CrpErr(401, "unauthorized", "Request time is outside the allowed window. Check the phone clock.", invalid) }
    sig = LCase(sig)
    if not CrpIsHexSignature(sig) then return { err: CrpErr(401, "unauthorized", "Signature does not match.", invalid) }
    canonical = CrpCanonical(req.method, req.target, ts, ctx.crypto.sha256Hex(req.body))
    expected = ctx.crypto.hmacHex(key, canonical)
    if expected = "" then return { err: CrpErr(500, "internal", "The TV couldn't check the signature.", invalid) }
    if not CrpSafeEqual(sig, expected) then return { err: CrpErr(401, "unauthorized", "Signature does not match.", invalid) }
    if CrpReplaySeen(ctx.replay, expected, nowMs) then return { err: CrpErr(401, "unauthorized", "Request was already used.", invalid) }
    CrpReplayAdd(ctx.replay, expected, nowMs)
    return { err: invalid, senderId: sid }
end function

function CrpRoutePairStart(ctx as object, req as object, nowMs as longinteger) as object
    b = CrpParseBody(req)
    if b.err <> invalid then return CrpRespondError(b.err)
    e = CrpValidatePairStart(b.value)
    if e <> invalid then return CrpRespondError(e)
    rnd = ctx.crypto.randomHex()
    pin = CastlePinFromHex(rnd)
    pairingId = "p-" + Mid(rnd, 9, 12)
    resp = CastlePairingStart(ctx.pairing, b.value, pairingId, pin, nowMs)
    ctx.pinShown = true
    ctx.events.Push({ type: "pin", pin: pin, senderName: b.value["senderName"], expiresInMs: CastlePairingPinMs(), pairingId: pairingId })
    return CrpRespond(200, FormatJson(resp))
end function

function CrpRoutePairConfirm(ctx as object, req as object, nowMs as longinteger) as object
    b = CrpParseBody(req)
    if b.err <> invalid then return CrpRespondError(b.err)
    e = CrpValidatePairConfirm(b.value)
    if e <> invalid then return CrpRespondError(e)
    r = CastlePairingConfirm(ctx.pairing, b.value, nowMs)
    if r.rotateCode then CrpRouterRotateCode(ctx, nowMs)
    if r.clearedPin then CrpRouterHidePin(ctx)
    if not r.ok then return CrpRespondError(r.err)

    secret = CastleBase64UrlEncode(CastleHexToBytes(ctx.crypto.randomHex()))
    sender = {
        "senderId": b.value["senderId"],
        "senderName": b.value["senderName"],
        "platform": b.value["platform"],
        "secret": secret,
        "pairedAt": nowMs
    }
    CrpRouterSetSenders(ctx, CastleStoreUpsert(ctx.senders, sender), true)
    ctx.events.Push({ type: "paired", senderName: b.value["senderName"] })
    return CrpRespond(200, FormatJson({ "receiverId": ctx.facts.id, "senderId": b.value["senderId"], "secret": secret }))
end function

sub CrpRouterHidePin(ctx as object)
    if ctx.pinShown
        ctx.pinShown = false
        ctx.events.Push({ type: "hidePin" })
    end if
end sub

sub CrpRouterCancelPairing(ctx as object)
    CastlePairingCancel(ctx.pairing)
    CrpRouterHidePin(ctx)
end sub

function CrpRouteStatus(ctx as object, req as object) as object
    q = CrpStatusQuery(req.query)
    if q.error <> invalid then return CrpRespondError(q.error)
    if ctx.statusJson = "" then return CrpRespondError(CrpErr(500, "internal", "The player is still starting.", invalid))
    if q.since = invalid or q.waitMs = 0 or ctx.statusSeq > q.since then return CrpRespond(200, ctx.statusJson)
    if ctx.pollCount >= ctx.maxPolls then return CrpRespondError(CrpErr(429, "rate_limited", "Too many open status requests.", invalid))
    return { kind: "hold", since: q.since, waitMs: q.waitMs }
end function

function CrpRouteCommand(ctx as object, req as object, senderId as string, nowMs as longinteger) as object
    b = CrpParseBody(req)
    if b.err <> invalid then return CrpRespondError(b.err)
    c = b.value
    e = CrpValidateCommand(c)
    if e = invalid then e = CrpCheckCommandSupport(c, ctx.caps)
    if e <> invalid then return CrpRespondError(e)
    key = senderId + "|" + c["id"]
    cached = ctx.cmdCache[key]
    if cached <> invalid and nowMs - cached.at <= 60000 then return CrpRespond(cached.status, cached.json)
    return { kind: "command", key: key, senderId: senderId, json: req.bodyText }
end function

' Successful results are replayed for 60 s to duplicate command ids (§6).
sub CrpRouterCommandDone(ctx as object, key as string, status as integer, json as string, nowMs as longinteger)
    if status <> 200 then return
    ctx.cmdCache[key] = { at: nowMs, status: status, json: json }
    if ctx.cmdCache.Count() > 64
        keep = {}
        keep.SetModeCaseSensitive()
        for each k in ctx.cmdCache
            if nowMs - ctx.cmdCache[k].at <= 60000 then keep[k] = ctx.cmdCache[k]
        end for
        ctx.cmdCache = keep
    end if
end sub

' Code rotation and PIN screen expiry.
sub CrpRouterTick(ctx as object, nowMs as longinteger)
    if CastlePairingCodeExpired(ctx.pairing, nowMs) then CrpRouterRotateCode(ctx, nowMs)
    pe = ctx.pairing.pending
    if ctx.pinShown and pe <> invalid and nowMs > pe.expiresAt then CrpRouterHidePin(ctx)
end sub

function CrpRouterTakeEvents(ctx as object) as object
    ev = ctx.events
    ctx.events = []
    return ev
end function
