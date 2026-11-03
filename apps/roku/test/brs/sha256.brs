' Test-only SHA-256 and HMAC-SHA256 in plain BrightScript, so router tests can
' sign requests in the brs interpreter (which has no roEVPDigest or roHMAC).
' 32-bit words are [hi16, lo16].

function W(h as string) as object
    return [Val(Left(h, 4), 16), Val(Right(h, 4), 16)]
end function

function WAdd(a as object, b as object) as object
    lo = a[1] + b[1]
    hi = (a[0] + b[0] + (lo >> 16)) and &hFFFF
    return [hi, lo and &hFFFF]
end function

function WXor(a as object, b as object) as object
    return [CastleXor(a[0], b[0]), CastleXor(a[1], b[1])]
end function

function WAnd(a as object, b as object) as object
    return [a[0] and b[0], a[1] and b[1]]
end function

function WNot(a as object) as object
    return [65535 - a[0], 65535 - a[1]]
end function

function WRotr(a as object, n as integer) as object
    hi = a[0]
    lo = a[1]
    if n >= 16
        t = hi
        hi = lo
        lo = t
        n = n - 16
    end if
    if n = 0 then return [hi, lo]
    nlo = (lo >> n) or ((hi << (16 - n)) and &hFFFF)
    nhi = (hi >> n) or ((lo << (16 - n)) and &hFFFF)
    return [nhi, nlo]
end function

function WShr(a as object, n as integer) as object
    if n >= 16 then return [0, a[0] >> (n - 16)]
    return [a[0] >> n, (a[1] >> n) or ((a[0] << (16 - n)) and &hFFFF)]
end function

function ShaK() as object
    g = GetGlobalAA()
    if g.shaK <> invalid then return g.shaK
    hex = "428a2f9871374491b5c0fbcfe9b5dba53956c25b59f111f1923f82a4ab1c5ed5d807aa9812835b01243185be550c7dc372be5d7480deb1fe9bdc06a7c19bf174e49b69c1efbe47860fc19dc6240ca1cc2de92c6f4a7484aa5cb0a9dc76f988da983e5152a831c66db00327c8bf597fc7c6e00bf3d5a7914706ca63511429296727b70a852e1b21384d2c6dfc53380d13650a7354766a0abb81c2c92e92722c85a2bfe8a1a81a664bc24b8b70c76c51a3d192e819d6990624f40e3585106aa07019a4c1161e376c082748774c34b0bcb5391c0cb34ed8aa4a5b9cca4f682e6ff3748f82ee78a5636f84c878148cc7020890befffaa4506cebbef9a3f7c67178f2"
    k = []
    for i = 0 to 63
        k.Push(W(Mid(hex, i * 8 + 1, 8)))
    end for
    g.shaK = k
    return k
end function

function TSha256(bytes as object) as object
    k = ShaK()
    h = [W("6a09e667"), W("bb67ae85"), W("3c6ef372"), W("a54ff53a"), W("510e527f"), W("9b05688c"), W("1f83d9ab"), W("5be0cd19")]
    msg = []
    msg.Append(bytes)
    bitLen = bytes.Count() * 8
    msg.Push(&h80)
    while msg.Count() mod 64 <> 56
        msg.Push(0)
    end while
    msg.Append([0, 0, 0, 0, (bitLen >> 24) and 255, (bitLen >> 16) and 255, (bitLen >> 8) and 255, bitLen and 255])
    for off = 0 to msg.Count() - 1 step 64
        w = []
        for i = 0 to 15
            j = off + i * 4
            w.Push([msg[j] * 256 + msg[j + 1], msg[j + 2] * 256 + msg[j + 3]])
        end for
        for i = 16 to 63
            s0 = WXor(WXor(WRotr(w[i - 15], 7), WRotr(w[i - 15], 18)), WShr(w[i - 15], 3))
            s1 = WXor(WXor(WRotr(w[i - 2], 17), WRotr(w[i - 2], 19)), WShr(w[i - 2], 10))
            w.Push(WAdd(WAdd(w[i - 16], s0), WAdd(w[i - 7], s1)))
        end for
        a = h[0]
        b = h[1]
        c = h[2]
        d = h[3]
        e = h[4]
        f = h[5]
        g = h[6]
        hh = h[7]
        for i = 0 to 63
            bigS1 = WXor(WXor(WRotr(e, 6), WRotr(e, 11)), WRotr(e, 25))
            ch = WXor(WAnd(e, f), WAnd(WNot(e), g))
            t1 = WAdd(WAdd(WAdd(hh, bigS1), WAdd(ch, k[i])), w[i])
            bigS0 = WXor(WXor(WRotr(a, 2), WRotr(a, 13)), WRotr(a, 22))
            maj = WXor(WXor(WAnd(a, b), WAnd(a, c)), WAnd(b, c))
            t2 = WAdd(bigS0, maj)
            hh = g
            g = f
            f = e
            e = WAdd(d, t1)
            d = c
            c = b
            b = a
            a = WAdd(t1, t2)
        end for
        h = [WAdd(h[0], a), WAdd(h[1], b), WAdd(h[2], c), WAdd(h[3], d), WAdd(h[4], e), WAdd(h[5], f), WAdd(h[6], g), WAdd(h[7], hh)]
    end for
    out = []
    for each x in h
        out.Append([x[0] >> 8, x[0] and 255, x[1] >> 8, x[1] and 255])
    end for
    return out
end function

function TSha256Hex(bytes as object) as string
    return CastleHex(TSha256(bytes))
end function

function THmacHex(key as object, text as string) as string
    k = []
    k.Append(key)
    if k.Count() > 64 then k = TSha256(k)
    while k.Count() < 64
        k.Push(0)
    end while
    inner = []
    outer = []
    for i = 0 to 63
        inner.Push(CastleXor(k[i], &h36))
        outer.Push(CastleXor(k[i], &h5C))
    end for
    inner.Append(CastleUtf8Bytes(text))
    outer.Append(TSha256(inner))
    return TSha256Hex(outer)
end function
