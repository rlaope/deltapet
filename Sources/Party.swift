import AppKit
import AVFAudio

final class Party: NSObject, NSMenuDelegate, NSApplicationDelegate {
    let art: Library
    let prefs: UserDefaults
    var pets = [Companion]()
    var scale: CGFloat
    var active: Set<Hero>
    var hidden = false
    var still: Bool
    var bolt: Buster?
    var camp: Campfire?
    let fx = SpellCanvas()
    let effect = Overlay(size:CGSize(width:1,height:1), passive:true)
    let menu = Chooser(frame:Rect(origin:.zero,size:Chooser.size))
    let chooser = Overlay(size:Chooser.size)
    var status: NSStatusItem?
    var timer: Timer?
    var monitor: Any?
    var pausedAudio: [AVAudioPlayer] = []
    private var updateTask: URLSessionDataTask?
    private var updateTimer: Timer?
    var anchor = Point.zero
    private(set) var restarting = false

    init(art: Library, prefs: UserDefaults = .standard) {
        self.art = art
        self.prefs = prefs
        still = prefs.bool(forKey:"still")
        scale = CGFloat([1,2,3].contains(prefs.integer(forKey:"zoom")) ? prefs.integer(forKey:"zoom") : 2)
        let members = (prefs.array(forKey:"party") as? [Int] ?? []).compactMap(Hero.init(rawValue:))
        active = Set(members.isEmpty ? Hero.allCases : members)
        super.init()
        art.muted = prefs.bool(forKey:"muted")
        for h in Hero.allCases { pets.append(Companion(h,party:self)) }
        effect.contentView = fx
        fx.art = art
        // The pets live on every Space. A hidden, reused picker must instead
        // follow the Space that receives the next right-click.
        chooser.collectionBehavior = [.moveToActiveSpace, .transient, .fullScreenAuxiliary, .ignoresCycle]
        if #available(macOS 13.0, *) { chooser.collectionBehavior.insert(.canJoinAllApplications) }
        chooser.contentView = menu
        chooser.level = NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+2)
        effect.level = NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+1)
        menu.art = art
        menu.fireSoundOn = !prefs.bool(forKey:"fireMuted")
        menu.toggleFireSound = { [weak self] in
            guard let self else { return }
            self.menu.fireSoundOn.toggle()
            self.prefs.set(!self.menu.fireSoundOn,forKey:"fireMuted")
            self.syncFireSound()
        }
        menu.choose = { [weak self] h, multiple in self?.select(h,multiple:multiple) }
        menu.toggleRest = { [weak self] in
            guard let self else { return }
            self.toggleCamp(at:self.menu.source)
            self.art.play("select")
        }
        menu.close = { [weak self] in self?.dismiss() }
        menu.quit = { NSApp.terminate(nil) }
        menu.checkForUpdates = { [weak self] in self?.checkForUpdates() }
        menu.openDownload = { [weak self] in
            self?.dismiss()
            NSWorkspace.shared.open(Updates.site)
        }
        arrange(restore:true)
    }
    func run() {
        installStatus()
        NotificationCenter.default.addObserver(self, selector:#selector(screensChanged),
            name:NSApplication.didChangeScreenParametersNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector:#selector(activeSpaceChanged),
            name:NSWorkspace.activeSpaceDidChangeNotification, object:nil)
        monitor = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] _ in
            self?.dismiss()
        }
        let timer = Timer(timeInterval:1/30,repeats:true) { [weak self] _ in self?.tick(NSEvent.mouseLocation) }
        timer.tolerance = 0.002
        self.timer = timer
        RunLoop.main.add(timer, forMode:.common)
        sync()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if hidden && !restarting { setHidden(false) }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        if status != nil && !restarting { save() }
    }

    private func setHidden(_ value: Bool) {
        dismiss()
        hidden = value
        if hidden {
            bolt = nil
            fx.show(nil,in:effect)
            for pet in pets {
                pet.pressed = nil
                pet.dragged = false
                pet.stopAction()
                art.cancel(pet.hero,paused:&pausedAudio)
            }
            for key in ["move","select","open"] { art.stop(key) }
        }
        timer?.fireDate = hidden ? .distantFuture : Date()
        syncFireSound()
        sync()
    }
    func screen(_ p: Point) -> Rect {
        let displays = NSScreen.screens
        if let match = displays.first(where: { $0.frame.contains(p) }) { return match.visibleFrame }
        return displays.min { ($0.frame.closest(p)-p).length < ($1.frame.closest(p)-p).length }!.visibleFrame
    }
    func limit(_ p: Point, _ hero: Hero) -> Point {
        let r = screen(p)
        return p.clamped(Rect(x:r.minX+17*scale,y:r.minY+5,width:r.width-34*scale,
                            height:r.height-hero.height*scale-10))
    }
    func occupied(_ p: Point, byOtherThan h: Hero) -> Bool {
        pets.contains { $0.hero != h && active.contains($0.hero)
            && abs($0.feet.x-p.x)<32*scale && abs($0.feet.y-p.y)<40*scale }
    }
    func arrange(restore: Bool) {
        let r = screen(NSEvent.mouseLocation)
        for pet in pets {
            let saved = prefs.array(forKey:pet.hero.key) as? [Double]
            let first = Point(x:r.midX+CGFloat(pet.hero.rawValue-1)*56*scale, y:r.minY+35)
            if restore, let a = saved, a.count == 2, NSScreen.screens.contains(where: { $0.frame.contains(Point(x:a[0],y:a[1])) }) {
                pet.place(Point(x:a[0],y:a[1]))
            } else { pet.place(first) }
            pet.wait += pet.hero.rawValue*18
        }
    }
    private func syncFireSound() {
        if camp != nil && !hidden && menu.fireSoundOn && !art.muted {
            if !art.firePlaying { art.play("fire") }
        } else {
            art.stop("fire")
        }
    }

    func toggleCamp(at hero: Hero) {
        pausedAudio.removeAll()
        dismiss()
        if let old = camp {
            old.panel.orderOut(nil)
            old.panel.contentView = nil
            camp = nil
            for pet in pets {
                pet.resize()
                pet.feet = limit(old.previous[pet.hero] ?? pet.home,pet.hero)
                pet.rest(for:60)
            }
        } else {
            let fire = Campfire(pets:pets)
            camp = fire
            bolt = nil
            fx.show(nil,in:effect)
            for pet in pets {
                pet.pressed = nil
                pet.dragged = false
                pet.stopAction()
                art.cancel(pet.hero,paused:&pausedAudio)
                pet.rest(for:60)
                pet.resize()
            }
            fire.layout(active,scale:scale)
            let offset = fire.seats[hero] ?? .zero
            fire.move(to:pets[hero.rawValue].feet-offset*scale,party:self,on:screen(pets[hero.rawValue].feet))
        }
        menu.resting = camp != nil
        syncFireSound()
        sync()
    }

    func save() {
        for pet in pets { prefs.set([Double(pet.home.x),Double(pet.home.y)],forKey:pet.hero.key) }
        prefs.set(active.map(\.rawValue).sorted(), forKey:"party")
        prefs.set(still,forKey:"still")
        prefs.set(art.muted,forKey:"muted")
        prefs.set(!menu.fireSoundOn,forKey:"fireMuted")
        prefs.set(Int(scale),forKey:"zoom")
    }
    @objc func activeSpaceChanged() {
        // A desktop switch can swallow mouseUp. Keep positions and the camp
        // intact, but release the old gesture and any paused menu audio.
        dismiss()
        for pet in pets where pet.pressed != nil {
            if pet.dragged && camp == nil { pet.home = pet.feet }
            pet.pressed = nil
            pet.dragged = false
        }
    }
    @objc func screensChanged() {
        dismiss()
        for pet in pets { pet.place(pet.home) }
        if let camp { camp.move(to:camp.center,party:self) }
        sync()
    }
    func sync() {
        let cursor = NSEvent.mouseLocation
        for pet in pets { pet.sync(cursor) }
        if let camp {
            if hidden { camp.panel.orderOut(nil) }
            else { camp.panel.present(at:camp.center-camp.origin*scale) }
        }
    }
    func tick(_ cursor: Point) {
        guard !hidden else { return }
        // Window ordering outlives a Space even when the panel isn't onscreen.
        if chooser.isVisible && !chooser.isOnActiveSpace { dismiss() }
        if chooser.isVisible {
            menu.updateHover(cursor-chooser.frame.origin)
        } else if let camp {
            camp.advance(pets)
            return
        } else {
            if var b = bolt {
                b.age += 1
                if b.age == b.arrival { art.play("hit") }
                bolt = b.finished ? nil : b
            }
            for pet in pets where active.contains(pet.hero) { pet.step(cursor) }
            if bolt != nil || effect.isVisible { fx.show(bolt,in:effect) }
        }
        for pet in pets { pet.sync(cursor) }
    }
    func toggleChooser(_ pet: Companion) {
        if chooser.isVisible {
            let alreadyHere = chooser.isOnActiveSpace && chooser.frame.intersects(screen(pet.feet))
            dismiss()
            if alreadyHere { return }
        }
        anchor = pet.feet
        menu.source = pet.hero
        menu.selected = active
        let r = screen(anchor).insetBy(dx:6,dy:6)
        let xs = camp == nil ? [anchor.x] : pets.filter { active.contains($0.hero) }.map { $0.feet.x } + [camp!.center.x]
        var x = (xs.max() ?? anchor.x) + 22*scale
        if x+Chooser.size.width>r.maxX { x = (xs.min() ?? anchor.x)-22*scale-Chooser.size.width }
        let y = anchor.y+pet.hero.height*scale/2-Chooser.size.height/2
        let area = Rect(origin:r.origin,size:CGSize(width:r.width-Chooser.size.width,height:r.height-Chooser.size.height))
        pausedAudio = art.freeze()
        art.play("open")
        chooser.present(at: Point(x:x,y:y).clamped(area))
    }
    private func checkForUpdates() {
        guard updateTask == nil else { return }
        updateTimer?.invalidate()
        menu.updateResult = .checking
        updateTask = Updates.check { [weak self] result in
            guard let self, self.chooser.isVisible else { return }
            self.updateTask = nil
            self.menu.updateResult = result
            let delay: TimeInterval
            if case .newer = result { delay = 12 } else { delay = 3 }
            self.updateTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                self?.menu.updateResult = nil
            }
        }
    }
    func dismiss() {
        guard chooser.isVisible else { return }
        updateTask?.cancel()
        updateTask = nil
        updateTimer?.invalidate()
        menu.updateResult = nil
        chooser.orderOut(nil)
        art.stop("open")
        if !art.muted { pausedAudio.forEach { $0.play() } }
        pausedAudio.removeAll()
    }
    func select(_ h: Hero, multiple: Bool) {
        if let camp {
            if !multiple { active = [h] }
            else if !active.contains(h) { active.insert(h) }
            else if active.count > 1 { active.remove(h) }
            else { return }
            camp.layout(active,scale:scale)
            camp.move(to:camp.center,party:self)
            menu.selected = active
            art.play("select")
            if !multiple { dismiss() }
            save()
            sync()
            return
        }
        let target = pets[h.rawValue]
        if multiple {
            if active.contains(h) {
                guard active.count > 1 else { return }
                active.remove(h)
                target.stopAction()
                art.cancel(h,paused:&pausedAudio)
            } else {
                let r = screen(anchor)
                let offsets: [CGFloat] = [1,-1,2,-2,3,-3]
                let nearby = offsets.map { anchor+Point(x:$0*48*scale,y:0) }
                let point = nearby.first {
                    r.insetBy(dx:18*scale,dy:0).contains($0) && !occupied($0,byOtherThan:h)
                        && (!chooser.isVisible || !chooser.frame.insetBy(dx:-17*scale,dy:0).contains($0))
                } ?? nearby.first { r.insetBy(dx:18*scale,dy:0).contains($0) && !occupied($0,byOtherThan:h) }
                target.place(point ?? anchor)
                active.insert(h)
            }
        } else {
            for pet in pets { pet.stopAction(); art.cancel(pet.hero,paused:&pausedAudio) }
            active = [h]
            target.place(anchor)
        }
        if !active.contains(.susie) || !multiple {
            bolt = nil
            fx.show(nil,in:effect)
        }
        if !multiple { pausedAudio.removeAll() }
        menu.selected = active
        art.play("select")
        if !multiple { dismiss() }
        save()
        sync()
    }
    func installStatus() {
        let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        status = item
        if let url = Bundle.main.url(forResource:"Tray",withExtension:"png"),
           let tray = NSImage(contentsOf:url) {
            item.button?.image = NSImage(size:NSSize(width:18,height:18),flipped:false) { box in
                tray.draw(in:box,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,
                          hints:[.interpolation:NSImageInterpolation.none.rawValue])
                return true
            }
        } else {
            item.button?.image = NSImage(cgImage:art.frame("soul").image,size:NSSize(width:16,height:16))
        }
        item.button?.toolTip = "DeltaPet"
        item.button?.setAccessibilityLabel("DeltaPet")
        let m = NSMenu()
        m.delegate = self
        item.menu = m
        menuNeedsUpdate(m)
    }
    func menuNeedsUpdate(_ m: NSMenu) {
        dismiss()
        m.removeAllItems()
        func add(_ title: String, _ tag: Int, _ checked: Bool = false) {
            let item = m.addItem(withTitle:title,action:#selector(command(_:)),keyEquivalent:tag == 99 ? "q" : "")
            item.tag = tag
            item.state = checked ? .on : .off
            item.target = self
        }
        add(hidden ? "Show Party" : "Hide Party",11)
        m.addItem(.separator())
        for h in Hero.allCases { add(h.title,h.rawValue,active.contains(h)) }
        m.addItem(.separator())
        let label = "Campfire"
        add(label,14,camp != nil)
        if #available(macOS 11.0, *) {
            m.items.last?.image = NSImage(systemSymbolName:"flame.fill",accessibilityDescription:label)
        }
        m.items.last?.toolTip = label
        add("Gather Everyone Here",10)
        add("Pause Walking",12,still)
        add("Mute All Sounds",13,art.muted)
        m.addItem(.separator())
        for i in 1...3 { add("Size  \(i)×",20+i,scale == CGFloat(i)) }
        m.addItem(.separator())
        add("Restart DeltaPet",98)
        add("Quit DeltaPet",99)
    }
    @objc func command(_ sender: NSMenuItem) {
        guard !restarting else { return }
        dismiss()
        switch sender.tag {
        case 0...2:
            anchor = pets.first(where:{active.contains($0.hero)})!.feet
            select(Hero(rawValue:sender.tag)!,multiple:true)
        case 10:
            if camp != nil { toggleCamp(at:.kris) }
            if hidden { setHidden(false) }
            active = Set(Hero.allCases)
            bolt = nil
            arrange(restore:false)
        case 11:
            setHidden(!hidden)
        case 12:
            still.toggle()
            for pet in pets { pet.rest(for:12) }
        case 13:
            art.muted.toggle()
            syncFireSound()
        case 14:
            if hidden { setHidden(false) }
            toggleCamp(at:pets.first(where:{active.contains($0.hero)})!.hero)
        case 21...23:
            scale = CGFloat(sender.tag-20)
            if let camp {
                for pet in pets { pet.resize() }
                camp.layout(active,scale:scale)
                camp.move(to:camp.center,party:self)
            } else {
                for pet in pets { pet.resize(); pet.place(pet.feet) }
            }
        case 98: restart(); return
        case 99: NSApp.terminate(nil); return
        default: return
        }
        if bolt == nil { fx.show(nil,in:effect) }
        sync()
        save()
    }

    func restartArguments() -> [String] {
        var arguments = ["--restart-from", String(ProcessInfo.processInfo.processIdentifier)]
        if let camp { arguments += ["--campfire", "-campCenter", NSStringFromPoint(camp.center)] }
        return arguments
    }

    private func restart() {
        restarting = true
        save()
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.activates = false
        config.addsToRecentItems = false
        config.arguments = restartArguments()
        NSWorkspace.shared.openApplication(at:Bundle.main.bundleURL,configuration:config) { app,error in
            DispatchQueue.main.async {
                if let app, app != NSRunningApplication.current, !app.isTerminated {
                    NSApp.terminate(nil)
                } else {
                    self.restarting = false
                    let alert = NSAlert()
                    alert.messageText = "Couldn’t restart DeltaPet."
                    alert.informativeText = "The current app will keep running. To restart manually, quit DeltaPet and open it again."
                    if let error { alert.informativeText += " (Error \((error as NSError).code))" }
                    alert.addButton(withTitle:"OK")
                    alert.runModal()
                }
            }
        }
    }
}

extension Rect {
    func closest(_ p: Point) -> Point { p.clamped(self) }
}
