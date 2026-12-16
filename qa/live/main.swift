import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let testDefaults = UserDefaults(suiteName:"local.test.Party.\(UUID().uuidString)")!
let art = try Library(folder:URL(fileURLWithPath:"Resources"))
let party = Party(art:art,prefs:testDefaults)
party.run()
// An unrelated click in another app must not dismiss the QA popover.
if let monitor = party.monitor { NSEvent.removeMonitor(monitor); party.monitor = nil }
setbuf(stdout, nil)
art.muted = true
let base = Point(x:275,y:260)
for pet in party.pets { pet.place(base+Point(x:CGFloat(pet.hero.rawValue)*230,y:0)) }
party.sync()
func after(_ t:Double,_ task:@escaping ()->Void) {
    DispatchQueue.main.asyncAfter(deadline:.now()+t,execute:task)
}
let output = CommandLine.arguments[1]
func capture(_ window:NSWindow,_ name:String) {
    print(name,window.isVisible,window.frame,window.contentView!.bounds,window.occlusionState.rawValue,party.pets.map{$0.action ?? -1})
    if !window.isVisible {return}
    let process = Process()
    process.executableURL = URL(fileURLWithPath:"/usr/sbin/screencapture")
    process.arguments = ["-x","-o","-l\(window.windowNumber)","qa/live/\(output)-\(name).png"]
    try! process.run()
}
func testClick(_ p: Companion,_ type:NSEvent.EventType) {
    let w = p.panel
    let event = NSEvent.mouseEvent(with:type,location:Point(x:w.frame.width/2,y:w.frame.height/2),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
    NSApp.postEvent(event,atStart:false)
}
after(0.4) {
    for pet in party.pets { testClick(pet,.leftMouseDown) }
}
after(0.47) {
    for pet in party.pets { testClick(pet,.leftMouseUp) }
}
// Start capturing before the short slash. macOS screen capture samples the
// compositor asynchronously, so two late requests can both see recovery.
after(0.50) { capture(party.pets[0].stage,"kris1") }
after(0.60) {
    capture(party.pets[0].stage,"swing")
    for pet in party.pets.dropFirst() { capture(pet.stage,pet.hero.key+"1") }
}
after(0.90) { capture(party.pets[0].stage,"kris2") }
after(1.22) { capture(party.pets[1].stage,"susie2") }
after(1.86) { capture(party.pets[1].stage,"susie3"); capture(party.pets[2].stage,"ralsei2") }
after(1.95) { capture(party.pets[1].stage,"axe") }
after(2.07) { capture(party.pets[1].stage,"susie4");capture(party.pets[2].stage,"ralsei3"); capture(party.effect,"bolt1") }
after(2.36) { capture(party.effect,"bolt2") }
after(2.63) { capture(party.effect,"bolt3") }
func campButton(_ x: CGFloat = 78) {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
    let event = NSEvent.mouseEvent(with:type,location:Point(x:x,y:30),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:party.chooser.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
    NSApp.postEvent(event,atStart:false)
    }
}
var seated = [Point]()
after(4.0) { testClick(party.pets[1],.rightMouseDown) }
after(4.2) { capture(party.chooser,"menu"); campButton() }
after(4.53) {
    let fire = party.camp!
    seated = party.pets.map(\.feet)
    capture(fire.panel,"camp1")
    for p in party.pets { capture(p.panel,p.hero.key+"-seat") }
}
after(5.42) {
    precondition(seated == party.pets.map(\.feet))
    capture(party.camp!.panel,"camp2")
}
after(5.75) { testClick(party.pets[0],.rightMouseDown) }
after(5.92) { capture(party.chooser,"resume") }
after(6.26) { campButton(168) }
after(6.46) {
    precondition(!party.menu.fireSoundOn && party.camp != nil)
    capture(party.chooser,"quiet")
}
after(6.83) { campButton(168) }
after(7.05) {
    precondition(party.menu.fireSoundOn)
    campButton()
}
after(7.38) {
    precondition(party.camp == nil && party.pets.allSatisfy { $0.panel.isVisible })
    print("PASS live right-click, fire, stationary seating and exit")
    NSApp.terminate(nil)
}
app.run()
