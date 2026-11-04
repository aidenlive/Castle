' Castle receiver channel. Launch args and roInput deep links go to MainScene;
' contentId=castle.receiver lands on the idle screen (crp-v1.md §8).

sub Main(args as dynamic)
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.setMessagePort(port)
    ' The look and colour exist before any component's init() reads them (ui.brs).
    screen.getGlobalNode().addFields({ appearance: CastleAppearanceLoad(CastleTokens()) })
    scene = screen.CreateScene("MainScene")
    screen.show()

    input = CreateObject("roInput")
    input.setMessagePort(port)
    scene.observeField("exitRequested", port)
    if args <> invalid then scene.launchArgs = args

    while true
        msg = wait(0, port)
        t = type(msg)
        if t = "roSGScreenEvent"
            if msg.isScreenClosed() then return
        else if t = "roInputEvent"
            if msg.isInput() then scene.inputArgs = msg.getInfo()
        else if t = "roSGNodeEvent"
            if msg.getField() = "exitRequested" and msg.getData() = true then screen.close()
        end if
    end while
end sub
