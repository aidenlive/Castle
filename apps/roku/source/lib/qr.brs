' QR Code encoder (ISO/IEC 18004): byte mode, error correction level M,
' versions 1-15 (up to 412 bytes). Output matches the npm qrcode package
' module for module, including its mask choice (test/qr.test.js checks this).

function CastleQrTables() as object
    return {
        total: [0, 26, 44, 70, 100, 134, 172, 196, 242, 292, 346, 404, 466, 532, 581, 655],
        ec: [0, 10, 16, 26, 36, 48, 64, 72, 88, 110, 130, 150, 176, 198, 216, 240],
        blocks: [0, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10]
    }
end function

' bytes: array of 0-255. forcedMask: 0-7, or -1 to pick by penalty.
' Returns { version, size, mask, modules } (modules: row-major 0/1), or invalid if too long.
function CastleQrEncode(bytes as object, forcedMask = -1 as integer) as dynamic
    t = CastleQrTables()
    n = bytes.Count()
    version = 0
    for v = 1 to 15
        ccBits = 8
        if v >= 10 then ccBits = 16
        if 4 + ccBits + 8 * n <= (t.total[v] - t.ec[v]) * 8
            version = v
            exit for
        end if
    end for
    if version = 0 then return invalid

    codewords = CastleQrCodewords(bytes, version, t)
    size = 17 + 4 * version
    q = { size: size, version: version, mods: CastleQrFill(size * size, 0), res: CastleQrFill(size * size, 0) }
    CastleQrFunctionPatterns(q)
    CastleQrFormat(q, 0)
    if version >= 7 then CastleQrVersionInfo(q)
    CastleQrPlace(q, codewords)

    mask = forcedMask
    if mask < 0
        best = -1
        mask = 0
        for p = 0 to 7
            CastleQrFormat(q, p)
            CastleQrApplyMask(q, p)
            score = CastleQrPenalty(q)
            CastleQrApplyMask(q, p)
            if best < 0 or score < best
                best = score
                mask = p
            end if
        end for
    end if
    CastleQrApplyMask(q, mask)
    CastleQrFormat(q, mask)
    return { version: version, size: size, mask: mask, modules: q.mods }
end function

function CastleQrFill(n as integer, v as integer) as object
    a = CreateObject("roArray", n, false)
    for i = 0 to n - 1
        a.Push(v)
    end for
    return a
end function

sub CastleQrSet(q as object, row as integer, col as integer, dark as integer)
    i = row * q.size + col
    q.mods[i] = dark
    q.res[i] = 1
end sub

' ---- data codewords --------------------------------------------------------------

sub CastleQrPutBits(bits as object, value as integer, count as integer)
    for i = count - 1 to 0 step -1
        bits.Push((value >> i) and 1)
    end for
end sub

function CastleQrCodewords(bytes as object, version as integer, t as object) as object
    total = t.total[version]
    ecTotal = t.ec[version]
    dataTotal = total - ecTotal
    capBits = dataTotal * 8
    ccBits = 8
    if version >= 10 then ccBits = 16

    bits = []
    CastleQrPutBits(bits, 4, 4)
    CastleQrPutBits(bits, bytes.Count(), ccBits)
    for each b in bytes
        CastleQrPutBits(bits, b, 8)
    end for
    if bits.Count() + 4 <= capBits then CastleQrPutBits(bits, 0, 4)
    while bits.Count() mod 8 <> 0
        bits.Push(0)
    end while
    data = []
    for i = 0 to bits.Count() - 1 step 8
        v = 0
        for k = 0 to 7
            v = v * 2 + bits[i + k]
        end for
        data.Push(v)
    end for
    pad = 0
    while data.Count() < dataTotal
        if pad mod 2 = 0 then data.Push(&hEC) else data.Push(&h11)
        pad = pad + 1
    end while

    nb = t.blocks[version]
    g2 = total mod nb
    g1 = nb - g2
    dc1 = dataTotal \ nb
    ecCount = (total \ nb) - dc1
    gf = CastleGf()
    gen = CastleRsGenerator(ecCount, gf)

    dcBlocks = []
    ecBlocks = []
    offset = 0
    maxData = 0
    for b = 0 to nb - 1
        size = dc1
        if b >= g1 then size = dc1 + 1
        block = []
        for i = 0 to size - 1
            block.Push(data[offset + i])
        end for
        offset = offset + size
        if size > maxData then maxData = size
        dcBlocks.Push(block)
        ecBlocks.Push(CastleRsEncode(block, gen, gf))
    end for

    out = []
    for i = 0 to maxData - 1
        for b = 0 to nb - 1
            if i < dcBlocks[b].Count() then out.Push(dcBlocks[b][i])
        end for
    end for
    for i = 0 to ecCount - 1
        for b = 0 to nb - 1
            out.Push(ecBlocks[b][i])
        end for
    end for
    return out
end function

' GF(256) with polynomial 0x11D.
function CastleGf() as object
    ex = CreateObject("roArray", 512, false)
    lg = CreateObject("roArray", 256, false)
    for i = 0 to 255
        lg.Push(0)
    end for
    x = 1
    for i = 0 to 254
        ex.Push(x)
        lg[x] = i
        x = x * 2
        if x >= 256 then x = CastleXor(x, &h11D)
    end for
    for i = 255 to 511
        ex.Push(ex[i - 255])
    end for
    return { ex: ex, lg: lg }
end function

function CastleGfMul(a as integer, b as integer, gf as object) as integer
    if a = 0 or b = 0 then return 0
    return gf.ex[gf.lg[a] + gf.lg[b]]
end function

function CastleRsGenerator(degree as integer, gf as object) as object
    poly = [1]
    for i = 0 to degree - 1
        nxt = CastleQrFill(poly.Count() + 1, 0)
        f = gf.ex[i]
        for j = 0 to poly.Count() - 1
            nxt[j] = CastleXor(nxt[j], poly[j])
            nxt[j + 1] = CastleXor(nxt[j + 1], CastleGfMul(poly[j], f, gf))
        end for
        poly = nxt
    end for
    return poly
end function

function CastleRsEncode(data as object, gen as object, gf as object) as object
    ecCount = gen.Count() - 1
    res = CastleQrFill(data.Count() + ecCount, 0)
    for i = 0 to data.Count() - 1
        res[i] = data[i]
    end for
    for i = 0 to data.Count() - 1
        coef = res[i]
        if coef <> 0
            for j = 0 to ecCount
                res[i + j] = CastleXor(res[i + j], CastleGfMul(gen[j], coef, gf))
            end for
        end if
    end for
    out = []
    for i = data.Count() to res.Count() - 1
        out.Push(res[i])
    end for
    return out
end function

' ---- function patterns ------------------------------------------------------------

sub CastleQrFunctionPatterns(q as object)
    size = q.size
    for each fp in [[0, 0], [size - 7, 0], [0, size - 7]]
        for r = -1 to 7
            if fp[0] + r > -1 and fp[0] + r < size
                for c = -1 to 7
                    if fp[1] + c > -1 and fp[1] + c < size
                        dark = 0
                        if (r >= 0 and r <= 6 and (c = 0 or c = 6)) or (c >= 0 and c <= 6 and (r = 0 or r = 6)) or (r >= 2 and r <= 4 and c >= 2 and c <= 4) then dark = 1
                        CastleQrSet(q, fp[0] + r, fp[1] + c, dark)
                    end if
                end for
            end if
        end for
    end for

    for r = 8 to size - 9
        v = 0
        if r mod 2 = 0 then v = 1
        CastleQrSet(q, r, 6, v)
        CastleQrSet(q, 6, r, v)
    end for

    coords = CastleQrAlignmentCoords(q.version, size)
    last = coords.Count() - 1
    for i = 0 to last
        for j = 0 to last
            corner = (i = 0 and j = 0) or (i = 0 and j = last) or (i = last and j = 0)
            if not corner
                row = coords[i]
                col = coords[j]
                for r = -2 to 2
                    for c = -2 to 2
                        dark = 0
                        if r = -2 or r = 2 or c = -2 or c = 2 or (r = 0 and c = 0) then dark = 1
                        CastleQrSet(q, row + r, col + c, dark)
                    end for
                end for
            end if
        end for
    end for
end sub

function CastleQrAlignmentCoords(version as integer, size as integer) as object
    if version = 1 then return []
    count = (version \ 7) + 2
    ' ceil((size - 13) / (2 * count - 2)) * 2
    den = 2 * count - 2
    interval = ((size - 13 + den - 1) \ den) * 2
    fp = [size - 7]
    for i = 1 to count - 2
        fp.Push(fp[i - 1] - interval)
    end for
    fp.Push(6)
    out = []
    for i = fp.Count() - 1 to 0 step -1
        out.Push(fp[i])
    end for
    return out
end function

function CastleBchDigit(v as integer) as integer
    d = 0
    while v <> 0
        d = d + 1
        v = v >> 1
    end while
    return d
end function

function CastleQrFormatBits(mask as integer) as integer
    ' Level M has indicator bits 00.
    data = mask
    d = data << 10
    g = &h537
    while CastleBchDigit(d) - 11 >= 0
        d = CastleXor(d, g << (CastleBchDigit(d) - 11))
    end while
    return CastleXor((data << 10) or d, &h5412)
end function

function CastleQrVersionBits(version as integer) as integer
    d = version << 12
    g = &h1F25
    while CastleBchDigit(d) - 13 >= 0
        d = CastleXor(d, g << (CastleBchDigit(d) - 13))
    end while
    return (version << 12) or d
end function

sub CastleQrFormat(q as object, mask as integer)
    size = q.size
    bits = CastleQrFormatBits(mask)
    for i = 0 to 14
        bit = (bits >> i) and 1
        if i < 6
            CastleQrSet(q, i, 8, bit)
        else if i < 8
            CastleQrSet(q, i + 1, 8, bit)
        else
            CastleQrSet(q, size - 15 + i, 8, bit)
        end if
        if i < 8
            CastleQrSet(q, 8, size - i - 1, bit)
        else if i < 9
            CastleQrSet(q, 8, 15 - i, bit)
        else
            CastleQrSet(q, 8, 15 - i - 1, bit)
        end if
    end for
    CastleQrSet(q, size - 8, 8, 1)
end sub

sub CastleQrVersionInfo(q as object)
    size = q.size
    bits = CastleQrVersionBits(q.version)
    for i = 0 to 17
        row = i \ 3
        col = (i mod 3) + size - 11
        bit = (bits >> i) and 1
        CastleQrSet(q, row, col, bit)
        CastleQrSet(q, col, row, bit)
    end for
end sub

' ---- data placement and masking -------------------------------------------------------

sub CastleQrPlace(q as object, data as object)
    size = q.size
    inc = -1
    row = size - 1
    bitIndex = 7
    byteIndex = 0
    col = size - 1
    while col > 0
        if col = 6 then col = col - 1
        while true
            for c = 0 to 1
                i = row * size + col - c
                if q.res[i] = 0
                    dark = 0
                    if byteIndex < data.Count() then dark = (data[byteIndex] >> bitIndex) and 1
                    q.mods[i] = dark
                    bitIndex = bitIndex - 1
                    if bitIndex = -1
                        byteIndex = byteIndex + 1
                        bitIndex = 7
                    end if
                end if
            end for
            row = row + inc
            if row < 0 or row >= size
                row = row - inc
                inc = -inc
                exit while
            end if
        end while
        col = col - 2
    end while
end sub

function CastleQrMaskAt(p as integer, i as integer, j as integer) as boolean
    if p = 0 then return (i + j) mod 2 = 0
    if p = 1 then return i mod 2 = 0
    if p = 2 then return j mod 3 = 0
    if p = 3 then return (i + j) mod 3 = 0
    if p = 4 then return ((i \ 2) + (j \ 3)) mod 2 = 0
    if p = 5 then return (i * j) mod 2 + (i * j) mod 3 = 0
    if p = 6 then return ((i * j) mod 2 + (i * j) mod 3) mod 2 = 0
    return ((i * j) mod 3 + (i + j) mod 2) mod 2 = 0
end function

sub CastleQrApplyMask(q as object, p as integer)
    size = q.size
    for row = 0 to size - 1
        base = row * size
        for col = 0 to size - 1
            i = base + col
            if q.res[i] = 0 and CastleQrMaskAt(p, row, col) then q.mods[i] = 1 - q.mods[i]
        end for
    end for
end sub

' Penalty rules N1-N4 exactly as the npm qrcode package scores them.
function CastleQrPenalty(q as object) as integer
    size = q.size
    d = q.mods
    points = 0

    ' N1: runs of five or more in rows and columns
    for row = 0 to size - 1
        runRow = 0
        runCol = 0
        lastRow = -1
        lastCol = -1
        for col = 0 to size - 1
            v = d[row * size + col]
            if v = lastRow
                runRow = runRow + 1
            else
                if runRow >= 5 then points = points + 3 + (runRow - 5)
                lastRow = v
                runRow = 1
            end if
            v = d[col * size + row]
            if v = lastCol
                runCol = runCol + 1
            else
                if runCol >= 5 then points = points + 3 + (runCol - 5)
                lastCol = v
                runCol = 1
            end if
        end for
        if runRow >= 5 then points = points + 3 + (runRow - 5)
        if runCol >= 5 then points = points + 3 + (runCol - 5)
    end for

    ' N2: 2x2 blocks of one colour
    blocks = 0
    for row = 0 to size - 2
        for col = 0 to size - 2
            s = d[row * size + col] + d[row * size + col + 1] + d[(row + 1) * size + col] + d[(row + 1) * size + col + 1]
            if s = 4 or s = 0 then blocks = blocks + 1
        end for
    end for
    points = points + blocks * 3

    ' N3: finder-like 1:1:3:1:1 patterns with four light modules on one side
    hits = 0
    for row = 0 to size - 1
        bitsRow = 0
        bitsCol = 0
        for col = 0 to size - 1
            bitsRow = ((bitsRow * 2) and &h7FF) or d[row * size + col]
            if col >= 10 and (bitsRow = &h5D0 or bitsRow = &h05D) then hits = hits + 1
            bitsCol = ((bitsCol * 2) and &h7FF) or d[col * size + row]
            if col >= 10 and (bitsCol = &h5D0 or bitsCol = &h05D) then hits = hits + 1
        end for
    end for
    points = points + hits * 40

    ' N4: dark/light balance
    dark = 0
    total = size * size
    for i = 0 to total - 1
        dark = dark + d[i]
    end for
    num = dark * 100
    den = total * 5
    k = ((num + den - 1) \ den) - 10
    if k < 0 then k = -k
    points = points + k * 10
    return points
end function
