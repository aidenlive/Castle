' Pure helpers shared by every thread. No SceneGraph, no device APIs.
' Byte buffers are roArray of Integer (0-255) so the same code runs in the
' brs test interpreter; on device, roByteArray works wherever only Count()
' and [i] are used.

function CastleXor(a as integer, b as integer) as integer
    return (a or b) - (a and b)
end function

function CastleIsString(v as dynamic) as boolean
    t = type(v)
    return t = "String" or t = "roString"
end function

function CastleIsBool(v as dynamic) as boolean
    t = type(v)
    return t = "Boolean" or t = "roBoolean"
end function

function CastleIsArray(v as dynamic) as boolean
    return type(v) = "roArray"
end function

function CastleIsObject(v as dynamic) as boolean
    return type(v) = "roAssociativeArray"
end function

function CastleIsNull(v as dynamic) as boolean
    t = type(v)
    return t = "Invalid" or t = "roInvalid" or t = "<uninitialized>"
end function

' JSON Schema "integer": integral numbers, including 3.0 from a float parse.
function CastleIsInteger(v as dynamic) as boolean
    t = type(v)
    if t = "Integer" or t = "roInt" or t = "roInteger" or t = "LongInteger" or t = "roLongInteger" then return true
    if t = "Float" or t = "roFloat" or t = "Double" or t = "roDouble" or t = "roIntrinsicDouble"
        if v > 2147483647 or v < -2147483648 then return false
        return v = Int(v)
    end if
    return false
end function

function CastleIsNumber(v as dynamic) as boolean
    if CastleIsInteger(v) then return true
    t = type(v)
    return t = "Float" or t = "roFloat" or t = "Double" or t = "roDouble" or t = "roIntrinsicDouble"
end function

function CastleContains(list as object, v as dynamic) as boolean
    for each x in list
        if x = v then return true
    end for
    return false
end function

function CastleStartsWith(s as string, prefix as string) as boolean
    return Left(s, Len(prefix)) = prefix
end function

function CastleTrim(s as string) as string
    return s.Trim()
end function

' Parses a run of ASCII digits into a LongInteger; invalid on anything else.
function CastleParseDigits(s as string, maxLen as integer) as dynamic
    n = Len(s)
    if n = 0 or n > maxLen then return invalid
    v& = 0
    for i = 1 to n
        c = Asc(Mid(s, i, 1))
        if c < 48 or c > 57 then return invalid
        v& = v& * 10 + (c - 48)
    end for
    return v&
end function

' Optional leading "-", then digits.
function CastleParseInt(s as string, maxLen as integer) as dynamic
    if Left(s, 1) = "-"
        v = CastleParseDigits(Mid(s, 2), maxLen)
        if v = invalid then return invalid
        return -v
    end if
    return CastleParseDigits(s, maxLen)
end function

' ---- UTF-8 ---------------------------------------------------------------

' Code points of s, combining UTF-16 surrogate pairs (the brs interpreter
' hands them out separately; Roku OS returns whole code points).
function CastleCodePoints(s as string) as object
    out = []
    n = Len(s)
    i = 1
    while i <= n
        c = Asc(Mid(s, i, 1))
        if c < 0 then c = c + 65536
        if c >= &hD800 and c <= &hDBFF and i < n
            d = Asc(Mid(s, i + 1, 1))
            if d < 0 then d = d + 65536
            if d >= &hDC00 and d <= &hDFFF
                c = &h10000 + (c - &hD800) * 1024 + (d - &hDC00)
                i = i + 1
            end if
        end if
        out.Push(c)
        i = i + 1
    end while
    return out
end function

function CastleUtf8Bytes(s as string) as object
    out = []
    for each c in CastleCodePoints(s)
        if c < &h80
            out.Push(c)
        else if c < &h800
            out.Push(&hC0 or (c >> 6))
            out.Push(&h80 or (c and &h3F))
        else if c < &h10000
            out.Push(&hE0 or (c >> 12))
            out.Push(&h80 or ((c >> 6) and &h3F))
            out.Push(&h80 or (c and &h3F))
        else
            out.Push(&hF0 or (c >> 18))
            out.Push(&h80 or ((c >> 12) and &h3F))
            out.Push(&h80 or ((c >> 6) and &h3F))
            out.Push(&h80 or (c and &h3F))
        end if
    end for
    return out
end function

' Decodes bytes[start .. start+count-1]; malformed sequences become U+FFFD.
function CastleUtf8Decode(bytes as object, start as integer, count as integer) as string
    s = ""
    i = start
    last = start + count
    while i < last
        b = bytes[i]
        cp = &hFFFD
        need = 0
        if b < &h80
            cp = b
        else if (b and &hE0) = &hC0
            cp = b and &h1F
            need = 1
        else if (b and &hF0) = &hE0
            cp = b and &h0F
            need = 2
        else if (b and &hF8) = &hF0
            cp = b and &h07
            need = 3
        end if
        ok = true
        for k = 1 to need
            if i + k >= last
                ok = false
            else
                nb = bytes[i + k]
                if (nb and &hC0) <> &h80
                    ok = false
                else
                    cp = cp * 64 + (nb and &h3F)
                end if
            end if
            if not ok then exit for
        end for
        if ok
            s = s + Chr(cp)
            i = i + 1 + need
        else
            s = s + Chr(&hFFFD)
            i = i + 1
        end if
    end while
    return s
end function

function CastleAsciiBytes(s as string) as object
    out = []
    for i = 1 to Len(s)
        out.Push(Asc(Mid(s, i, 1)) and &hFF)
    end for
    return out
end function

' ---- hex and base64url ------------------------------------------------------

function CastleHex(bytes as object) as string
    digits = "0123456789abcdef"
    s = ""
    for i = 0 to bytes.Count() - 1
        b = bytes[i]
        s = s + Mid(digits, (b >> 4) + 1, 1) + Mid(digits, (b and 15) + 1, 1)
    end for
    return s
end function

function CastleHexNibble(c as string) as integer
    a = Asc(c)
    if a >= 48 and a <= 57 then return a - 48
    if a >= 97 and a <= 102 then return a - 87
    if a >= 65 and a <= 70 then return a - 55
    return -1
end function

' invalid when s is not even-length hex.
function CastleHexToBytes(s as string) as dynamic
    n = Len(s)
    if n mod 2 <> 0 then return invalid
    out = []
    for i = 1 to n step 2
        hi = CastleHexNibble(Mid(s, i, 1))
        lo = CastleHexNibble(Mid(s, i + 1, 1))
        if hi < 0 or lo < 0 then return invalid
        out.Push(hi * 16 + lo)
    end for
    return out
end function

function CastleB64Alphabet() as string
    return "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
end function

' base64url without padding (RFC 4648 §5).
function CastleBase64UrlEncode(bytes as object) as string
    a = CastleB64Alphabet()
    s = ""
    n = bytes.Count()
    i = 0
    while i + 2 < n
        v = bytes[i] * 65536 + bytes[i + 1] * 256 + bytes[i + 2]
        s = s + Mid(a, (v >> 18) + 1, 1) + Mid(a, ((v >> 12) and 63) + 1, 1) + Mid(a, ((v >> 6) and 63) + 1, 1) + Mid(a, (v and 63) + 1, 1)
        i = i + 3
    end while
    rest = n - i
    if rest = 1
        v = bytes[i] * 65536
        s = s + Mid(a, (v >> 18) + 1, 1) + Mid(a, ((v >> 12) and 63) + 1, 1)
    else if rest = 2
        v = bytes[i] * 65536 + bytes[i + 1] * 256
        s = s + Mid(a, (v >> 18) + 1, 1) + Mid(a, ((v >> 12) and 63) + 1, 1) + Mid(a, ((v >> 6) and 63) + 1, 1)
    end if
    return s
end function

' Accepts base64url without padding; invalid on any other character.
function CastleBase64UrlDecode(s as string) as dynamic
    a = CastleB64Alphabet()
    out = []
    acc = 0
    bits = 0
    for i = 1 to Len(s)
        p = Instr(1, a, Mid(s, i, 1))
        if p = 0 then return invalid
        acc = ((acc and &hFFFF) * 64) + (p - 1)
        bits = bits + 6
        if bits >= 8
            bits = bits - 8
            out.Push((acc >> bits) and &hFF)
        end if
    end for
    if bits >= 6 then return invalid
    return out
end function

' ---- URI ------------------------------------------------------------------

' RFC 3986: everything except unreserved characters is %XX of its UTF-8 bytes.
function CastleUriEncode(s as string) as string
    hex = "0123456789ABCDEF"
    out = ""
    for each b in CastleUtf8Bytes(s)
        if (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or (b >= 48 and b <= 57) or b = 45 or b = 46 or b = 95 or b = 126
            out = out + Chr(b)
        else
            out = out + "%" + Mid(hex, (b >> 4) + 1, 1) + Mid(hex, (b and 15) + 1, 1)
        end if
    end for
    return out
end function

' Percent-decoding for query values; malformed escapes are kept literally.
function CastleUriDecode(s as string) as string
    bytes = []
    n = Len(s)
    i = 1
    while i <= n
        c = Mid(s, i, 1)
        if c = "%" and i + 2 <= n
            hi = CastleHexNibble(Mid(s, i + 1, 1))
            lo = CastleHexNibble(Mid(s, i + 2, 1))
            if hi >= 0 and lo >= 0
                bytes.Push(hi * 16 + lo)
                i = i + 3
            else
                bytes.Push(37)
                i = i + 1
            end if
        else
            for each b in CastleUtf8Bytes(c)
                bytes.Push(b)
            end for
            i = i + 1
        end if
    end while
    return CastleUtf8Decode(bytes, 0, bytes.Count())
end function

' ---- time -------------------------------------------------------------------

' Unix epoch milliseconds as LongInteger.
function CastleNowMs() as longinteger
    d = CreateObject("roDateTime")
    s& = d.AsSeconds()
    return s& * 1000 + d.GetMilliseconds()
end function

' ---- colours ----------------------------------------------------------------

' "0xRRGGBBAA" token string to [r, g, b].
function CastleColorRgb(token as string) as object
    h = Mid(token, 3)
    return [CastleHexNibble(Mid(h, 1, 1)) * 16 + CastleHexNibble(Mid(h, 2, 1)), CastleHexNibble(Mid(h, 3, 1)) * 16 + CastleHexNibble(Mid(h, 4, 1)), CastleHexNibble(Mid(h, 5, 1)) * 16 + CastleHexNibble(Mid(h, 6, 1))]
end function

' Launch args and roInput payloads: true for the Castle receiver deep link.
function CastleIsReceiverDeepLink(args as dynamic) as boolean
    if not CastleIsObject(args) then return false
    contentId = args["contentId"]
    if contentId = invalid then contentId = args["contentid"]
    return CastleIsString(contentId) and contentId = "castle.receiver"
end function
