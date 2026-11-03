function T_FeedAll(p as object, s as string, n as integer) as object
    r = { kind: "more" }
    for each c in T_Chunks(s, n)
        r = CastleHttpFeed(p, c, c.Count())
        if r.kind <> "more" then return r
    end for
    return r
end function

sub TestHttp()
    crlf = Chr(13) + Chr(10)
    req = "GET /crp/v1/status?since=41&waitMs=20000 HTTP/1.1" + crlf + "Host: tv" + crlf + "X-CRP-Sender: and-1" + crlf + crlf

    p = CastleHttpParser(65536, [])
    r = T_FeedAll(p, req, 1)
    T_Eq(r.kind, "request", "http: one byte at a time completes a GET")
    T_Eq(r.request.method, "GET", "http: method")
    T_Eq(r.request.target, "/crp/v1/status?since=41&waitMs=20000", "http: raw target kept for signing")
    T_Eq(r.request.path, "/crp/v1/status", "http: path without query")
    T_Eq(r.request.query["since"], "41", "http: query since")
    T_Eq(r.request.query["waitMs"], "20000", "http: query waitMs")
    T_Eq(r.request.headers["x-crp-sender"], "and-1", "http: header names lowercased")
    T_Eq(r.request.body.Count(), 0, "http: no body")

    body = "{""id"":""cmd-2"",""title"":""Café — día 1""}"
    blen = CastleUtf8Bytes(body).Count()
    post = "POST /crp/v1/commands HTTP/1.1" + crlf + "Content-Length: " + blen.ToStr() + crlf + crlf + body
    p = CastleHttpParser(65536, [])
    r = T_FeedAll(p, post, 7)
    T_Eq(r.kind, "request", "http: POST across 7-byte reads")
    T_Eq(CastleUtf8Decode(r.request.body, 0, r.request.body.Count()), body, "http: UTF-8 body bytes intact")

    p = CastleHttpParser(65536, [])
    r = T_FeedAll(p, "POST /x HTTP/1.1" + crlf + "Content-Length: 10" + crlf + crlf + "abc", 64)
    T_Eq(r.kind, "more", "http: waits for the rest of the body")

    p = CastleHttpParser(65536, [])
    r = T_FeedAll(p, "POST /crp/v1/commands HTTP/1.1" + crlf + "Content-Length: 71680" + crlf + crlf + "xxxx", 64)
    T_Eq(r.kind, "error", "http: oversize body is an error before it arrives")
    T_Eq(r.status, 413, "http: oversize is 413")
    T_Eq(r.code, "payload_too_large", "http: oversize code")
    T_Eq(r.drain, 71676, "http: drain counts the bytes still coming")

    p = CastleHttpParser(65536, [])
    r = T_FeedAll(p, "GET /a HTTP/1.1" + Chr(10) + "Host: x" + Chr(10) + Chr(10), 3)
    T_Eq(r.kind, "request", "http: bare LF line endings accepted")

    p = CastleHttpParser(65536, [])
    r = T_FeedAll(p, "GARBAGE" + crlf + crlf, 64)
    T_Eq(r.status, 400, "http: malformed request line is 400")

    p = CastleHttpParser(65536, [])
    r = T_FeedAll(p, "GET http://x/ HTTP/1.1" + crlf + crlf, 64)
    T_Eq(r.status, 400, "http: absolute-form target refused")

    p = CastleHttpParser(65536, [])
    r = T_FeedAll(p, "POST /a HTTP/1.1" + crlf + "Transfer-Encoding: chunked" + crlf + crlf, 64)
    T_Eq(r.status, 400, "http: chunked bodies refused")

    p = CastleHttpParser(65536, [])
    r = T_FeedAll(p, "POST /a HTTP/1.1" + crlf + "Content-Length: 1x" + crlf + crlf, 64)
    T_Eq(r.status, 400, "http: bad Content-Length refused")

    big = "GET / HTTP/1.1" + crlf + "X: " + String(9000, "a")
    p = CastleHttpParser(65536, [])
    r = T_FeedAll(p, big, 1024)
    T_Eq(r.status, 400, "http: header block over 8 KiB refused")

    head = CastleHttpHead(200, 12)
    T_Ok(Instr(1, head, "X-CRP-Version: 1" + crlf) > 0, "http: every response has X-CRP-Version")
    T_Ok(Instr(1, head, "Content-Length: 12" + crlf) > 0, "http: content length")
    T_Ok(Right(head, 4) = crlf + crlf, "http: head ends with blank line")
    head = CastleHttpHead(204, 0)
    T_Ok(Instr(1, head, "Content-Length") = 0, "http: 204 has no Content-Length")
    T_Ok(Left(head, 25) = "HTTP/1.1 204 No Content" + crlf, "http: 204 status line")

    q = CastleHttpSplitTarget("/p?a=%41&b&a=2")
    T_Eq(q.query["a"], "2", "http: later duplicate query value wins")
    T_Eq(q.query["b"], "", "http: valueless query key")
end sub
