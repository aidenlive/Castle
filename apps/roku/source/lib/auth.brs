' CRP request signing (crp-v1.md §4): canonical string, clock window, replay
' cache. The HMAC and SHA-256 themselves are in source/lib/device.brs because
' they need roHMAC and roEVPDigest.

function CrpSignWindowMs() as integer
    return 120000
end function

function CrpCanonical(method as string, target as string, timestamp as string, bodySha256Hex as string) as string
    lf = Chr(10)
    return UCase(method) + lf + target + lf + timestamp + lf + bodySha256Hex
end function

' X-CRP-Timestamp: 1-16 digits within the window of nowMs.
function CrpTimestampOk(ts as dynamic, nowMs as longinteger) as boolean
    if not CastleIsString(ts) then return false
    v = CastleParseDigits(ts, 16)
    if v = invalid then return false
    d = nowMs - v
    if d < 0 then d = -d
    return d <= CrpSignWindowMs()
end function

' Constant-time comparison of two lowercase hex signatures.
function CrpSafeEqual(a as string, b as string) as boolean
    if Len(a) <> Len(b) then return false
    diff = 0
    for i = 1 to Len(a)
        diff = diff or CastleXor(Asc(Mid(a, i, 1)), Asc(Mid(b, i, 1)))
    end for
    return diff = 0
end function

function CrpIsHexSignature(s as dynamic) as boolean
    if not CastleIsString(s) or Len(s) <> 64 then return false
    for i = 1 to 64
        if CastleHexNibble(Mid(s, i, 1)) < 0 then return false
    end for
    return true
end function

' Accepted signatures, each remembered for the signing window.
function CrpReplayCache() as object
    c = { seen: {}, count: 0 }
    c.seen.SetModeCaseSensitive()
    return c
end function

function CrpReplaySeen(c as object, signature as string, nowMs as longinteger) as boolean
    expiresAt = c.seen[signature]
    return expiresAt <> invalid and expiresAt >= nowMs
end function

sub CrpReplayAdd(c as object, signature as string, nowMs as longinteger)
    if c.count >= 512 then CrpReplayPrune(c, nowMs)
    c.seen[signature] = nowMs + CrpSignWindowMs()
    c.count = c.seen.Count()
end sub

sub CrpReplayPrune(c as object, nowMs as longinteger)
    keep = {}
    keep.SetModeCaseSensitive()
    for each k in c.seen
        if c.seen[k] >= nowMs then keep[k] = c.seen[k]
    end for
    c.seen = keep
    c.count = keep.Count()
end sub
