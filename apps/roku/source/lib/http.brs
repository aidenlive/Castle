' Incremental HTTP/1.1 request parser and response helpers.
' Feed it whatever the socket delivered; it answers "more", one request, or
' an error to send before closing. One request per connection: the server
' closes after each response (crp-v1.md §1 lets receivers do that).

function CastleHttpParser(maxBody as integer, newBuffer as object) as object
    return {
        buf: newBuffer,
        maxBody: maxBody,
        maxHeader: 8192,
        scan: 0,
        bodyStart: -1,
        contentLength: 0,
        req: invalid
    }
end function

' Appends count bytes of chunk and tries to complete a request.
' Returns { kind: "more" } | { kind: "request", request } |
' { kind: "error", status, code, message, drain } where drain is how many
' further body bytes the client has announced (read and drop them before closing).
function CastleHttpFeed(p as object, chunk as object, count as integer) as object
    buf = p.buf
    for i = 0 to count - 1
        buf.Push(chunk[i])
    end for
    total = buf.Count()

    if p.bodyStart < 0
        headEnd = -1
        sepLen = 0
        i = p.scan - 3
        if i < 0 then i = 0
        while i < total
            if buf[i] = 10
                if i + 2 < total and buf[i + 1] = 13 and buf[i + 2] = 10 and i >= 1 and buf[i - 1] = 13
                    headEnd = i - 1
                    sepLen = 4
                    exit while
                else if i + 1 < total and buf[i + 1] = 10
                    headEnd = i
                    sepLen = 2
                    exit while
                end if
            end if
            i = i + 1
        end while
        if headEnd < 0
            p.scan = total
            if total > p.maxHeader then return CastleHttpError(400, "bad_request", "Request headers are too large.", 0)
            return { kind: "more" }
        end if
        if headEnd > p.maxHeader then return CastleHttpError(400, "bad_request", "Request headers are too large.", 0)

        head = CastleHttpParseHead(CastleUtf8Decode(buf, 0, headEnd))
        if head.error <> invalid then return head.error
        p.req = head.request
        p.bodyStart = headEnd + sepLen

        h = p.req.headers
        if h["transfer-encoding"] <> invalid then return CastleHttpError(400, "bad_request", "Send the body with Content-Length, not chunked.", 0)
        cl = 0
        if h["content-length"] <> invalid
            v = CastleParseDigits(h["content-length"], 12)
            if v = invalid then return CastleHttpError(400, "bad_request", "Content-Length is not a number.", 0)
            if v > p.maxBody
                already = total - p.bodyStart
                return CastleHttpError(413, "payload_too_large", "Request body is over 64 KiB.", v - already)
            end if
            cl = v
        end if
        p.contentLength = cl
    end if

    if total - p.bodyStart < p.contentLength then return { kind: "more" }

    body = []
    if type(buf) = "roByteArray" then body = CreateObject("roByteArray")
    last = p.bodyStart + p.contentLength - 1
    for i = p.bodyStart to last
        body.Push(buf[i])
    end for
    p.req.body = body
    return { kind: "request", request: p.req }
end function

function CastleHttpError(status as integer, code as string, message as string, drain as dynamic) as object
    return { kind: "error", status: status, code: code, message: message, drain: drain }
end function

' Parses the request line and header lines (without the blank line).
function CastleHttpParseHead(text as string) as object
    lines = text.Split(Chr(10))
    if lines.Count() = 0 then return { error: CastleHttpError(400, "bad_request", "Empty request.", 0) }
    first = lines[0]
    if Right(first, 1) = Chr(13) then first = Left(first, Len(first) - 1)
    parts = first.Split(" ")
    if parts.Count() <> 3 then return { error: CastleHttpError(400, "bad_request", "Malformed request line.", 0) }
    method = parts[0]
    target = parts[1]
    version = parts[2]
    if version <> "HTTP/1.1" and version <> "HTTP/1.0" then return { error: CastleHttpError(400, "bad_request", "Only HTTP/1.1 is supported.", 0) }
    if Len(method) = 0 or method <> UCase(method) then return { error: CastleHttpError(400, "bad_request", "Malformed method.", 0) }
    if Left(target, 1) <> "/" then return { error: CastleHttpError(400, "bad_request", "Request target must be a path.", 0) }

    headers = {}
    for li = 1 to lines.Count() - 1
        line = lines[li]
        if Right(line, 1) = Chr(13) then line = Left(line, Len(line) - 1)
        if line <> ""
            colon = Instr(1, line, ":")
            if colon <= 1 then return { error: CastleHttpError(400, "bad_request", "Malformed header line.", 0) }
            name = LCase(Left(line, colon - 1))
            if Instr(1, name, " ") > 0 or Instr(1, name, Chr(9)) > 0 then return { error: CastleHttpError(400, "bad_request", "Malformed header name.", 0) }
            value = Mid(line, colon + 1).Trim()
            if headers.DoesExist(name)
                if name = "content-length" and headers[name] <> value then return { error: CastleHttpError(400, "bad_request", "Conflicting Content-Length headers.", 0) }
                if name <> "content-length" then headers[name] = headers[name] + ", " + value
            else
                headers[name] = value
            end if
        end if
    end for

    q = CastleHttpSplitTarget(target)
    return {
        error: invalid,
        request: { method: method, target: target, path: q.path, query: q.query, version: version, headers: headers, body: invalid }
    }
end function

' "/a/b?x=1&y" -> { path: "/a/b", query: { x: "1", y: "" } }. Later duplicates win.
function CastleHttpSplitTarget(target as string) as object
    query = {}
    query.SetModeCaseSensitive()
    qm = Instr(1, target, "?")
    if qm = 0 then return { path: target, query: query }
    path = Left(target, qm - 1)
    for each pair in Mid(target, qm + 1).Split("&")
        if pair <> ""
            eq = Instr(1, pair, "=")
            if eq = 0
                query[CastleUriDecode(pair)] = ""
            else
                query[CastleUriDecode(Left(pair, eq - 1))] = CastleUriDecode(Mid(pair, eq + 1))
            end if
        end if
    end for
    return { path: path, query: query }
end function

function CastleHttpReason(status as integer) as string
    reasons = {
        "200": "OK", "204": "No Content", "400": "Bad Request", "401": "Unauthorized", "403": "Forbidden",
        "404": "Not Found", "409": "Conflict", "410": "Gone", "413": "Content Too Large", "415": "Unsupported Media Type",
        "429": "Too Many Requests", "500": "Internal Server Error", "503": "Service Unavailable"
    }
    r = reasons[status.ToStr()]
    if r = invalid then return "Status"
    return r
end function

' Status line and headers, ending with the blank line. bodyLength is in bytes.
function CastleHttpHead(status as integer, bodyLength as integer) as string
    crlf = Chr(13) + Chr(10)
    s = "HTTP/1.1 " + status.ToStr() + " " + CastleHttpReason(status) + crlf
    s = s + "X-CRP-Version: 1" + crlf
    if status <> 204
        if bodyLength > 0 then s = s + "Content-Type: application/json; charset=utf-8" + crlf
        s = s + "Content-Length: " + bodyLength.ToStr() + crlf
    end if
    s = s + "Cache-Control: no-store" + crlf
    s = s + "Connection: close" + crlf + crlf
    return s
end function
