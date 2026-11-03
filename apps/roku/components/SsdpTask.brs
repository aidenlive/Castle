' SSDP responder. Multicast is a speed-up: if joinGroup fails the socket still
' answers unicast M-SEARCH sent to <tv>:1900 (feasibility R4).

sub init()
    m.top.functionName = "runSsdp"
end sub

sub runSsdp()
    m.port = CreateObject("roMessagePort")
    m.top.observeField("receiverName", m.port)
    m.top.observeField("shutdown", m.port)
    m.di = CreateObject("roDeviceInfo")
    m.di.SetMessagePort(m.port)
    m.di.EnableLinkStatusEvent(true)
    facts = CastleReceiverFacts()
    m.desc = { receiverId: facts.id, location: "", server: facts.server, name: m.top.receiverName }
    if m.desc.name = "" then m.desc.name = facts.defaultName
    m.group = CreateObject("roSocketAddress")
    m.group.setAddress("239.255.255.250:1900")
    m.sock = invalid
    m.host = ""
    m.retryAt = 0
    m.nextNotify = 0
    m.nextHostCheck = 0
    m.replies = []
    stopping = false

    while not stopping
        now = CastleNowMs()
        if now >= m.nextHostCheck
            m.nextHostCheck = now + 5000
            ip = CastleLocalIp(m.di)
            if ip <> m.host
                m.host = ip
                closeSocket()
                m.retryAt = 0
            end if
        end if
        if m.sock = invalid and m.host <> "" and now >= m.retryAt then openSocket(now)
        if m.sock <> invalid and now >= m.nextNotify
            send(m.group, CastleSsdpNotify(m.desc, true))
            m.nextNotify = now + 300000
        end if
        sendDueReplies(now)

        msg = wait(200, m.port)
        t = type(msg)
        if t = "roSocketEvent"
            if m.sock <> invalid and msg.getSocketID() = m.sock.getID() and m.sock.isReadable() then readSearch(CastleNowMs())
        else if t = "roSGNodeEvent"
            f = msg.getField()
            if f = "shutdown" and msg.getData() = true
                stopping = true
            else if f = "receiverName" and msg.getData() <> ""
                m.desc.name = msg.getData()
                m.nextNotify = 0
            end if
        else if t = "roDeviceInfoEvent"
            m.nextHostCheck = 0
        end if
    end while

    if m.sock <> invalid then send(m.group, CastleSsdpNotify(m.desc, false))
    closeSocket()
    m.top.stopped = true
end sub

sub openSocket(now as longinteger)
    m.desc.location = "http://" + m.host + ":47630/crp/v1/info"
    addr = CreateObject("roSocketAddress")
    addr.setPort(1900)
    s = CreateObject("roDatagramSocket")
    s.setMessagePort(m.port)
    s.setReuseAddr(true)
    if not s.setAddress(addr)
        print "castle: SSDP could not bind port 1900; retrying in 30 s"
        s.close()
        m.retryAt = now + 30000
        return
    end if
    joined = s.joinGroup(m.group)
    if joined
        s.setMulticastLoop(false)
        s.setMulticastTTL(4)
    else
        print "castle: SSDP multicast join failed; answering unicast M-SEARCH only"
    end if
    m.top.multicast = joined
    s.notifyReadable(true)
    m.sock = s
    m.nextNotify = 0
end sub

sub closeSocket()
    if m.sock <> invalid then m.sock.close()
    m.sock = invalid
end sub

sub send(addr as object, text as string)
    if m.sock = invalid then return
    m.sock.setSendToAddress(addr)
    m.sock.sendStr(text)
end sub

sub readSearch(now as longinteger)
    text = m.sock.receiveStr(8192)
    from = m.sock.getReceivedFromAddress()
    if text = "" or from = invalid then return
    s = CastleSsdpParseSearch(text)
    if s = invalid or not CastleSsdpWanted(s.st) then return
    ' Spread replies over up to MX seconds (capped at 1 s) as UPnP asks.
    mx = s.mx
    if mx > 1 then mx = 1
    delay = 0
    if mx > 0 then delay = Rnd(mx * 1000) - 1
    reply = CreateObject("roSocketAddress")
    reply.setAddress(from.getAddress())
    m.replies.Push({ at: now + delay, addr: reply })
    if m.replies.Count() > 32 then m.replies.Shift()
end sub

sub sendDueReplies(now as longinteger)
    if m.replies.Count() = 0 then return
    keep = []
    for each r in m.replies
        if now >= r.at
            send(r.addr, CastleSsdpResponse(m.desc))
        else
            keep.Push(r)
        end if
    end for
    m.replies = keep
end sub
