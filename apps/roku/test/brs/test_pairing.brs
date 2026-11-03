sub TestBase32()
    T_Eq(CrockfordFromHex("0000000000000", 10), "0000000000", "base32: zero bits")
    T_Eq(CrockfordFromHex("fffffffffffff", 10), "ZZZZZZZZZZ", "base32: all ones")
    ' 0x08 0x86 0x42 = 00001 00010 00011 00100 0010...
    T_Eq(CrockfordFromHex("088642", 4), "1234", "base32: 5-bit groups in order")
    code = CrockfordFromHex("a1b2c3d4e5f60718293a", 10)
    T_Ok(CrockfordIsCode(code), "base32: generated code matches the schema pattern")
    T_Ok(not CrockfordIsCode("7K3M9QX2TU"), "base32: U is excluded")
    T_Ok(not CrockfordIsCode("7K3M9QX2T"), "base32: 9 characters rejected")
    T_Eq(CastlePinFromHex("0000000"), "0000", "pin: zero padded")
    T_Eq(CastlePinFromHex("00004d2"), "1234", "pin: decimal from hex")
    T_Eq(Len(CastlePinFromHex("fffffff")), 4, "pin: always 4 digits")
end sub

function T_Sender(id as string) as object
    return { "senderId": id, "senderName": "Pixel 9", "platform": "android" }
end function

sub TestPairing()
    now& = 1793750400000&
    p = CastlePairing()
    resp = CastlePairingStart(p, T_Sender("and-1"), "p-01", "0427", now&)
    T_Eq(FormatJson(resp), "{""expiresInMs"":120000,""pairingId"":""p-01"",""pinLength"":4}", "pair: start response")

    b = T_Sender("and-1")
    b["pairingId"] = "p-02"
    b["pin"] = "0427"
    r = CastlePairingConfirm(p, b, now&)
    T_Eq(r.err.status, 404, "pair: unknown pairingId is 404")

    b["pairingId"] = "p-01"
    b["pin"] = "1111"
    r = CastlePairingConfirm(p, b, now&)
    T_Eq(r.err.code, "pin_mismatch", "pair: wrong PIN is pin_mismatch")
    T_Eq(r.err.status, 403, "pair: wrong PIN is 403")

    other = T_Sender("and-2")
    other["pairingId"] = "p-01"
    other["pin"] = "0427"
    r = CastlePairingConfirm(p, other, now&)
    T_Eq(r.err.field, "senderId", "pair: a different sender cannot confirm")

    b["pin"] = "0427"
    r = CastlePairingConfirm(p, b, now&)
    T_Ok(r.ok and r.clearedPin, "pair: right PIN pairs and clears the PIN screen")
    r = CastlePairingConfirm(p, b, now&)
    T_Eq(r.err.status, 404, "pair: a PIN works once")

    CastlePairingStart(p, T_Sender("and-1"), "p-03", "0427", now&)
    b["pairingId"] = "p-03"
    b["pin"] = "9999"
    for i = 1 to 4
        r = CastlePairingConfirm(p, b, now&)
    end for
    T_Eq(r.err.status, 403, "pair: fourth wrong PIN still 403")
    r = CastlePairingConfirm(p, b, now&)
    T_Eq(r.err.code, "pairing_locked", "pair: fifth wrong PIN locks")
    b["pin"] = "0427"
    r = CastlePairingConfirm(p, b, now&)
    T_Eq(r.err.status, 429, "pair: locked even with the right PIN")

    CastlePairingStart(p, T_Sender("and-1"), "p-04", "0427", now&)
    b["pairingId"] = "p-04"
    r = CastlePairingConfirm(p, b, now& + 120001)
    T_Eq(r.err.code, "pairing_expired", "pair: PIN expires after 120 s")
    T_Eq(r.err.status, 410, "pair: expired is 410")

    CastlePairingStart(p, T_Sender("and-1"), "p-05", "0427", now&)
    CastlePairingStart(p, T_Sender("and-1"), "p-06", "1234", now&)
    b["pairingId"] = "p-05"
    r = CastlePairingConfirm(p, b, now&)
    T_Eq(r.err.status, 404, "pair: a new start replaces the pending one")

    CastlePairingSetCode(p, "7K3M9QX2TA", now&)
    c = T_Sender("ios-1")
    c["code"] = "7K3M9QX2TB"
    r = CastlePairingConfirm(p, c, now&)
    T_Eq(r.err.code, "pin_mismatch", "pair: wrong code is pin_mismatch")
    c["code"] = "7K3M9QX2TA"
    r = CastlePairingConfirm(p, c, now&)
    T_Ok(r.ok and r.rotateCode, "pair: right code pairs and asks for a new code")
    r = CastlePairingConfirm(p, c, now& + 600001)
    T_Eq(r.err.code, "pairing_expired", "pair: code expires after 10 minutes")
    T_Ok(r.rotateCode, "pair: expired code asks for a new code")
end sub
