' Routes between screens, maps the remote (docs/product/spec.md "Roku channel")
' and connects the Task threads to PlayerController through fields.

sub init()
    t = UiTokens()
    m.top.backgroundColor = t.color.background
    m.top.backgroundUri = ""
    m.player = m.top.findNode("player")
    m.idle = m.top.findNode("idle")
    m.errorScreen = m.top.findNode("errorScreen")
    m.settings = m.top.findNode("settings")
    m.overlay = m.top.findNode("overlay")
    m.queuePanel = m.top.findNode("queuePanel")
    m.optionsPanel = m.top.findNode("optionsPanel")
    m.confirmPanel = m.top.findNode("confirmPanel")
    m.pairing = m.top.findNode("pairing")
    m.toast = m.top.findNode("toast")
    m.overlayTimer = m.top.findNode("overlayTimer")
    m.overlayTimer.duration = t.motion.overlayHide / 1000
    m.holdTimer = m.top.findNode("holdTimer")
    m.commitTimer = m.top.findNode("commitTimer")
    m.exitTimer = m.top.findNode("exitTimer")
    m.pauseBadge = m.top.findNode("pauseBadge")
    buildPauseBadge()
    ' Cross-fades between screens (fieldToInterp names the sibling by id).
    fadeS = t.motion.durationNormal / 1000
    m.fades = {
        idle: UiFadeAnimation(m.top, "idle", fadeS),
        settings: UiFadeAnimation(m.top, "settings", fadeS),
        error: UiFadeAnimation(m.top, "errorScreen", fadeS),
        overlay: UiFadeAnimation(m.top, "overlay", t.motion.durationFast / 1000)
    }

    facts = CastleReceiverFacts()
    m.appVersion = facts.appVersion
    m.name = CastleStoreGetName()
    if m.name = "" then m.name = facts.defaultName
    m.idle.receiverName = m.name
    m.settings.receiverName = m.name
    m.settings.appVersion = m.appVersion

    m.panel = ""
    m.settingsOpen = false
    m.lastMode = ""
    m.pendingSeek = invalid
    m.holdDir = 0
    m.exiting = false

    m.player.observeField("view", "onView")
    m.player.observeField("status", "onPlayerStatus")
    m.player.observeField("queueView", "onQueueView")
    m.pairing.observeField("expired", "restoreFocus")
    m.overlayTimer.observeField("fire", "onOverlayTimer")
    m.holdTimer.observeField("fire", "onHoldFire")
    m.commitTimer.observeField("fire", "onCommitSeek")
    m.exitTimer.observeField("fire", "finishExit")
    m.queuePanel.observeField("selected", "onQueueSelected")
    m.optionsPanel.observeField("selected", "onOptionSelected")
    m.confirmPanel.observeField("selected", "onConfirmSelected")
    m.settings.observeField("action", "onSettingsAction")

    ' Create the server task before giving the player its bootId: setting bootId makes the
    ' player publish status at once, and onPlayerStatus forwards it to m.crp synchronously.
    bootId = CrpBootId(CastleRandomHex())
    m.crp = CreateObject("roSGNode", "CrpServerTask")
    m.crp.bootId = bootId
    m.crp.receiverName = m.name
    m.player.bootId = bootId
    m.crp.status = m.player.status
    m.crp.observeField("command", "onCrpCommand")
    m.crp.observeField("pairingRequest", "onPairingRequest")
    m.crp.observeField("paired", "onPaired")
    m.crp.observeField("pairCode", "onPairCode")
    m.crp.observeField("host", "onHost")
    m.crp.observeField("senders", "onSenders")
    m.crp.observeField("serverError", "onServerError")
    m.crp.observeField("stopped", "onTaskStopped")
    m.crp.control = "RUN"

    m.ssdp = CreateObject("roSGNode", "SsdpTask")
    m.ssdp.receiverName = m.name
    m.ssdp.observeField("stopped", "onTaskStopped")
    m.ssdp.control = "RUN"

    m.qr = CreateObject("roSGNode", "QrTask")
    m.qr.targetPx = CastleQrTargetPx(UiAppearance().look)
    m.qr.observeField("image", "onQrImage")
    m.qr.control = "RUN"

    m.confirmPanel.items = [{ title: "Stop" }, { title: "Keep watching" }]
    onView()
    m.top.setFocus(true)
    m.top.signalBeacon("AppLaunchComplete")
end sub

' "Paused" pill, top right, while the overlay is hidden.
sub buildPauseBadge()
    t = UiTokens()
    look = UiLook()
    b = m.pauseBadge
    UiClear(b)
    w = 220
    h = t.space.row
    x = UiScreenWidth() - look.marginX - w
    y = t.space.safeY + 30
    if look.focus = "invert"
        UiBox(b, 10, 0, "inverseSurface", x, y, w, h, 1)
        fg = "inverseText"
    else
        UiBox(b, 35, 0, "surface2", x, y, w, h, 0.94)
        UiBox(b, 35, 2, "text", x, y, w, h, 0.12)
        fg = "text"
    end if
    ' Pause glyph: two bars.
    UiRect(b, fg, x + 40, y + 24, 7, 24)
    UiRect(b, fg, x + 53, y + 24, 7, 24)
    l = UiLine(b, "Paused", "label", fg, x + 76, y, w - 96, "left")
    l.height = h
    l.vertAlign = "center"
end sub

' ---- task wiring ----------------------------------------------------------------

sub onCrpCommand()
    cmd = m.crp.command
    if cmd = invalid or cmd.reqId = invalid then return
    res = m.player.callFunc("applyRemote", { senderId: cmd.senderId, json: cmd.json })
    m.crp.commandResult = { reqId: cmd.reqId, status: res.status, json: res.json }
end sub

sub onPlayerStatus()
    if m.crp = invalid then return
    m.crp.status = m.player.status
end sub

sub onPairingRequest()
    r = m.crp.pairingRequest
    m.pairing.request = r
    restoreFocus()
end sub

sub onPaired()
    p = m.crp.paired
    m.pairing.request = { active: false }
    restoreFocus()
    if p <> invalid and p.senderName <> invalid then m.toast.text = p.senderName + " is paired"
end sub

sub onPairCode()
    c = m.crp.pairCode
    if c <> invalid and c.url <> invalid and m.qr <> invalid then m.qr.text = c.url
end sub

sub onQrImage()
    m.idle.qr = m.qr.image
end sub

sub onHost()
    m.idle.host = m.crp.host
    m.settings.host = m.crp.host
end sub

sub onSenders()
    m.settings.senders = m.crp.senders
end sub

sub onServerError()
    m.idle.notice = m.crp.serverError
end sub

' ---- screens --------------------------------------------------------------------

function isPlayingState(s as string) as boolean
    return s = "loading" or s = "buffering" or s = "playing" or s = "paused"
end function

function currentMode() as string
    v = m.player.view
    st = "idle"
    if v <> invalid then st = v.state
    if isPlayingState(st) then return "player"
    if st = "error" then return "error"
    if m.settingsOpen then return "settings"
    return "idle"
end function

sub onView()
    v = m.player.view
    if v = invalid then return
    mode = currentMode()
    if mode = "player" and m.settingsOpen then m.settingsOpen = false
    m.idle.visible = mode = "idle"
    m.settings.visible = mode = "settings"
    m.errorScreen.visible = mode = "error"
    m.player.visible = mode = "player"
    if mode = "error" and v.error <> invalid then m.errorScreen.error = { message: v.error.message, title: v.title }
    m.overlay.view = v
    if mode <> "player"
        m.overlay.visible = false
        closePanel()
        cancelSeek()
    end if
    m.pauseBadge.visible = mode = "player" and v.state = "paused" and not m.overlay.visible
    if mode <> m.lastMode
        m.lastMode = mode
        if mode = "player" then showOverlay()
        if mode = "idle" or mode = "settings" or mode = "error" then UiPlay(m.fades[mode])
        restoreFocus()
    end if
end sub

sub onQueueView()
    if m.panel = "queue" then fillQueuePanel()
end sub

sub restoreFocus()
    if m.pairing.visible
        m.top.setFocus(true)
    else if m.panel = "queue"
        m.queuePanel.focusList = true
    else if m.panel = "options"
        m.optionsPanel.focusList = true
    else if m.panel = "confirm"
        m.confirmPanel.focusList = true
    else if currentMode() = "settings"
        m.settings.focusList = true
    else
        m.top.setFocus(true)
    end if
end sub

sub showOverlay()
    if not m.overlay.visible then UiPlay(m.fades.overlay)
    m.overlay.visible = true
    m.pauseBadge.visible = false
    m.overlayTimer.control = "stop"
    m.overlayTimer.control = "start"
end sub

sub hideOverlay()
    m.overlayTimer.control = "stop"
    m.overlay.visible = false
    v = m.player.view
    m.pauseBadge.visible = v <> invalid and v.state = "paused"
end sub

sub onOverlayTimer()
    if m.panel <> "" or m.holdDir <> 0 or m.pendingSeek <> invalid
        m.overlayTimer.control = "start"
        return
    end if
    hideOverlay()
end sub

' ---- panels ----------------------------------------------------------------------

sub openPanel(name as string)
    closePanel()
    m.panel = name
    if name = "queue"
        fillQueuePanel()
        m.queuePanel.visible = true
        m.queuePanel.focusList = true
    else if name = "options"
        fillOptionsPanel()
        m.optionsPanel.visible = true
        m.optionsPanel.focusList = true
    else if name = "confirm"
        m.confirmPanel.focusIndex = 0
        m.confirmPanel.visible = true
        m.confirmPanel.focusList = true
    end if
end sub

sub closePanel()
    if m.panel = "" then return
    m.queuePanel.visible = false
    m.optionsPanel.visible = false
    m.confirmPanel.visible = false
    m.panel = ""
    m.top.setFocus(true)
end sub

sub fillQueuePanel()
    v = m.player.view
    q = m.player.queueView
    if q = invalid then q = []
    items = []
    for i = 0 to q.Count() - 1
        detail = ""
        if v.index <> invalid and i = v.index then detail = "Playing"
        items.Push({ title: q[i].title, detail: detail, id: q[i].id })
    end for
    m.queueItems = items
    m.queuePanel.message = q.Count().ToStr() + " items. OK plays one."
    m.queuePanel.items = items
    if v.index <> invalid and m.queuePanel.visible = false then m.queuePanel.focusIndex = v.index
end sub

sub onQueueSelected()
    i = m.queuePanel.selected
    if i < m.queueItems.Count() then m.player.callFunc("applyLocal", { "type": "jump", "itemId": m.queueItems[i].id })
    closePanel()
    showOverlay()
end sub

sub fillOptionsPanel()
    v = m.player.view
    subs = "Off"
    if v.textTracks.Count() = 0 then subs = "None for this item"
    for each tr in v.textTracks
        if tr.id = v.textTrackId then subs = tr.label
    end for
    repeatLabels = { off: "Off", one: "This item", all: "Whole queue" }
    m.optionsPanel.message = "OK changes a setting."
    m.optionsPanel.items = [{ title: "Subtitles", detail: subs }, { title: "Repeat", detail: repeatLabels[v.repeat] }]
end sub

sub onOptionSelected()
    v = m.player.view
    i = m.optionsPanel.selected
    if i = 0 and v.textTracks.Count() > 0
        ' Off -> first track -> ... -> last track -> Off
        nextId = v.textTracks[0].id
        for k = 0 to v.textTracks.Count() - 1
            if v.textTracks[k].id = v.textTrackId
                nextId = invalid
                if k + 1 < v.textTracks.Count() then nextId = v.textTracks[k + 1].id
            end if
        end for
        m.player.callFunc("applyLocal", { "type": "setTextTrack", "trackId": nextId })
    else if i = 1
        order = { off: "all", all: "one", one: "off" }
        m.player.callFunc("applyLocal", { "type": "setRepeat", "mode": order[v.repeat] })
    end if
    fillOptionsPanel()
end sub

sub onConfirmSelected()
    choice = m.confirmPanel.selected
    closePanel()
    if choice = 0 then m.player.callFunc("applyLocal", { "type": "stop" })
end sub

' ---- seeking ------------------------------------------------------------------------

sub startHold(dir as integer)
    m.holdDir = dir
    addSeek(dir * 10000)
    m.commitTimer.control = "stop"
    m.holdTimer.control = "start"
end sub

' Holding Left/Right keeps stepping, in double steps.
sub onHoldFire()
    if m.holdDir <> 0 then addSeek(m.holdDir * 20000)
end sub

sub endHold()
    if m.holdDir = 0 then return
    m.holdDir = 0
    m.holdTimer.control = "stop"
    m.commitTimer.control = "start"
end sub

sub addSeek(deltaMs as integer)
    v = m.player.view
    if v = invalid or v.live then return
    base = v.positionMs
    if m.pendingSeek <> invalid then base = m.pendingSeek
    target = base + deltaMs
    if target < 0 then target = 0
    if v.durationMs <> invalid and target > v.durationMs then target = v.durationMs
    m.pendingSeek = target
    m.overlay.previewMs = target
end sub

sub onCommitSeek()
    if m.pendingSeek = invalid then return
    target = m.pendingSeek
    m.pendingSeek = invalid
    m.overlay.previewMs = -1
    m.player.callFunc("applyLocal", { "type": "seek", "positionMs": target })
end sub

sub cancelSeek()
    m.holdDir = 0
    m.holdTimer.control = "stop"
    m.commitTimer.control = "stop"
    m.pendingSeek = invalid
    m.overlay.previewMs = -1
end sub

' ---- remote -------------------------------------------------------------------------

function onKeyEvent(key as string, press as boolean) as boolean
    if not press
        if key = "left" or key = "right" then endHold()
        return false
    end if
    if m.exiting then return true

    if m.pairing.visible
        if key = "back"
            m.crp.uiAction = { action: "cancelPairing" }
            m.pairing.request = { active: false }
            restoreFocus()
        end if
        return true
    end if

    if m.panel <> ""
        if key = "back" or (key = "options" and m.panel = "options")
            closePanel()
            if currentMode() = "player" then showOverlay()
        end if
        return true
    end if

    mode = currentMode()
    if mode = "player" then return playerKey(key)
    if mode = "error"
        if key = "OK" or key = "back" then m.player.callFunc("applyLocal", { "type": "stop" })
        return true
    end if
    if mode = "settings"
        if key = "back"
            m.settingsOpen = false
            onView()
        end if
        return true
    end if
    ' idle
    if key = "options" or key = "OK"
        m.settingsOpen = true
        onView()
        return true
    end if
    if key = "back"
        beginExit()
        return true
    end if
    return false
end function

function playerKey(key as string) as boolean
    v = m.player.view
    wasVisible = m.overlay.visible
    if key = "back"
        if wasVisible
            hideOverlay()
        else
            openPanel("confirm")
        end if
        return true
    end if
    showOverlay()
    isImage = v.kind = "image"
    if key = "OK" or key = "play"
        if v.state = "paused"
            m.player.callFunc("applyLocal", { "type": "play" })
        else
            m.player.callFunc("applyLocal", { "type": "pause" })
        end if
    else if key = "left" or key = "right"
        dir = 1
        if key = "left" then dir = -1
        if isImage
            if dir > 0 then m.player.callFunc("applyLocal", { "type": "next" }) else m.player.callFunc("applyLocal", { "type": "previous" })
        else
            startHold(dir)
        end if
    else if key = "rewind" or key = "fastforward"
        dir = 1
        if key = "rewind" then dir = -1
        if isImage
            if dir > 0 then m.player.callFunc("applyLocal", { "type": "next" }) else m.player.callFunc("applyLocal", { "type": "previous" })
        else
            addSeek(dir * 30000)
            m.commitTimer.control = "stop"
            m.commitTimer.control = "start"
        end if
    else if key = "up" or key = "down"
        openPanel("queue")
    else if key = "options"
        openPanel("options")
    end if
    return true
end function

' ---- settings and launch --------------------------------------------------------------

sub onSettingsAction()
    a = m.settings.action
    if a = invalid then return
    if a.action = "rename"
        name = CastleCleanName(a.name)
        if name = ""
            m.toast.text = "The name can't be empty"
            return
        end if
        m.name = name
        CastleStoreSetName(name)
        m.crp.receiverName = name
        m.ssdp.receiverName = name
        m.idle.receiverName = name
        m.settings.receiverName = name
        m.toast.text = "Phones will see " + name
    else if a.action = "appearance"
        applyAppearance(a)
    else if a.action = "removeSender"
        m.crp.uiAction = a
        m.toast.text = "Phone removed"
    else if a.action = "forgetAll"
        m.crp.uiAction = a
        m.toast.text = "All phones removed"
    end if
end sub

' Saves the look and colour, then rebuilds every screen with them (ADR 0013: instant).
sub applyAppearance(req as object)
    prev = UiAppearance()
    a = CastleAppearanceParse({ look: req.look, color: req.color, motion: req.motion }, CastleTokens())
    CastleAppearanceSave(a)
    m.global.appearance = a
    t = UiTokens()
    m.top.backgroundColor = t.color.background
    for each n in [m.idle, m.settings, m.errorScreen, m.overlay, m.queuePanel, m.optionsPanel, m.confirmPanel, m.pairing, m.toast]
        n.restyle = true
    end for
    buildPauseBadge()
    if m.qr <> invalid then m.qr.targetPx = CastleQrTargetPx(a.look)
    restoreFocus()
    if a.look <> prev.look
        m.toast.text = "Look: " + CastleLookName(a.look)
    else if a.color <> prev.color
        m.toast.text = "Colour: " + CastleFamilyName(a.color)
    else if a.motion
        m.toast.text = "Ambient motion on"
    else
        m.toast.text = "Ambient motion off"
    end if
end sub

sub onLaunchArgs()
    handleDeepLink(m.top.launchArgs)
end sub

sub onInputArgs()
    handleDeepLink(m.top.inputArgs)
end sub

' contentId=castle.receiver lands on the idle screen; playback in progress is kept.
sub handleDeepLink(args as dynamic)
    if not CastleIsReceiverDeepLink(args) then return
    closePanel()
    if m.settingsOpen
        m.settingsOpen = false
        onView()
    end if
    restoreFocus()
end sub

sub beginExit()
    m.exiting = true
    m.crp.shutdown = true
    m.ssdp.shutdown = true
    m.exitTimer.control = "start"
end sub

sub onTaskStopped()
    if m.exiting and m.crp.stopped and m.ssdp.stopped then finishExit()
end sub

sub finishExit()
    m.player.callFunc("applyLocal", { "type": "stop" })
    m.top.exitRequested = true
end sub
