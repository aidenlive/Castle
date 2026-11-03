' PIN and code pairing state (crp-v1.md §3). Randomness comes from the caller
' so that the rules are testable.

function CastlePairingPinMs() as integer
    return 120000
end function

function CastlePairingCodeMs() as integer
    return 600000
end function

function CastlePairing() as object
    return { pending: invalid, code: invalid }
end function

' Replaces any pending PIN. Returns the PairStartResponse AA.
function CastlePairingStart(p as object, req as object, pairingId as string, pin as string, nowMs as longinteger) as object
    p.pending = {
        pairingId: pairingId,
        pin: pin,
        senderId: req["senderId"],
        senderName: req["senderName"],
        platform: req["platform"],
        expiresAt: nowMs + CastlePairingPinMs(),
        attempts: 0
    }
    return { "pairingId": pairingId, "expiresInMs": CastlePairingPinMs(), "pinLength": 4 }
end function

sub CastlePairingSetCode(p as object, code as string, nowMs as longinteger)
    p.code = { value: code, expiresAt: nowMs + CastlePairingCodeMs() }
end sub

function CastlePairingCodeExpired(p as object, nowMs as longinteger) as boolean
    return p.code = invalid or nowMs > p.code.expiresAt
end function

sub CastlePairingCancel(p as object)
    p.pending = invalid
end sub

' b is a schema-valid PairConfirmRequest.
' Returns { ok, err, rotateCode, clearedPin }. rotateCode: the caller must issue
' a new code (used or expired). clearedPin: the PIN screen should close.
function CastlePairingConfirm(p as object, b as object, nowMs as longinteger) as object
    r = { ok: false, err: invalid, rotateCode: false, clearedPin: false }
    if b.DoesExist("code")
        if CastlePairingCodeExpired(p, nowMs)
            r.rotateCode = true
            r.err = CrpErr(410, "pairing_expired", "That code has expired. Scan the new one on the TV.", invalid)
            return r
        end if
        if not CrpSafeEqual(b["code"], p.code.value)
            r.err = CrpErr(403, "pin_mismatch", "That code doesn't match the one on the TV.", invalid)
            return r
        end if
        r.ok = true
        r.rotateCode = true
        return r
    end if

    pe = p.pending
    if pe = invalid or pe.pairingId <> b["pairingId"]
        r.err = CrpErr(404, "not_found", "Unknown pairing. Start again.", "pairingId")
        return r
    end if
    if nowMs > pe.expiresAt
        p.pending = invalid
        r.clearedPin = true
        r.err = CrpErr(410, "pairing_expired", "That PIN has expired. Start again for a new one.", invalid)
        return r
    end if
    if pe.attempts >= 5
        r.err = CrpErr(429, "pairing_locked", "Too many wrong PINs. Start again for a new one.", invalid)
        return r
    end if
    if b["senderId"] <> pe.senderId
        r.err = CrpBad("senderId", "senderId differs from pair/start.")
        return r
    end if
    if not CrpSafeEqual(b["pin"], pe.pin)
        pe.attempts = pe.attempts + 1
        if pe.attempts >= 5
            r.clearedPin = true
            r.err = CrpErr(429, "pairing_locked", "Too many wrong PINs. Start again for a new one.", invalid)
        else
            r.err = CrpErr(403, "pin_mismatch", "That PIN doesn't match the one on the TV.", invalid)
        end if
        return r
    end if
    p.pending = invalid
    r.ok = true
    r.clearedPin = true
    return r
end function
