' View helpers. Every colour and size comes from CastleTokens().

function UiTokens() as object
    if m.uiTokens = invalid then m.uiTokens = CastleTokens()
    return m.uiTokens
end function

sub UiFont(label as object, typeKey as string)
    t = UiTokens().type[typeKey]
    if t.bold
        label.font = "font:MediumBoldSystemFont"
    else
        label.font = "font:MediumSystemFont"
    end if
    label.font.size = t.size
end sub

function UiLabel(parent as object, text as string, typeKey as string, colorKey as string, x as integer, y as integer, width as integer) as object
    l = parent.createChild("Label")
    UiFont(l, typeKey)
    l.color = UiTokens().color[colorKey]
    l.text = text
    l.translation = [x, y]
    if width > 0
        l.width = width
        l.wrap = true
    end if
    return l
end function

function UiRect(parent as object, colorKey as string, x as integer, y as integer, w as integer, h as integer) as object
    r = parent.createChild("Rectangle")
    r.color = UiTokens().color[colorKey]
    r.translation = [x, y]
    r.width = w
    r.height = h
    return r
end function

function UiFormatTime(ms as dynamic) as string
    if ms = invalid or ms < 0 then return "--:--"
    total = Int(ms / 1000)
    h = Int(total / 3600)
    mi = Int((total mod 3600) / 60)
    s = total mod 60
    ss = s.ToStr()
    if s < 10 then ss = "0" + ss
    if h > 0
        mm = mi.ToStr()
        if mi < 10 then mm = "0" + mm
        return h.ToStr() + ":" + mm + ":" + ss
    end if
    return mi.ToStr() + ":" + ss
end function

function UiScreenWidth() as integer
    return 1920
end function

function UiScreenHeight() as integer
    return 1080
end function
