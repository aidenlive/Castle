' Tiny assertion harness for the brs interpreter. test/run.js reads the
' PASS/FAIL lines from stdout.

sub T_Init()
    g = GetGlobalAA()
    g.tPass = 0
    g.tFail = 0
end sub

sub T_Ok(cond as boolean, name as string)
    g = GetGlobalAA()
    if cond
        g.tPass = g.tPass + 1
        print "PASS " + name
    else
        g.tFail = g.tFail + 1
        print "FAIL " + name
    end if
end sub

sub T_Eq(actual as dynamic, expected as dynamic, name as string)
    g = GetGlobalAA()
    same = false
    if type(actual) = type(expected) or (CastleIsString(actual) and CastleIsString(expected)) or (CastleIsNumber(actual) and CastleIsNumber(expected))
        if CastleIsNull(actual) then same = CastleIsNull(expected) else same = (actual = expected)
    else if CastleIsNull(actual) and CastleIsNull(expected)
        same = true
    end if
    if same
        g.tPass = g.tPass + 1
        print "PASS " + name
    else
        g.tFail = g.tFail + 1
        print "FAIL " + name + " :: expected [" + T_Show(expected) + "] got [" + T_Show(actual) + "]"
    end if
end sub

function T_Show(v as dynamic) as string
    if CastleIsNull(v) then return "invalid"
    if CastleIsString(v) then return v
    if CastleIsBool(v)
        if v then return "true"
        return "false"
    end if
    if CastleIsNumber(v) then return Str(v).Trim()
    return FormatJson(v)
end function

sub T_Summary()
    g = GetGlobalAA()
    print "SUMMARY " + g.tPass.ToStr() + " " + g.tFail.ToStr()
end sub

' Bytes of an ASCII/UTF-8 string, split into chunks of n bytes.
function T_Chunks(s as string, n as integer) as object
    bytes = CastleUtf8Bytes(s)
    out = []
    i = 0
    while i < bytes.Count()
        c = []
        for k = i to i + n - 1
            if k < bytes.Count() then c.Push(bytes[k])
        end for
        out.Push(c)
        i = i + n
    end while
    return out
end function
