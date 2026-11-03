' CrpRoute end to end without sockets: pairing, signing (fixture vectors),
' long-poll decisions, command validation and the 60 s duplicate cache.

function T_RandomHex() as string
    g = GetGlobalAA()
    if g.tRand = invalid then g.tRand = 0
    g.tRand = g.tRand + 1
    return TSha256Hex(CastleAsciiBytes("seed-" + g.tRand.ToStr()))
end function

function T_Crypto() as object
    return { sha256Hex: TSha256Hex, hmacHex: THmacHex, randomHex: T_RandomHex }
end function

function T_Facts() as object
    return { id: "rk-YJ00AB123456", model: "4802X", appVersion: "0.1.0", defaultName: "Den", server: "Roku/14.5 UPnP/1.1 Castle/0.1.0", bootId: "b-0123456789ab" }
end function

function T_Req(method as string, target as string, body as string, headers as object) as object
    q = CastleHttpSplitTarget(target)
    h = {}
    for each k in headers
        h[LCase(k)] = headers[k]
    end for
    return { method: method, target: target, path: q.path, query: q.query, headers: h, body: CastleUtf8Bytes(body), bodyText: body }
end function

function T_Signed(method as string, target as string, body as string, sid as string, secret as string, ts as string) as object
    key = CastleBase64UrlDecode(secret)
    sig = THmacHex(key, CrpCanonical(method, target, ts, TSha256Hex(CastleUtf8Bytes(body))))
    return T_Req(method, target, body, { "X-CRP-Sender": sid, "X-CRP-Timestamp": ts, "X-CRP-Signature": sig })
end function

function T_Code(a as object) as string
    j = ParseJson(a.json)
    if j = invalid or j["error"] = invalid then return ""
    return j["error"]["code"]
end function

function T_EventTypes(ctx as object) as string
    s = ""
    for each e in CrpRouterTakeEvents(ctx)
        if s <> "" then s = s + ","
        s = s + e.type
    end for
    return s
end function

sub TestRouter()
    T_Eq(TSha256Hex([]), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "sha256 (test helper): empty string")
    doc = ParseJson(ReadAsciiFile("pkg:/fixtures/signing.json"))
    key = CastleBase64UrlDecode(doc["secret"])
    for each v in doc["vectors"]
        T_Eq(TSha256Hex(CastleUtf8Bytes(v["body"])), v["bodySha256"], "sha256 (test helper): body of " + v["name"])
        T_Eq(THmacHex(key, v["canonical"]), v["signature"], "hmac (test helper): " + v["name"])
    end for

    now = 1793750400000&
    ctx = CrpRouterNew(T_Facts(), T_Caps(), "Living Room", "192.168.1.40", 47630, [], T_Crypto(), now)
    T_Eq(T_EventTypes(ctx), "code", "router: a pairing code exists at start")
    T_Ok(CrockfordIsCode(ctx.pairing.code.value), "router: code is Crockford base32")
    T_Eq(CrpRouterPairUrl(ctx), "castle://pair?r=rk-YJ00AB123456&h=192.168.1.40&p=47630&c=" + ctx.pairing.code.value + "&n=Living%20Room", "router: pair URL")
    CrpRouterSetStatus(ctx, 5, "{""seq"":5}")

    a = CrpRoute(ctx, T_Req("GET", "/crp/v1/info", "", {}), now)
    T_Eq(a.status, 200, "router: info is 200 unauthenticated")
    print "SCHEMA Info " + a.json
    T_Eq(ParseJson(a.json)["serverTime"], now, "router: serverTime is the receiver clock")
    T_Eq(ParseJson(a.json)["bootId"], "b-0123456789ab", "router: info carries bootId")
    a = CrpRoute(ctx, T_Req("GET", "/crp/v1/nope", "", {}), now)
    T_Ok(a.status = 404 and T_Code(a) = "not_found", "router: unknown path is 404 not_found")
    a = CrpRoute(ctx, T_Req("POST", "/crp/v1/info", "", {}), now)
    T_Eq(a.status, 404, "router: wrong method is 404")

    ' -- PIN pairing
    a = CrpRoute(ctx, T_Req("POST", "/crp/v1/pair/start", "{""senderId"":""and-1"",""platform"":""android""}", {}), now)
    T_Ok(a.status = 400 and T_Code(a) = "bad_request", "router: pair/start without senderName is 400")
    a = CrpRoute(ctx, T_Req("POST", "/crp/v1/pair/start", "{""senderId"":", {}), now)
    T_Eq(T_Code(a), "bad_request", "router: pair/start invalid JSON is 400")
    a = CrpRoute(ctx, T_Req("POST", "/crp/v1/pair/start", "{""senderId"":""and-1"",""senderName"":""Pixel 9"",""platform"":""android""}", {}), now)
    T_Eq(a.status, 200, "router: pair/start")
    print "SCHEMA PairStartResponse " + a.json
    start = ParseJson(a.json)
    ev = CrpRouterTakeEvents(ctx)
    T_Ok(ev.Count() = 1 and ev[0].type = "pin" and ev[0].senderName = "Pixel 9", "router: PIN screen requested with the sender name")
    pin = ev[0].pin
    wrong = Right("000" + ((pin.ToInt() + 1) mod 10000).ToStr(), 4)
    a = CrpRoute(ctx, T_Req("POST", "/crp/v1/pair/confirm", "{""senderId"":""and-1"",""senderName"":""Pixel 9"",""platform"":""android"",""pairingId"":""" + start["pairingId"] + """,""pin"":""" + wrong + """}", {}), now)
    T_Ok(a.status = 403 and T_Code(a) = "pin_mismatch", "router: wrong PIN is 403 pin_mismatch")
    a = CrpRoute(ctx, T_Req("POST", "/crp/v1/pair/confirm", "{""senderId"":""and-1"",""senderName"":""Pixel 9"",""platform"":""android"",""pairingId"":""" + start["pairingId"] + """,""pin"":""" + pin + """}", {}), now)
    T_Eq(a.status, 200, "router: right PIN pairs")
    print "SCHEMA PairConfirmResponse " + a.json
    pc = ParseJson(a.json)
    secret = pc["secret"]
    T_Eq(pc["receiverId"], "rk-YJ00AB123456", "router: receiverId matches info")
    T_Eq(Len(secret), 43, "router: secret is 32 bytes base64url")
    T_Eq(T_EventTypes(ctx), "hidePin,senders,paired", "router: PIN closes, sender saved, toast")

    ' -- signing
    ts = now.ToStr()
    a = CrpRoute(ctx, T_Req("GET", "/crp/v1/status", "", {}), now)
    T_Ok(a.status = 401 and T_Code(a) = "unauthorized", "router: unsigned status is 401")
    r = T_Signed("GET", "/crp/v1/status", "", "and-1", secret, ts)
    r.headers["x-crp-signature"] = String(64, "0")
    T_Eq(CrpRoute(ctx, r, now).status, 401, "router: wrong signature is 401")
    T_Eq(CrpRoute(ctx, T_Signed("GET", "/crp/v1/status", "", "and-1", doc["secret"], ts), now).status, 401, "router: wrong secret is 401")
    T_Eq(CrpRoute(ctx, T_Signed("GET", "/crp/v1/status", "", "conf-nobody", secret, ts), now).status, 401, "router: unknown sender is 401")
    T_Eq(CrpRoute(ctx, T_Signed("GET", "/crp/v1/status", "", "and-1", secret, (now - 600000).ToStr()), now).status, 401, "router: 10-minute-old timestamp is 401")
    r = T_Signed("GET", "/crp/v1/status", "", "and-1", secret, ts)
    a = CrpRoute(ctx, r, now)
    T_Ok(a.status = 200 and a.json = "{""seq"":5}", "router: signed status is 200")
    T_Eq(CrpRoute(ctx, r, now).status, 401, "router: replayed request is 401")
    r = T_Signed("GET", "/crp/v1/status", "", "and-1", secret, ts)
    r.headers["x-crp-signature"] = UCase(r.headers["x-crp-signature"])
    T_Eq(CrpRoute(ctx, r, now + 1).status, 401, "router: uppercase copy of a used signature is still a replay")
    r = T_Signed("GET", "/crp/v1/status?since=1", "", "and-1", secret, ts)
    r.target = "/crp/v1/status?since=2"
    T_Eq(CrpRoute(ctx, r, now).status, 401, "router: query is covered by the signature")

    ' -- fixture vectors, with the fixture secret paired as and-fx
    fx = CrpRouterNew(T_Facts(), T_Caps(), "Den", "192.168.1.40", 47630, [{ "senderId": "and-fx", "senderName": "Fx", "platform": "android", "secret": doc["secret"] }], T_Crypto(), now)
    CrpRouterSetStatus(fx, 0, "{""seq"":0}")
    kinds = { "GET": "hold", "POST": "command", "DELETE": "respond" }
    for each v in doc["vectors"]
        r = T_Req(v["method"], v["path"], v["body"], { "X-CRP-Sender": "and-fx", "X-CRP-Timestamp": v["timestamp"], "X-CRP-Signature": v["signature"] })
        a = CrpRoute(fx, r, CastleParseDigits(v["timestamp"], 16))
        ok = a.kind = kinds[v["method"]]
        if a.kind = "respond" and v["method"] = "DELETE" then ok = a.status = 204
        T_Ok(ok, "router: fixture vector accepted: " + v["name"] + " (" + a.kind + ")")
    end for
    T_Eq(fx.senders.Count(), 0, "router: delete pair vector forgets the sender")

    ' -- long-poll
    sign = function(ctx as object, target as string, secret as string, t as longinteger) as object
        return CrpRoute(ctx, T_Signed("GET", target, "", "and-1", secret, t.ToStr()), t)
    end function
    a = sign(ctx, "/crp/v1/status?since=5&waitMs=1000", secret, now + 10)
    T_Ok(a.kind = "hold" and a.waitMs = 1000 and a.since = 5, "router: since = seq holds")
    a = sign(ctx, "/crp/v1/status?since=4&waitMs=1000", secret, now + 11)
    T_Eq(a.status, 200, "router: since < seq answers at once")
    a = sign(ctx, "/crp/v1/status?since=5&waitMs=0", secret, now + 12)
    T_Eq(a.status, 200, "router: waitMs 0 answers at once")
    a = sign(ctx, "/crp/v1/status?since=5&waitMs=90000", secret, now + 13)
    T_Eq(a.waitMs, 25000, "router: waitMs capped at 25 s")
    ctx.pollCount = 4
    a = sign(ctx, "/crp/v1/status?since=5&waitMs=1000", secret, now + 14)
    T_Ok(a.status = 429 and T_Code(a) = "rate_limited", "router: fifth long-poll is 429 rate_limited")
    ctx.pollCount = 0
    a = sign(ctx, "/crp/v1/status?since=x", secret, now + 15)
    T_Eq(a.status, 400, "router: malformed since is 400")

    ' -- commands
    cmd = function(ctx as object, body as string, secret as string, t as longinteger) as object
        return CrpRoute(ctx, T_Signed("POST", "/crp/v1/commands", body, "and-1", secret, t.ToStr()), t)
    end function
    a = cmd(ctx, "{""id"":""x1"",""type"":""rewind""}", secret, now + 20)
    T_Ok(a.status = 400 and T_Code(a) = "unsupported_command", "router: unknown type is 400 unsupported_command")
    a = cmd(ctx, "{""id"":", secret, now + 21)
    T_Ok(a.status = 400 and T_Code(a) = "bad_request", "router: invalid JSON is 400 bad_request")
    a = cmd(ctx, "{""id"":""x2"",""type"":""load"",""items"":[{""id"":""f"",""url"":""file:///x.mp4"",""kind"":""video"",""format"":""progressive"",""container"":""mp4"",""title"":""x""}]}", secret, now + 22)
    T_Ok(a.status = 400 and T_Code(a) = "bad_request", "router: file URL is 400 bad_request")
    a = cmd(ctx, "{""id"":""x3"",""type"":""load"",""items"":[{""id"":""u"",""url"":""http://h/u.webm"",""kind"":""video"",""format"":""progressive"",""container"":""webm"",""title"":""x""}]}", secret, now + 23)
    T_Ok(a.status = 415 and T_Code(a) = "unsupported_media" and ParseJson(a.json)["error"]["field"] = "items[0].container", "router: webm is 415 naming items[0].container")
    a = cmd(ctx, "{""id"":""x4"",""type"":""setVolume"",""level"":0.5}", secret, now + 24)
    T_Ok(a.status = 400 and T_Code(a) = "unsupported_command", "router: setVolume without the capability is 400 unsupported_command")
    a = cmd(ctx, "{""id"":""c-1"",""type"":""play""}", secret, now + 25)
    T_Ok(a.kind = "command" and a.key = "and-1|c-1" and a.senderId = "and-1", "router: valid command is forwarded")
    CrpRouterCommandDone(ctx, a.key, 200, "{""id"":""c-1"",""ok"":true}", now + 26)
    a = cmd(ctx, "{""id"":""c-1"",""type"":""play""}", secret, now + 27)
    T_Ok(a.kind = "respond" and a.json = "{""id"":""c-1"",""ok"":true}", "router: duplicate id within 60 s gets the cached result")
    a = cmd(ctx, "{""id"":""c-1"",""type"":""play""}", secret, now + 60030)
    T_Eq(a.kind, "command", "router: duplicate id after 60 s is applied again")
    CrpRouterCommandDone(ctx, "and-1|c-9", 409, "{}", now)
    a = cmd(ctx, "{""id"":""c-9"",""type"":""play""}", secret, now + 60031)
    T_Eq(a.kind, "command", "router: failed results are not cached")

    ' -- QR code pairing
    code = ctx.pairing.code.value
    body = "{""senderId"":""ios-1"",""senderName"":""iPhone"",""platform"":""ios"",""code"":""" + code + """}"
    a = CrpRoute(ctx, T_Req("POST", "/crp/v1/pair/confirm", body, {}), now + 100)
    T_Eq(a.status, 200, "router: QR code pairs")
    T_Ok(ctx.pairing.code.value <> code, "router: code rotates after use")
    T_Ok(Instr(1, T_EventTypes(ctx), "code") > 0, "router: new code published")
    a = CrpRoute(ctx, T_Req("POST", "/crp/v1/pair/confirm", body, {}), now + 101)
    T_Eq(a.status, 403, "router: a used code no longer pairs")
    T_Eq(ctx.senders.Count(), 2, "router: two phones paired")
    old = ctx.pairing.code.value
    CrpRouterTick(ctx, now + 100 + 600001)
    T_Ok(ctx.pairing.code.value <> old, "router: code rotates every 10 minutes")

    ' -- unpair
    a = CrpRoute(ctx, T_Signed("DELETE", "/crp/v1/pair", "", "and-1", secret, (now + 200).ToStr()), now + 200)
    T_Eq(a.status, 204, "router: unpair is 204")
    T_Eq(a.json, "", "router: 204 has no body")
    a = sign(ctx, "/crp/v1/status", secret, now + 201)
    T_Eq(a.status, 401, "router: secret stops working after unpair")
    T_Eq(ctx.senders.Count(), 1, "router: the other phone stays paired")
end sub
