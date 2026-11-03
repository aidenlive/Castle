' Crockford base32 pairing codes and PINs, derived from random hex.

function CrockfordAlphabet() as string
    return "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
end function

' Takes 5 bits per character from the hex string (needs ceil(length*5/4) digits).
function CrockfordFromHex(hex as string, length as integer) as string
    a = CrockfordAlphabet()
    out = ""
    acc = 0
    bits = 0
    i = 1
    while Len(out) < length and i <= Len(hex)
        acc = ((acc and &hFF) * 16) + CastleHexNibble(Mid(hex, i, 1))
        bits = bits + 4
        i = i + 1
        if bits >= 5
            bits = bits - 5
            out = out + Mid(a, ((acc >> bits) and 31) + 1, 1)
        end if
    end while
    return out
end function

function CrockfordIsCode(v as dynamic) as boolean
    if not CastleIsString(v) or Len(v) <> 10 then return false
    a = CrockfordAlphabet()
    for i = 1 to 10
        if Instr(1, a, Mid(v, i, 1)) = 0 then return false
    end for
    return true
end function

' Four decimal digits from 7 hex digits (28 bits; the modulo bias is < 0.004%).
function CastlePinFromHex(hex as string) as string
    v = 0
    for i = 1 to 7
        v = v * 16 + CastleHexNibble(Mid(hex, i, 1))
    end for
    s = (v mod 10000).ToStr()
    while Len(s) < 4
        s = "0" + s
    end while
    return s
end function
