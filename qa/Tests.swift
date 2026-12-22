import AppKit

func runTests() throws {
    let art = try Library(folder: URL(fileURLWithPath:"Resources"))
    let suite = "local.DeltaPet.Test.\(UUID().uuidString)"
    let prefs = UserDefaults(suiteName:suite)!
    defer { prefs.removePersistentDomain(forName:suite) }
    let party = Party(art:art,prefs:prefs)
    art.muted = true
    let statusMenu = NSMenu()
    party.menuNeedsUpdate(statusMenu)
    precondition(statusMenu.items.filter { !$0.isSeparatorItem }.map(\.title) == [
        "Hide Party", "Kris", "Susie", "Ralsei", "Campfire", "Gather Everyone Here",
        "Pause Walking", "Mute All Sounds", "Size  1×", "Size  2×", "Size  3×",
        "Restart DeltaPet", "Quit DeltaPet"
    ])
    precondition(party.pets.map { $0.panel.title } == ["Kris", "Susie", "Ralsei"])
    print("PASS English DeltaPet status menu and character window titles")
    var sounds = [String]()
    art.played = { sounds.append($0) }
    let k = party.pets[0], s = party.pets[1], r = party.pets[2]
    let screen = NSScreen.screens.first!.visibleFrame
    let base = Point(x:screen.minX+175,y:screen.minY+150)
    let cursor = base+Point(x:845,y:210)
    let origin = base-Point(x:132,y:76)
    func setup() {
        k.place(base+Point(x:250,y:0))
        s.place(base)
        r.place(base+Point(x:470,y:0))
        party.sync()
    }
    func advance(_ n: Int, _ at: Point? = nil) {
        for _ in 0..<n { party.tick(at ?? cursor) }
    }
    func send(_ win: NSWindow, _ type: NSEvent.EventType, _ pos: Point, _ t: Double = 1) {
        let event = NSEvent.mouseEvent(with:type,location:pos,modifierFlags:[],timestamp:t,windowNumber:win.windowNumber,
                                       context:nil,eventNumber:1,clickCount:1,pressure:1)!
        NSApp.sendEvent(event)
    }
    func click(_ p: Companion, right: Bool = false) {
        let pt = p.pivot + Point(x:0,y:35)
        p.sync(p.panel.frame.origin+pt)
        send(p.panel,right ? .rightMouseDown : .leftMouseDown,pt)
        send(p.panel,right ? .rightMouseUp : .leftMouseUp,pt,1.09)
    }
    func expectHit(_ panel: NSWindow, at point: Point) {
        // WindowServer can take longer to present a panel under Rosetta.
        let deadline = ProcessInfo.processInfo.systemUptime + 1
        while NSWindow.windowNumber(at:point,belowWindowWithWindowNumber:0) != panel.windowNumber {
            precondition(ProcessInfo.processInfo.systemUptime < deadline, "Panel did not receive input at \(point)")
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.01))
        }
        precondition(panel.isVisible && panel.isOnActiveSpace)
    }
    func expectChooser(_ pet: Companion) {
        precondition(party.menu.source == pet.hero && party.screen(pet.feet).contains(party.chooser.frame))
        expectHit(party.chooser,at:party.chooser.frame.origin + Point(x:150,y:74+Chooser.footer))
    }
    func render(_ id: String, _ offset: Point, _ width: Int, _ height: Int) -> NSBitmapImageRep {
        let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context = NSGraphicsContext(bitmapImageRep:image)!
        let ctx = context.cgContext
        ctx.setFillColor(NSColor(srgbRed:0.12,green:0.125,blue:0.18,alpha:1).cgColor)
        if id != "campfire" { ctx.fill(Rect(x:0,y:0,width:width,height:height)) }
        for panel in party.pets.flatMap({ [$0.panel,$0.stage] }) + [party.effect,party.camp?.panel,party.chooser].compactMap({ $0 }) where panel.isVisible {
            panel.displayIfNeeded()
            let rel = panel.frame.origin-offset
            ctx.saveGState()
            ctx.translateBy(x:rel.x,y:rel.y)
            ctx.clip(to:panel.contentView!.bounds)
            let view = panel.contentView!
            let cached = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:cached)
            ctx.interpolationQuality = .none
            ctx.draw(cached.cgImage!,in:view.bounds)
            ctx.restoreGState()
        }
        return image
    }
    func snap(_ id: String, _ offset: Point, _ width: Int, _ height: Int) throws {
        let image = render(id, offset, width, height)
        try image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"qa/"+id+".png"))
    }
    setup()
    s.panel.orderFrontRegardless()
    s.panel.display()
    RunLoop.main.run(until: Date(timeIntervalSinceNow:0.1))
    for pt in [s.feet+Point(x:0,y:38),s.feet+Point(x:90,y:55),s.feet+Point(x:-36,y:53)] {
        let hit = NSWindow.windowNumber(at:pt,belowWindowWithWindowNumber:0)
        precondition((hit==s.panel.windowNumber) == s.body.contains(pt))
        print("WindowServer hit at",pt,"body:",hit==s.panel.windowNumber)
    }
    // Exercise AVAudioPlayer itself with output gain zero in QA builds.
    art.muted = false
    click(s)
    RunLoop.main.run(until: Date(timeIntervalSinceNow:0.18))
    click(s,right:true)
    let charging = party.pausedAudio
    precondition(charging.count==1 && charging[0].currentTime>0)
    party.activeSpaceChanged()
    precondition(!party.chooser.isVisible && party.pausedAudio.isEmpty && charging[0].isPlaying)
    click(s,right:true)
    expectChooser(s)
    precondition(party.pausedAudio.contains(where: { $0 === charging[0] }))
    send(party.chooser,.leftMouseDown,Point(x:150,y:24+Chooser.footer))
    party.dismiss()
    precondition(party.pausedAudio.isEmpty && !charging[0].isPlaying)
    print("PASS cancel paused AVAudioPlayer with nonzero playback position")
    art.muted = true
    party.active = Set(Hero.allCases)
    setup()
    click(s,right:true)
    precondition(party.chooser.isVisible && party.active.count==3)
    expectChooser(s)
    print("WindowServer chooser hit confirmed")
    try snap("chooser",origin,700,230)
    precondition(Updates.compare("1.3.10\n", installed:"1.3.2") == .newer("1.3.10"))
    for release in ["1.3.2", "1.3.1", "0.9.9"] {
        precondition(Updates.compare(release, installed:"1.3.2") == .current)
    }
    for bad in ["", "<html>", "1.3", "1.3.-3", "1.3.2.1", "1.3.333333"] {
        precondition(Updates.compare(bad, installed:"1.3.2") == .unavailable)
    }
    let update = Point(x:240,y:30), quit = Point(x:276,y:30)
    let menu = party.menu
    let actions = (menu.checkForUpdates,menu.openDownload,menu.quit)
    var checks = 0, opens = 0, quits = 0
    menu.checkForUpdates = { checks += 1; menu.updateResult = .checking }
    menu.openDownload = { opens += 1 }
    menu.quit = { quits += 1 }
    send(party.chooser,.leftMouseDown,update)
    send(party.chooser,.leftMouseDown,update)
    precondition(checks == 1 && !menu.resting)
    menu.updateResult = .newer("1.3.10")
    send(party.chooser,.leftMouseDown,Point(x:60,y:30))
    precondition(opens == 1 && party.camp == nil)
    try snap("update-offer", party.chooser.frame.origin, 300, 180)
    menu.updateResult = nil
    send(party.chooser,.leftMouseDown,quit)
    send(party.chooser,.leftMouseUp,update)
    precondition(quits == 0)
    send(party.chooser,.leftMouseDown,quit)
    send(party.chooser,.leftMouseUp,quit)
    precondition(quits == 1 && party.active.count == 3)
    (menu.checkForUpdates,menu.openDownload,menu.quit) = actions
    print("PASS update version parsing, single check, download offer and deliberate quit")

    send(party.chooser,.leftMouseDown,Point(x:150,y:74+Chooser.footer))
    precondition(party.active == [.susie] && !party.chooser.isVisible)
    click(s,right:true)
    for x in [54,246] { send(party.chooser,.leftMouseDown,Point(x:CGFloat(x),y:24+Chooser.footer)) }
    precondition(party.active.count==3)
    party.dismiss()
    setup()
    let locations = party.pets.map(\.feet)
    click(s)
    advance(47)
    click(s,right:true)
    let fireButton = Point(x:78,y:30)
    let soundButton = Point(x:168,y:30)
    art.muted = false
    send(party.chooser,.leftMouseDown,fireButton)
    let firstCamp = party.camp!
    precondition(!party.chooser.isVisible && party.bolt == nil && !party.effect.isVisible)
    precondition(firstCamp.panel.ignoresMouseEvents && party.pets.allSatisfy { $0.action == nil })
    precondition(s.feet == locations[1] && sounds.contains("fire"))
    precondition(art.firePlaying && party.menu.fireSoundOn)
    click(s,right:true)
    send(party.chooser,.leftMouseDown,soundButton)
    precondition(!art.firePlaying && !art.muted && !party.menu.fireSoundOn)
    precondition(party.chooser.isVisible && party.camp === firstCamp && prefs.bool(forKey:"fireMuted"))
    try snap("camp-muted",firstCamp.center-Point(x:156,y:92),580,251)
    let reloaded = Party(art:try Library(folder: URL(fileURLWithPath:"Resources")),prefs:prefs)
    precondition(!reloaded.menu.fireSoundOn)
    send(party.chooser,.leftMouseDown,soundButton)
    precondition(art.firePlaying && party.menu.fireSoundOn && party.camp === firstCamp)
    send(party.chooser,.leftMouseDown,soundButton)
    party.dismiss()
    let command = NSMenuItem()
    for tag in [11,11,13,13] {
        command.tag = tag
        party.command(command)
        precondition(!art.firePlaying)
    }
    click(s,right:true)
    send(party.chooser,.leftMouseDown,fireButton)
    precondition(party.camp == nil && !art.firePlaying)
    click(s,right:true)
    send(party.chooser,.leftMouseDown,soundButton)
    precondition(!art.firePlaying && party.menu.fireSoundOn && party.camp == nil)
    send(party.chooser,.leftMouseDown,fireButton)
    precondition(art.firePlaying)
    let fire = party.camp!
    command.tag = 13
    party.command(command)
    precondition(!art.firePlaying && party.menu.fireSoundOn)
    party.command(command)
    precondition(art.firePlaying)
    print("PASS fire-only mute, live playback, independent menu state, preference restore, visibility, master mute and camp re-entry")
    let seats = party.pets.map(\.feet)
    advance(13)
    try snap("campfire",fire.center-Point(x:153,y:46),306,206)
    if CommandLine.arguments.contains("--export-camp") {
        // Capture the actual camp panels at their native update rate, 10 fps.
        let count = 30, w = 306, h = 206
        let strip = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w,pixelsHigh:h*count,
            bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
            colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let ctx = NSGraphicsContext(bitmapImageRep:strip)!.cgContext
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fill(Rect(x:0,y:0,width:w,height:h*count))
        ctx.interpolationQuality = .none
        for frame in 0..<count {
            let image = render("campfire", fire.center-Point(x:153,y:46), w, h)
            ctx.draw(image.cgImage!, in:Rect(x:0,y:h*(count-1-frame),width:w,height:h))
            advance(3)
        }
        try strip.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"qa/camp-strip.png"))
    }
    let tray = NSMenu()
    party.menuNeedsUpdate(tray)
    precondition(tray.item(withTag:98)?.target === party && tray.item(withTag:99)?.target === party)
    let hide = tray.item(withTag:11)!
    party.command(hide)
    precondition(party.hidden && !fire.panel.isVisible && !art.firePlaying)
    precondition(!party.applicationShouldHandleReopen(NSApp,hasVisibleWindows:false))
    precondition(!party.hidden && fire.panel.isVisible && art.firePlaying)
    precondition(Array(party.restartArguments().suffix(3)) == ["--campfire","-campCenter",NSStringFromPoint(fire.center)])
    print("PASS status menu, hide, Finder reopen and restart parameters")
    advance(900)
    precondition(seats == party.pets.map(\.feet))
    click(k)
    precondition(fire.boost > 0 && k.action == nil)
    advance(1)
    let hand = k.pivot+Point(x:0,y:30)
    let drag = Point(x:157,y:60)
    send(k.panel,.leftMouseDown,hand)
    send(k.panel,.leftMouseDragged,hand+drag,1.3)
    send(k.panel,.leftMouseUp,hand,1.55)
    for (i,p) in party.pets.enumerated() { precondition(p.feet == seats[i]+drag) }
    // A Space change can interrupt a drag before AppKit sends mouseUp.
    send(k.panel,.leftMouseDown,hand)
    send(k.panel,.leftMouseDragged,hand+Point(x:10,y:0),1.3)
    precondition(k.pressed != nil && k.dragged)
    let center = fire.center, seated = party.pets.map(\.feet)
    for pet in party.pets {
        party.activeSpaceChanged()
        precondition(!party.chooser.isVisible && party.pets.allSatisfy { $0.pressed == nil && !$0.dragged })
        precondition(party.camp === fire && fire.center == center && art.firePlaying)
        precondition(party.pets.map(\.feet) == seated)
        expectHit(pet.panel,at:pet.feet+Point(x:0,y:35))
        click(pet,right:true)
        expectChooser(pet)
    }
    try snap("space-chooser",party.chooser.frame.origin,300,180)
    party.dismiss()
    print("PASS Space change dismisses picker, resumes audio, clears interrupted drag and accepts first right-click on every camper")
    click(s,right:true)
    try snap("camp-menu",fire.center-Point(x:156,y:92),580,251)
    for x in [54,150,54,150] {
        send(party.chooser,.leftMouseDown,Point(x:CGFloat(x),y:24+Chooser.footer))
        precondition(party.active.count == fire.seats.count && fire.panel.isVisible)
    }
    party.dismiss()
    for h in [Hero.kris,.susie,.ralsei] {
        party.select(h,multiple:false)
        advance(10)
        try snap("camp-"+h.key,fire.center-Point(x:150,y:45),300,212)
        precondition(fire.seats.count == 1)
    }
    party.select(.kris,multiple:true)
    party.select(.susie,multiple:true)
    for size in [3,1,2] {
        let item = NSMenuItem()
        item.tag = 20+size
        party.command(item)
        for corner in [screen.origin+Point(x:2,y:2),Point(x:screen.maxX-2,y:screen.maxY-2)] {
            fire.move(to:corner,party:party)
            party.sync()
            precondition(party.pets.allSatisfy {screen.contains($0.panel.frame)})
        }
    }
    click(r,right:true)
    send(party.chooser,.leftMouseDown,fireButton)
    precondition(party.camp == nil && !fire.panel.isVisible && party.pets.map(\.feet) == locations)
    precondition(!art.firePlaying)
    art.muted = true
    print("PASS Rest button, interrupted spell, 30 s fixed position, seated group drag, all party sizes, screen edges, restore")
    let down = k.pivot+Point(x:0,y:36)
    k.sync(k.panel.frame.origin+down)
    send(k.panel,.leftMouseDown,down)
    send(k.panel,.leftMouseDragged,down+Point(x:88,y:60),1.25)
    send(k.panel,.leftMouseUp,down,1.65)
    precondition(k.feet==base+Point(x:338,y:60) && k.action == nil)
    send(k.panel,.leftMouseDown,down)
    send(k.panel,.leftMouseUp,down,1.5)
    precondition(k.action == nil)
    setup()
    sounds = []
    click(k); click(r); click(s)
    advance(3)
    try snap("reactions",origin,680,240)
    advance(31)
    try snap("charge",origin,680,240)
    advance(10)
    precondition(party.bolt == nil)
    advance(1)
    precondition(party.bolt?.age==0 && party.bolt?.path.last?.p==cursor && s.pose().1==5)
    advance(2)
    try snap("launch",origin,700,270)
    let flight = party.bolt!.arrival
    advance(12)
    var wake = 0
    party.bolt!.parts { _,_,_,_,_,_ in wake += 1 }
    precondition(wake >= 11)
    try snap("flight",origin,1080,420)
    RunLoop.main.run(until:Date(timeIntervalSinceNow:0.08))
    let tip = party.bolt!.path[14].p
    let hitWindow = NSWindow.windowNumber(at:tip,belowWindowWithWindowNumber:0)
    print("WindowServer spell hit ignored:", hitWindow != party.effect.windowNumber)
    precondition(hitWindow != party.effect.windowNumber)
    click(s,right:true)
    advance(40,base)
    precondition(party.bolt?.age==14 && s.action==59)
    party.dismiss()
    advance(flight-14)
    precondition(sounds.contains("hit"))
    advance(3)
    var burst = 0
    party.bolt!.parts { _,_,a,_,_,_ in if abs(cos(a))>0.707 && abs(cos(a))<0.708 { burst += 1 } }
    precondition(burst>=8 && party.effect.ignoresMouseEvents)
    try snap("impact",origin,1150,460)
    advance(15)
    precondition(!party.effect.isVisible && party.bolt == nil)
    for id in ["charge","swing","hit","voice","heal","cast","sword"] { precondition(sounds.contains(id),id) }
    print("flight \(flight) ticks, \(wake) layers at tick 14, \(burst) diagonal impact shards. Audio events \(sounds)")
    setup()
    click(s)
    advance(51,base+Point(x:5,y:36))
    try snap("near",origin,410,260)
    advance(11,base+Point(x:5,y:36))
    try snap("near-impact",origin,410,260)
    advance(22)
    for p in [base,base+Point(x:1,y:1),cursor,base-Point(x:500,y:230),base+Point(x:3000,y:700)] {
        var b = Buster(from:base,to:p,scale:2,side:p.x<base.x ? -1:1)
        precondition((b.path.last!.p-p).length<0.01)
        while !b.finished {
            b.parts { pos,_,_,sx,sy,a in precondition(pos.x.isFinite && pos.y.isFinite && sx>0 && sy>0 && a>0) }
            b.age += 1
        }
    }
    for p in party.pets {
        p.place(Point(x:screen.maxX-1,y:screen.maxY-1))
        party.toggleChooser(p)
        precondition(screen.contains(party.chooser.frame))
        party.dismiss()
    }
    setup()
    advance(135)
    precondition(party.pets.contains(where:{ $0.feet != $0.home }))
    for pet in party.pets { precondition(screen.contains(pet.body)) }
    party.active = [.susie]
    setup()
    let aim = base + Point(x:610,y:64)
    click(s)
    advance(47,aim)
    try snap("rude-release",base-Point(x:100,y:50),870,250)
    advance(12,aim)
    try snap("rude-wake",base-Point(x:100,y:50),870,250)
    advance(party.bolt!.arrival-14+6,aim)
    try snap("rude-hit",base-Point(x:100,y:50),870,250)
    print("PASS AppKit mouse, hold, drag, menu, spell pause, cast, heal, sword, trajectory, bounds, walking")
}
