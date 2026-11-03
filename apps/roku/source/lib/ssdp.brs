' SSDP messages for discovery (crp-v1.md §2).

function CastleSsdpSt() as string
    return "urn:castle-cast:service:receiver:1"
end function

' Parses an M-SEARCH datagram. Returns { st, mx } or invalid for anything else.
function CastleSsdpParseSearch(text as string) as dynamic
    lines = text.Split(Chr(10))
    if lines.Count() = 0 then return invalid
    first = lines[0].Trim()
    if UCase(first) <> "M-SEARCH * HTTP/1.1" then return invalid
    st = invalid
    mx = 1
    for i = 1 to lines.Count() - 1
        line = lines[i]
        colon = Instr(1, line, ":")
        if colon > 1
            name = UCase(Left(line, colon - 1).Trim())
            value = Mid(line, colon + 1).Trim()
            if name = "ST"
                st = value
            else if name = "MX"
                v = CastleParseDigits(value, 3)
                if v <> invalid then mx = v
            end if
        end if
    end for
    if st = invalid then return invalid
    return { st: st, mx: mx }
end function

function CastleSsdpWanted(st as string) as boolean
    return st = CastleSsdpSt() or st = "ssdp:all"
end function

' Header values must stay on one line.
function CastleSsdpSafe(s as string) as string
    out = ""
    for i = 1 to Len(s)
        ch = Mid(s, i, 1)
        if Asc(ch) >= 32 then out = out + ch
    end for
    return out
end function

' d: { receiverId, location, server, name }
function CastleSsdpResponse(d as object) as string
    crlf = Chr(13) + Chr(10)
    st = CastleSsdpSt()
    s = "HTTP/1.1 200 OK" + crlf
    s = s + "CACHE-CONTROL: max-age=1800" + crlf
    s = s + "ST: " + st + crlf
    s = s + "USN: uuid:" + d.receiverId + "::" + st + crlf
    s = s + "LOCATION: " + d.location + crlf
    s = s + "SERVER: " + d.server + crlf
    s = s + "X-CRP-NAME: " + CastleSsdpSafe(d.name) + crlf + crlf
    return s
end function

function CastleSsdpNotify(d as object, alive as boolean) as string
    crlf = Chr(13) + Chr(10)
    st = CastleSsdpSt()
    s = "NOTIFY * HTTP/1.1" + crlf
    s = s + "HOST: 239.255.255.250:1900" + crlf
    if alive then s = s + "CACHE-CONTROL: max-age=1800" + crlf
    s = s + "NT: " + st + crlf
    if alive then s = s + "NTS: ssdp:alive" + crlf else s = s + "NTS: ssdp:byebye" + crlf
    s = s + "USN: uuid:" + d.receiverId + "::" + st + crlf
    if alive
        s = s + "LOCATION: " + d.location + crlf
        s = s + "SERVER: " + d.server + crlf
        s = s + "X-CRP-NAME: " + CastleSsdpSafe(d.name) + crlf
    end if
    return s + crlf
end function
