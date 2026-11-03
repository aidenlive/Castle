' CRP v1 server: socket I/O around CrpRoute (source/lib/router.brs). One
' thread, one message port: sockets, field changes from the render thread and
' network events all arrive here. Commands go to the render thread through the
' `command` field and come back as `commandResult`.

function CrpPort() as integer
    return 47630
end function

sub init()
    m.top.functionName = "runServer"
end sub

function deviceCrypto() as object
    return {
        sha256Hex: CastleSha256Hex,
        hmacHex: CastleHmacSha256Hex,
        randomHex: CastleRandomHex
    }
end function

sub runServer()
    m.port = CreateObject("roMessagePort")
    for each f in ["status", "commandResult", "uiAction", "receiverName", "shutdown"]
        m.top.observeField(f, m.port)
    end for
    m.di = CreateObject("roDeviceInfo")
    m.di.SetMessagePort(m.port)
    m.di.EnableLinkStatusEvent(true)

    facts = CastleReceiverFacts()
    facts.bootId = m.top.bootId
    m.top.receiverId = facts.id
    name = m.top.receiverName
    if name = "" then name = facts.defaultName
    m.host = CastleLocalIp(m.di)
    m.top.host = m.host

    now = CastleNowMs()
    m.ctx = CrpRouterNew(facts, CastleCapabilities(m.di), name, m.host, CrpPort(), CastleStoreLoadSenders(), deviceCrypto(), now)
    takeStatus(m.top.status)
    publishSenders()

    m.conns = {}
    m.polls = []
    m.pending = {}
    m.reqSeq = 0
    m.nextHostCheck = 0
    m.listener = invalid
    m.listenRetryAt = 0
    m.stopping = false
    openListener(now)
    applyEvents()

    while not m.stopping
        msg = wait(250, m.port)
        now = CastleNowMs()
        t = type(msg)
        if t = "roSocketEvent"
            onSocket(msg, now)
        else if t = "roSGNodeEvent"
            onField(msg.getField(), msg.getData(), now)
        else if t = "roDeviceInfoEvent"
            info = msg.GetInfo()
            if info <> invalid and info.linkStatus = true then checkHost(now, true)
        end if
        housekeeping(now)
        applyEvents()
    end while

    for each id in m.conns
        m.conns[id].sock.close()
    end for
    m.conns = {}
    if m.listener <> invalid then m.listener.close()
    m.top.stopped = true
end sub

' ---- router events -> fields and registry ----------------------------------------

sub applyEvents()
    for each e in CrpRouterTakeEvents(m.ctx)
        if e.type = "pin"
            m.top.pairingRequest = { active: true, pin: e.pin, senderName: e.senderName, expiresInMs: e.expiresInMs, pairingId: e.pairingId }
        else if e.type = "hidePin"
            m.top.pairingRequest = { active: false }
        else if e.type = "paired"
            m.top.paired = { senderName: e.senderName }
        else if e.type = "senders"
            CastleStoreSaveSenders(m.ctx.senders)
            publishSenders()
        else if e.type = "code"
            publishCode()
        end if
    end for
end sub

sub publishCode()
    c = m.ctx.pairing.code
    if c = invalid then return
    m.top.pairCode = { code: c.value, url: CrpRouterPairUrl(m.ctx), host: m.host }
end sub

sub publishSenders()
    list = []
    for each s in m.ctx.senders
        list.Push({ senderId: s["senderId"], senderName: s["senderName"], platform: s["platform"] })
    end for
    m.top.senders = list
end sub

sub takeStatus(st as dynamic)
    if CastleIsObject(st) and CastleIsString(st.json) then CrpRouterSetStatus(m.ctx, st.seq, st.json)
end sub

' ---- listener and connections ---------------------------------------------------

sub openListener(now as longinteger)
    addr = CreateObject("roSocketAddress")
    addr.setPort(CrpPort())
    s = CreateObject("roStreamSocket")
    s.setMessagePort(m.port)
    s.setReuseAddr(true)
    ok = s.setAddress(addr)
    if ok then ok = s.listen(16)
    if ok then ok = s.eOK()
    if not ok
        print "castle: CRP listener failed on port "; CrpPort(); ", retrying"
        s.close()
        m.listener = invalid
        m.listenRetryAt = now + 3000
        m.top.serverError = "Castle couldn't open its network port. It will keep trying."
        return
    end if
    s.notifyReadable(true)
    m.listener = s
    m.top.serverError = ""
end sub

sub onSocket(msg as object, now as longinteger)
    id = msg.getSocketID()
    if m.listener <> invalid and id = m.listener.getID()
        acceptAll(now)
        return
    end if
    conn = m.conns[id.ToStr()]
    if conn = invalid then return
    s = conn.sock
    if conn.out <> invalid and s.isWritable() then flush(conn)
    if m.conns[conn.id] = invalid then return
    if s.isReadable() then readConn(conn, now)
end sub

sub acceptAll(now as longinteger)
    while true
        c = m.listener.accept()
        if c = invalid then exit while
        c.setMessagePort(m.port)
        c.notifyReadable(true)
        conn = {
            id: c.getID().ToStr(),
            sock: c,
            parser: CastleHttpParser(65536, CreateObject("roByteArray")),
            state: "reading",
            openedAt: now,
            out: invalid,
            outPos: 0,
            drain: 0,
            closeAt: 0,
            since: 0
        }
        m.conns[conn.id] = conn
        if m.conns.Count() > 24
            respondError(conn, CrpErr(429, "rate_limited", "Too many open connections.", invalid), now)
        else if c.getCountRcvBuf() > 0
            ' Bytes that arrived before notifyReadable was set may not raise an event.
            readConn(conn, now)
        end if
    end while
end sub

sub readConn(conn as object, now as longinteger)
    s = conn.sock
    n = s.getCountRcvBuf()
    if n <= 0
        closeConn(conn)
        return
    end if
    buf = CreateObject("roByteArray")
    buf[n - 1] = 0
    got = s.receive(buf, 0, n)
    if got <= 0
        closeConn(conn)
        return
    end if
    if conn.state = "draining"
        conn.drain = conn.drain - got
        if conn.drain <= 0 and conn.out = invalid then closeConn(conn)
        return
    end if
    if conn.state <> "reading" then return
    r = CastleHttpFeed(conn.parser, buf, got)
    if r.kind = "error"
        ' Answer now, even while the client is still sending (413), then drain.
        conn.drain = r.drain
        respondError(conn, CrpErr(r.status, r.code, r.message, invalid), now)
    else if r.kind = "request"
        conn.state = "handling"
        handleRequest(conn, r.request, now)
    end if
end sub

sub handleRequest(conn as object, req as object, now as longinteger)
    req.bodyText = req.body.ToAsciiString()
    m.ctx.pollCount = m.polls.Count()
    a = CrpRoute(m.ctx, req, now)
    if a.kind = "respond"
        respond(conn, a.status, a.json, now)
    else if a.kind = "hold"
        conn.state = "poll"
        conn.since = a.since
        conn.closeAt = now + a.waitMs
        m.polls.Push(conn.id)
    else if a.kind = "command"
        conn.state = "command"
        for each rid in m.pending
            p = m.pending[rid]
            if p.key = a.key
                ' A retry of a command still being applied waits for the same result.
                p.conns.Push(conn.id)
                return
            end if
        end for
        m.reqSeq = m.reqSeq + 1
        rid = m.reqSeq.ToStr()
        m.pending[rid] = { key: a.key, conns: [conn.id], deadline: now + 10000 }
        m.top.command = { reqId: rid, senderId: a.senderId, json: a.json }
    end if
end sub

sub closeConn(conn as object)
    conn.sock.close()
    m.conns.Delete(conn.id)
end sub

sub respond(conn as object, status as integer, json as string, now as longinteger)
    if m.conns[conn.id] = invalid then return
    body = CreateObject("roByteArray")
    if json <> "" then body.FromAsciiString(json)
    out = CastleBytesFromString(CastleHttpHead(status, body.Count()))
    out.Append(body)
    conn.out = out
    conn.outPos = 0
    if conn.drain > 0
        conn.state = "draining"
        conn.closeAt = now + 3000
    else
        conn.state = "sending"
        conn.closeAt = now + 10000
    end if
    flush(conn)
end sub

sub respondError(conn as object, e as object, now as longinteger)
    respond(conn, e.status, CrpErrorJson(e), now)
end sub

sub flush(conn as object)
    s = conn.sock
    out = conn.out
    total = out.Count()
    while conn.outPos < total
        sent = s.send(out, conn.outPos, total - conn.outPos)
        if sent > 0
            conn.outPos = conn.outPos + sent
        else
            if sent < 0 and not s.eAgain() and not s.eWouldBlock()
                closeConn(conn)
                return
            end if
            exit while
        end if
    end while
    if conn.outPos < total
        s.notifyWritable(true)
        return
    end if
    s.notifyWritable(false)
    conn.out = invalid
    if conn.state = "draining" and conn.drain > 0 then return
    closeConn(conn)
end sub

' Answers held long-polls that are satisfied or timed out; drops closed ones.
sub servePolls(now as longinteger)
    if m.polls.Count() = 0 then return
    keep = []
    for each id in m.polls
        conn = m.conns[id]
        if conn <> invalid
            if m.ctx.statusSeq > conn.since or now >= conn.closeAt
                respond(conn, 200, m.ctx.statusJson, now)
            else
                keep.Push(id)
            end if
        end if
    end for
    m.polls = keep
end sub

sub onCommandResult(res as dynamic, now as longinteger)
    if not CastleIsObject(res) or res.reqId = invalid then return
    p = m.pending[res.reqId]
    if p = invalid then return
    m.pending.Delete(res.reqId)
    CrpRouterCommandDone(m.ctx, p.key, res.status, res.json, now)
    for each id in p.conns
        conn = m.conns[id]
        if conn <> invalid then respond(conn, res.status, res.json, now)
    end for
end sub

' ---- fields and housekeeping ------------------------------------------------------------------

sub onField(field as string, data as dynamic, now as longinteger)
    if field = "status"
        takeStatus(data)
        servePolls(now)
    else if field = "commandResult"
        onCommandResult(data, now)
    else if field = "receiverName"
        if CastleIsString(data) and data <> ""
            m.ctx.name = data
            publishCode()
        end if
    else if field = "uiAction"
        onUiAction(data)
    else if field = "shutdown"
        if data = true then m.stopping = true
    end if
end sub

sub onUiAction(a as dynamic)
    if not CastleIsObject(a) then return
    if a.action = "cancelPairing"
        CrpRouterCancelPairing(m.ctx)
    else if a.action = "removeSender" and CastleIsString(a.senderId)
        CrpRouterSetSenders(m.ctx, CastleStoreRemove(m.ctx.senders, a.senderId), true)
    else if a.action = "forgetAll"
        CrpRouterSetSenders(m.ctx, [], true)
    end if
end sub

sub checkHost(now as longinteger, force as boolean)
    if not force and now < m.nextHostCheck then return
    m.nextHostCheck = now + 5000
    ip = CastleLocalIp(m.di)
    if ip <> m.host
        print "castle: network address is now "; ip
        m.host = ip
        m.ctx.host = ip
        m.top.host = ip
        publishCode()
        ' Re-open the listener on the new network.
        if m.listener <> invalid
            m.listener.close()
            m.listener = invalid
        end if
        m.listenRetryAt = 0
    end if
end sub

sub housekeeping(now as longinteger)
    servePolls(now)
    checkHost(now, false)
    if m.listener = invalid and now >= m.listenRetryAt and m.host <> "" then openListener(now)
    CrpRouterTick(m.ctx, now)

    late = []
    for each rid in m.pending
        if now > m.pending[rid].deadline then late.Push(rid)
    end for
    for each rid in late
        p = m.pending[rid]
        m.pending.Delete(rid)
        for each id in p.conns
            conn = m.conns[id]
            if conn <> invalid then respondError(conn, CrpErr(500, "internal", "The TV took too long to apply the command.", invalid), now)
        end for
    end for

    stale = []
    for each id in m.conns
        conn = m.conns[id]
        if conn.state = "reading" and now - conn.openedAt > 15000 then stale.Push(conn)
        if (conn.state = "sending" or conn.state = "draining") and now > conn.closeAt then stale.Push(conn)
    end for
    for each conn in stale
        closeConn(conn)
    end for
end sub
