' Minimal PNG writer for QR codes: 1-bit palette image, zlib stream made of
' stored (uncompressed) deflate blocks, CRC-32 and Adler-32 computed here.
' CRC-32 runs on 16-bit halves so it never touches the sign bit.

' qr: { size, modules }. scale: pixels per module. quiet: modules of margin.
' light, dark: [r, g, b]. Returns an array of byte values.
function CastlePngFromQr(qr as object, scale as integer, quiet as integer, light as object, dark as object) as object
    n = qr.size
    width = (n + 2 * quiet) * scale

    raw = []
    for my = -quiet to n + quiet - 1
        line = [0]
        acc = 0
        bitCount = 0
        for mx = -quiet to n + quiet - 1
            v = 0
            if my >= 0 and my < n and mx >= 0 and mx < n then v = qr.modules[my * n + mx]
            for s = 1 to scale
                acc = acc * 2 + v
                bitCount = bitCount + 1
                if bitCount = 8
                    line.Push(acc)
                    acc = 0
                    bitCount = 0
                end if
            end for
        end for
        if bitCount > 0 then line.Push(acc << (8 - bitCount))
        for s = 1 to scale
            raw.Append(line)
        end for
    end for

    out = [137, 80, 78, 71, 13, 10, 26, 10]
    ihdr = []
    CastlePngU32(ihdr, 0, width)
    CastlePngU32(ihdr, 0, width)
    ihdr.Append([1, 3, 0, 0, 0])
    CastlePngChunk(out, "IHDR", ihdr)
    plte = []
    plte.Append(light)
    plte.Append(dark)
    CastlePngChunk(out, "PLTE", plte)
    CastlePngChunk(out, "IDAT", CastleZlibStored(raw))
    CastlePngChunk(out, "IEND", [])
    return out
end function

' Big-endian 32-bit from two 16-bit halves.
sub CastlePngU32(out as object, hi as integer, lo as integer)
    out.Push((hi >> 8) and &hFF)
    out.Push(hi and &hFF)
    out.Push((lo >> 8) and &hFF)
    out.Push(lo and &hFF)
end sub

sub CastlePngChunk(out as object, kind as string, data as object)
    n = data.Count()
    CastlePngU32(out, n >> 16, n and &hFFFF)
    typed = CastleAsciiBytes(kind)
    typed.Append(data)
    out.Append(typed)
    crc = CastleCrc32(typed)
    CastlePngU32(out, crc[0], crc[1])
end sub

function CastleZlibStored(raw as object) as object
    out = [&h78, &h01]
    n = raw.Count()
    offset = 0
    while true
        size = n - offset
        if size > 65535 then size = 65535
        final = 0
        if offset + size >= n then final = 1
        out.Push(final)
        out.Push(size and &hFF)
        out.Push(size >> 8)
        nlen = 65535 - size
        out.Push(nlen and &hFF)
        out.Push(nlen >> 8)
        for i = offset to offset + size - 1
            out.Push(raw[i])
        end for
        offset = offset + size
        if final = 1 then exit while
    end while
    a = CastleAdler32(raw)
    CastlePngU32(out, a[0], a[1])
    return out
end function

' Returns [b, a] halves (the checksum is b * 65536 + a).
function CastleAdler32(data as object) as object
    a = 1
    b = 0
    for i = 0 to data.Count() - 1
        a = (a + data[i]) mod 65521
        b = (b + a) mod 65521
    end for
    return [b, a]
end function

function CastleCrcTable() as object
    g = GetGlobalAA()
    if g.castleCrcHi <> invalid then return { hi: g.castleCrcHi, lo: g.castleCrcLo }
    th = []
    tl = []
    for n = 0 to 255
        hi = 0
        lo = n
        for k = 0 to 7
            odd = lo and 1
            lo = (lo >> 1) or ((hi and 1) << 15)
            hi = hi >> 1
            if odd = 1
                hi = (hi or &hEDB8) - (hi and &hEDB8)
                lo = (lo or &h8320) - (lo and &h8320)
            end if
        end for
        th.Push(hi)
        tl.Push(lo)
    end for
    g.castleCrcHi = th
    g.castleCrcLo = tl
    return { hi: th, lo: tl }
end function

' CRC-32 (IEEE) as [hi16, lo16].
function CastleCrc32(data as object) as object
    t = CastleCrcTable()
    th = t.hi
    tl = t.lo
    hi = &hFFFF
    lo = &hFFFF
    for i = 0 to data.Count() - 1
        b = data[i]
        idx = ((lo or b) - (lo and b)) and &hFF
        lo = (lo >> 8) or ((hi and &hFF) << 8)
        hi = hi >> 8
        x = th[idx]
        hi = (hi or x) - (hi and x)
        x = tl[idx]
        lo = (lo or x) - (lo and x)
    end for
    return [CastleXor(hi, &hFFFF), CastleXor(lo, &hFFFF)]
end function
