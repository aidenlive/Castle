sub TestAuth()
    doc = ParseJson(ReadAsciiFile("pkg:/fixtures/signing.json"))
    T_Ok(doc <> invalid, "signing: fixture loaded")
    if doc = invalid then return
    T_Eq(CastleHex(CastleBase64UrlDecode(doc["secret"])), doc["secretHex"], "signing: secret decodes to secretHex")
    for each v in doc["vectors"]
        T_Eq(CrpCanonical(v["method"], v["path"], v["timestamp"], v["bodySha256"]), v["canonical"], "signing: canonical string for " + v["name"])
        ' brs FormatJson leaves newlines raw; send them as \n text.
        print "HMAC " + FormatJson({ "name": v["name"], "canonical": CrpCanonical(v["method"], v["path"], v["timestamp"], v["bodySha256"]).Replace(Chr(10), "\n"), "signature": v["signature"] })
        bodyHex = CastleHex(CastleUtf8Bytes(v["body"]))
        print "BODY " + FormatJson({ "name": v["name"], "hex": bodyHex, "sha": v["bodySha256"] })
    end for

    now& = 1793750400000&
    T_Ok(CrpTimestampOk("1793750400000", now&), "signing: same time accepted")
    T_Ok(CrpTimestampOk("1793750520000", now&), "signing: +120 s accepted")
    T_Ok(not CrpTimestampOk("1793750520001", now&), "signing: +120.001 s rejected")
    T_Ok(not CrpTimestampOk("1793749800000", now&), "signing: 10 min old rejected")
    T_Ok(not CrpTimestampOk("17937504000x0", now&), "signing: non-digits rejected")
    T_Ok(not CrpTimestampOk(invalid, now&), "signing: missing timestamp rejected")

    sig = "d1621e9d40e361ef60d30d7c3fa6e4e10e44160ee2a18d2f3f384aad82a04631"
    T_Ok(CrpSafeEqual(sig, sig), "signing: equal signatures match")
    T_Ok(not CrpSafeEqual(sig, "e" + Mid(sig, 2)), "signing: one differing digit fails")
    T_Ok(not CrpSafeEqual(sig, Left(sig, 63)), "signing: length mismatch fails")
    T_Ok(CrpIsHexSignature(sig), "signing: hex signature shape")
    T_Ok(not CrpIsHexSignature(String(64, "z")), "signing: non-hex refused")

    c = CrpReplayCache()
    T_Ok(not CrpReplaySeen(c, sig, now&), "replay: new signature")
    CrpReplayAdd(c, sig, now&)
    T_Ok(CrpReplaySeen(c, sig, now& + 1000), "replay: same signature within window refused")
    T_Ok(not CrpReplaySeen(c, sig, now& + 120001), "replay: forgotten after the window")
    CrpReplayPrune(c, now& + 120001)
    T_Eq(c.count, 0, "replay: prune drops expired entries")
end sub
