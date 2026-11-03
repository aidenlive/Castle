sub init()
    t = UiTokens()
    x = t.space.safeX
    UiRect(m.top, "background", 0, 0, UiScreenWidth(), UiScreenHeight())
    UiLabel(m.top, "Castle", "tvDisplay", "primary", x, 120, 0)
    UiLabel(m.top, "Open Castle on your phone and choose this TV", "tvTitle", "onSurface", x, 250, 1060)
    UiLabel(m.top, "This TV", "tvLabel", "onSurface3", x, 430, 0)
    m.name = UiLabel(m.top, "", "tvHeading", "onSurface", x, 470, 1060)
    m.notice = UiLabel(m.top, "", "tvBody", "warning", x, 580, 1060)
    m.address = UiLabel(m.top, "", "tvCaption", "onSurface3", x, UiScreenHeight() - t.space.safeY - 90, 0)
    UiLabel(m.top, "Press * for settings", "tvCaption", "onSurface3", x, UiScreenHeight() - t.space.safeY - 44, 0)

    panelW = 520
    panelX = UiScreenWidth() - t.space.safeX - panelW
    m.panelX = panelX
    UiRect(m.top, "surface2", panelX, 200, panelW, 640)
    m.qrBox = UiRect(m.top, "inverseSurface", panelX + 40, 240, 440, 440)
    m.qrPoster = m.top.createChild("Poster")
    m.qrPoster.loadDisplayMode = "noScale"
    m.qrHint = UiLabel(m.top, "Making a pairing code", "tvCaption", "onInverseSurface", panelX + 40, 440, 440)
    m.qrHint.horizAlign = "center"
    UiLabel(m.top, "Scan with your phone's camera", "tvLabel", "onSurface", panelX + 40, 708, 440)
    UiLabel(m.top, "Opens the Castle app and pairs this TV. Get Castle from your phone's app store first.", "tvCaption", "onSurface2", panelX + 40, 752, 440)
end sub

sub render()
    m.name.text = m.top.receiverName
    if m.top.host = ""
        m.address.text = "Not connected to a network"
    else
        m.address.text = m.top.host + ":47630"
    end if
    m.notice.text = m.top.notice
end sub

sub renderQr()
    q = m.top.qr
    if q = invalid or q.uri = invalid or q.uri = ""
        m.qrPoster.visible = false
        m.qrHint.visible = true
        return
    end if
    px = q.px
    m.qrPoster.width = px
    m.qrPoster.height = px
    m.qrPoster.translation = [m.panelX + 40 + (440 - px) \ 2, 240 + (440 - px) \ 2]
    m.qrPoster.uri = q.uri
    m.qrPoster.visible = true
    m.qrHint.visible = false
end sub
