' Persistent settings in the channel registry: paired senders and the TV name.

function CastleStoreMaxSenders() as integer
    return 24
end function

' [{ senderId, senderName, platform, secret, pairedAt }]
function CastleStoreLoadSenders() as object
    sec = CreateObject("roRegistrySection", "castle.senders")
    if not sec.Exists("list") then return []
    list = ParseJson(sec.Read("list"))
    if not CastleIsArray(list) then return []
    out = []
    for each s in list
        if CastleIsObject(s) and CrpIsId(s["senderId"]) and CastleIsString(s["secret"]) then out.Push(s)
    end for
    return out
end function

sub CastleStoreSaveSenders(list as object)
    sec = CreateObject("roRegistrySection", "castle.senders")
    sec.Write("list", FormatJson(list))
    sec.Flush()
end sub

' Adds or replaces a sender; drops the oldest beyond the limit.
function CastleStoreUpsert(list as object, sender as object) as object
    out = []
    for each s in list
        if s["senderId"] <> sender["senderId"] then out.Push(s)
    end for
    out.Push(sender)
    while out.Count() > CastleStoreMaxSenders()
        out.Shift()
    end while
    return out
end function

function CastleStoreRemove(list as object, senderId as string) as object
    out = []
    for each s in list
        if s["senderId"] <> senderId then out.Push(s)
    end for
    return out
end function

function CastleStoreFind(list as object, senderId as dynamic) as dynamic
    if not CastleIsString(senderId) then return invalid
    for each s in list
        if s["senderId"] = senderId then return s
    end for
    return invalid
end function

function CastleStoreGetName() as string
    sec = CreateObject("roRegistrySection", "castle")
    if sec.Exists("name") then return sec.Read("name")
    return ""
end function

sub CastleStoreSetName(name as string)
    sec = CreateObject("roRegistrySection", "castle")
    if name = ""
        sec.Delete("name")
    else
        sec.Write("name", name)
    end if
    sec.Flush()
end sub

' TV names: trimmed, control characters removed, 1-100 characters.
function CastleCleanName(name as string) as string
    return Left(CastleSsdpSafe(name).Trim(), 100)
end function
