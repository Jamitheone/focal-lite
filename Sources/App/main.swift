import AppKit
import CoreAudio

// Focal Lite: menu bar forced-break app. Local only, nothing leaves the Mac.
// FOCAL_LITE_DIR lets tests run against a scratch folder instead of the real user config
let supportDir = ProcessInfo.processInfo.environment["FOCAL_LITE_DIR"].map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Focal Lite")
let cfgURL = supportDir.appendingPathComponent("config.json")
// FOCAL_LITE_AGENT_DIR keeps tests from writing the real ~/Library/LaunchAgents
let agentDir = ProcessInfo.processInfo.environment["FOCAL_LITE_AGENT_DIR"].map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
let stateURL = supportDir.appendingPathComponent("state.json")
let logURL = supportDir.appendingPathComponent("overrides.log")

func loadCfg() -> Config { (try? Data(contentsOf: cfgURL)).map(decodeConfig) ?? Config() }
func saveCfg(_ c: Config) {
    try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
    try? JSONEncoder().encode(c).write(to: cfgURL, options: .atomic)
}
func loadState() -> Saved? { (try? Data(contentsOf: stateURL)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } }
func saveState(_ s: Saved) {
    try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
    try? JSONEncoder().encode(s).write(to: stateURL, options: .atomic)
}
func appendLog(_ s: String) {
    try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
    if let h = try? FileHandle(forWritingTo: logURL) { h.seekToEndOfFile(); h.write((s + "\n").data(using: .utf8)!); h.closeFile() }
    else { try? (s + "\n").write(to: logURL, atomically: true, encoding: .utf8) }
}

// MARK: selftest (pure, no UI)
func selftest() -> Int32 {
    var fails = 0
    func ok(_ c: Bool, _ m: String) { if !c { fails += 1; print("FAIL \(m)") } }
    var c = Config(); c.workMin = 50; c.breakMin = 5; c.stageEveryMin = 2
    let m = Machine(cfg: c); m.cycle = (50, 5)
    var t = 1000.0; var o = Out()
    func run(_ s: Int, idle: Double = 0, call: Bool = false) { for _ in 0..<s { t += 1; o = m.tick(now: t, idle: idle, onCall: call, today: "d") } }
    run(49 * 60); ok(o.stage == 0, "49 min active: no blur")
    run(3 * 60); ok(o.stage >= 1, "3 min overtime: blur starts")
    run(8 * 60); ok(o.stage == 5 && !o.reason.isEmpty, "overrun reaches stage 5 with a plain reason")
    run(120, idle: 130); ok(o.level < 5, "idle past easeAfter eases the blur")
    let hold = m.overSec; run(30, idle: 10, call: true); ok(o.paused && o.stage == 0 && m.overSec == hold, "a call pauses and blurs nothing")
    run(10, idle: 400); ok(m.overSec == 0 && o.stage == 0, "idle for the full break clears it")
    run(60 * 60); ok(o.stage >= 1, "stage returns after another overrun")
    ok(m.grant(reason: "short", now: t) != nil, "short reason refused")
    m.stageSince = t - 5   // card showed 5 s ago
    ok(m.grant(reason: "client call starts in five minutes", now: t) != nil, "cooldown holds right after the card shows")
    t += 25
    var logged = ""; m.log = { logged = $0 }
    ok(m.grant(reason: "client call starts in five minutes", now: t) == nil && logged.contains("client call"), "override works and is logged")
    o = m.tick(now: t + 1, idle: 0, onCall: false, today: "d"); ok(o.granted && o.stage == 0 && o.grantLeftSec > 800, "grant clears the blur")
    ok(m.grant(reason: "another real reason right now", now: t + 2) != nil && m.grantsToday == 1, "no second override while one is running")
    t += 1; run(14 * 60); ok(o.granted && m.overSec == 0, "overtime does not pile up behind an override")
    run(3 * 60); ok(!o.granted && o.stage >= 1 && o.stage <= 2, "after the override the blur ramps again, it does not slam back at full")
    run(10 * 60); ok(m.grant(reason: "second real reason here ok", now: t) == nil, "second override ok")
    run(16 * 60 + 10 * 60)
    ok(m.grant(reason: "third real reason here ok", now: t) == "Daily override limit reached (2).", "daily cap of 2 enforced")
    ok(m.overrideCopy == "Overrides: 2 per day, none left today", "copy says none left after the cap")
    let mc = Machine(cfg: Config())
    ok(mc.overrideCopy == "Overrides: 2 per day, 1 left" || mc.overrideCopy == "Overrides: 2 per day, 2 left", "copy fresh day")
    mc.grantsToday = 1; ok(mc.overrideCopy == "Overrides: 2 per day, 1 left", "copy shows 1 left")
    mc.cfg.maxGrantsPerDay = 0; ok(mc.overrideCopy == "Overrides: off", "copy when cap is 0")
    // nothing to override when nothing is blurred
    let calm = Machine(cfg: c); calm.cycle = (50, 5)
    ok(calm.grant(reason: "a perfectly long reason here", now: 5) == "Nothing to override right now." && calm.grantsToday == 0, "an override with no blur up is refused and costs nothing")
    // sleep or a stalled app: a wall-clock gap is a break even though input idle reads 0 on wake
    let sl = Machine(cfg: c); sl.cycle = (50, 5); var st = 5000.0
    for _ in 0..<(55 * 60) { st += 1; _ = sl.tick(now: st, idle: 0, onCall: false, today: "d") }
    ok(sl.overSec > 0, "setup: overtime before sleep")
    st += 3600; let woke = sl.tick(now: st, idle: 0, onCall: false, today: "d")
    ok(woke.stage == 0 && sl.overSec == 0 && sl.activeSec <= 5 && woke.breaksToday == 1, "an hour asleep counts as the break")
    // a real break is counted even while paused
    let pz = Machine(cfg: c); pz.cycle = (50, 5); var pt = 9000.0
    for _ in 0..<(52 * 60) { pt += 1; _ = pz.tick(now: pt, idle: 0, onCall: false, today: "d") }
    pt += 1; _ = pz.tick(now: pt, idle: 400, onCall: true, today: "d")
    ok(pz.overSec == 0 && pz.activeSec == 0, "a break taken during a call still clears the block")
    // start my break now
    let sb = Machine(cfg: c); sb.cycle = (50, 5); sb.startBreak()
    let sbo = sb.tick(now: 50, idle: 0, onCall: false, today: "d")
    ok(sbo.stage == 5 && !sbo.reason.isEmpty && sbo.breakLeftSec == 300, "start break now shows the card with the full countdown")
    ok(sb.tick(now: 51, idle: 120, onCall: false, today: "d").breakLeftSec == 180, "break countdown follows idle time")
    // state survives a relaunch: no free reset of the blur or the daily cap
    let s1 = Machine(cfg: c); s1.cycle = (50, 5); s1.day = "d"; s1.activeSec = 3100; s1.overSec = 400; s1.grantsToday = 2; s1.focusTodaySec = 9000
    let snap = s1.snapshot(now: 1000)
    let s2 = Machine(cfg: c); s2.cycle = (50, 5); s2.restore(snap, now: 1030, today: "d")
    ok(s2.overSec == 400 && s2.grantsToday == 2 && s2.focusTodaySec == 9000, "quit and relaunch keeps the blur and the override cap")
    let s3 = Machine(cfg: c); s3.cycle = (50, 5); s3.restore(snap, now: 1000 + 600, today: "d")
    ok(s3.overSec == 0 && s3.grantsToday == 2 && s3.breaksToday == 1, "quit for a full break length counts as the break, cap still holds")
    let s4 = Machine(cfg: c); s4.restore(snap, now: 90_000, today: "e"); ok(s4.grantsToday == 0 && s4.overSec == 0, "a new day starts clean")
    // config from an older build: missing keys take defaults, junk falls back to a clean config
    let dc = decodeConfig(Data(#"{"workMin":45,"breakMin":6,"stageEveryMin":2,"holdSec":120}"#.utf8))
    ok(dc.workMin == 45 && dc.breakMin == 6 && dc.maxGrantsPerDay == 2, "partial config keeps its settings and fills the rest")
    ok(decodeConfig(Data("garbage".utf8)).workMin == 50 && decodeConfig(Data(#"{"workMin":0}"#.utf8)).workMin == 50, "corrupt config falls back to defaults")
    // settings apply now, not after the next break
    var rc = Config(); rc.workMin = 50; let rm = Machine(cfg: rc); rm.cycle = rm.lengths()
    rm.cfg.workMin = 25; rm.refreshCycle(); ok(rm.cycle.work == 25, "a new block length applies at once")
    // start at login
    let ad = FileManager.default.temporaryDirectory.appendingPathComponent("fl-agent-\(getpid())"); defer { try? FileManager.default.removeItem(at: ad) }
    ok(!launchAtLoginOn(dir: ad), "login item off by default")
    setLaunchAtLogin(true, exe: "/Apps/Focal & Co/focal-lite", dir: ad)
    let pl = (try? String(contentsOf: ad.appendingPathComponent("\(agentLabel).plist"), encoding: .utf8)) ?? ""
    ok(launchAtLoginOn(dir: ad) && pl.contains("<string>/Apps/Focal &amp; Co/focal-lite</string>") && pl.contains("<key>RunAtLoad</key><true/>"), "login item written with escaped path")
    ok((try? PropertyListSerialization.propertyList(from: Data(pl.utf8), format: nil)) != nil, "login item plist parses")
    setLaunchAtLogin(false, exe: "x", dir: ad); ok(!launchAtLoginOn(dir: ad), "login item removed")
    // card style
    ok(parseHex("#FF8000")?.g == 128.0 / 255 && parseHex("zzzzzz") == nil && parseHex("FFF") == nil, "hex parses, junk rejected")
    ok(hexString(r: 1, g: 0.5, b: 0) == "FF8000", "hex round trips")
    ok(CardStyle(hex: "nope", size: 500, pos: "left").clamped() == CardStyle(hex: "FFFFFF", size: 72, pos: "center"), "bad style falls back and clamps")
    ok(CardStyle(hex: "#ff0000", size: 2, pos: "top").clamped().size == 16, "size floor is 16")
    ok(cardOriginY(pos: "top", screenH: 1000, boxH: 100) > cardOriginY(pos: "center", screenH: 1000, boxH: 100) && cardOriginY(pos: "center", screenH: 1000, boxH: 100) > cardOriginY(pos: "bottom", screenH: 1000, boxH: 100), "top above center above bottom")
    let old = try? JSONDecoder().decode(Config.self, from: Data(#"{"workMin":45,"breakMin":5,"stageEveryMin":2,"holdSec":120,"easeAfterSec":120,"easeRate":2,"grantMin":15,"maxGrantsPerDay":2,"reasonMinChars":15,"cooldownSec":20,"pausedUntil":0,"someFutureKey":1}"#.utf8))
    ok(old?.workMin == 45 && old?.style == CardStyle(), "config with unknown keys still loads")
    var cs = Config(); cs.card = CardStyle(hex: "00FF00", size: 40, pos: "bottom")
    ok((try? JSONDecoder().decode(Config.self, from: JSONEncoder().encode(cs)))?.style.size == 40, "card style survives save and load")
    // break chime: off by default, once per overtime episode when on, old configs still load
    func chimes(_ on: Bool?) -> Int {
        var c = Config(); c.workMin = 1; c.stageEveryMin = 1; c.breakSound = on
        let m = Machine(cfg: c); m.cycle = (1, 5); var n = 0, t = 0.0
        for _ in 0..<(6 * 60) { t += 1; if m.tick(now: t, idle: 0, onCall: false, today: "d").chime { n += 1 } }
        for _ in 0..<2 { _ = m.tick(now: t + 400, idle: 400, onCall: false, today: "d"); t += 1 }   // a real break resets it
        for _ in 0..<(4 * 60) { t += 1; if m.tick(now: t + 500, idle: 0, onCall: false, today: "d").chime { n += 1 } }
        return n
    }
    ok(chimes(nil) == 0 && chimes(false) == 0, "no chime unless enabled")
    ok(chimes(true) == 2, "one chime per overtime episode, not per blur stage")
    // override then expiry inside one overtime episode must not chime again
    do {
        var c = Config(); c.workMin = 1; c.stageEveryMin = 1; c.breakSound = true
        let m = Machine(cfg: c); m.cycle = (1, 5); var n = 0, t = 0.0
        for _ in 0..<(3 * 60) { t += 1; if m.tick(now: t, idle: 0, onCall: false, today: "d").chime { n += 1 } }
        m.grantUntil = t + 30
        for _ in 0..<60 { t += 1; if m.tick(now: t, idle: 0, onCall: false, today: "d").chime { n += 1 } }
        ok(n == 1, "no second chime after an override expires mid-episode")
        m.cfg.pausedUntil = t + 30
        for _ in 0..<60 { t += 1; if m.tick(now: t, idle: 0, onCall: false, today: "d").chime { n += 1 } }
        ok(n == 1, "no second chime after a pause ends mid-episode")
    }
    ok(old?.soundOn == false, "old config decodes with sound off")
    print(fails == 0 ? "focal-lite tests ok" : "focal-lite FAILED \(fails)")
    return fails == 0 ? 0 : 1
}
if CommandLine.arguments.contains("--selftest") { exit(selftest()) }

// MARK: system signals
func idleSeconds() -> Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }
func micInUse() -> Bool {
    var dev = AudioDeviceID(0); var sz = UInt32(MemoryLayout<AudioDeviceID>.size)
    var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &sz, &dev) == 0 else { return false }
    var run: UInt32 = 0; sz = 4
    a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    return AudioObjectGetPropertyData(dev, &a, 0, nil, &sz, &run) == 0 && run != 0
}
func clock(_ sec: Double) -> String { String(format: "%d:%02d", Int(sec) / 60, Int(sec) % 60) }
func num(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }
let dayFmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f }()
let callApps: Set<String> = ["us.zoom.xos", "com.microsoft.teams2", "com.apple.FaceTime", "com.google.Chrome.app.kjgfgldnnfoeklkmfkjfagphfepbbdan"]
func onCall() -> Bool { micInUse() || callApps.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "") }

// MARK: overlay
let blurCurve: [CGFloat] = [0, 0.30, 0.92, 1, 1, 1], tintCurve: [CGFloat] = [0, 0.08, 0.30, 0.45, 0.55, 0.65]
func lerp(_ a: [CGFloat], _ l: CGFloat) -> CGFloat { let i = min(4, max(0, Int(l))); return a[i] + (a[i + 1] - a[i]) * (min(5, max(0, l)) - CGFloat(i)) }

final class Overlay {
    var wins: [NSWindow] = []
    var frames: [NSRect] = []
    var style = CardStyle()
    func nsColor(_ hex: String) -> NSColor { let c = parseHex(hex) ?? (1, 1, 1); return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1) }
    func restyle() {
        for w in wins {
            guard let v = w.contentView, let c = v.subviews.first(where: { $0.identifier?.rawValue == "card" }) as? NSTextField else { continue }
            let h = v.frame.height
            c.font = .systemFont(ofSize: CGFloat(style.size), weight: .medium); c.textColor = nsColor(style.hex)
            // box hugs the text so "center" is truly centered (a top-aligned label in a tall box sat above center)
            let tw = v.frame.width * 0.6, th = c.stringValue.isEmpty ? 0 : c.attributedStringValue.boundingRect(with: NSSize(width: tw, height: 4000), options: [.usesLineFragmentOrigin]).height
            let boxH = max(Double(style.size) * 1.5, Double(th.rounded(.up)) + 4)
            c.frame = NSRect(x: v.frame.width * 0.2, y: CGFloat(cardOriginY(pos: style.pos, screenH: Double(h), boxH: boxH)), width: v.frame.width * 0.6, height: CGFloat(boxH))
            if let n = v.subviews.first(where: { $0.identifier?.rawValue == "count" }) as? NSTextField {     // break countdown sits just under the message
                let ch = CGFloat(style.size) * 2.2
                n.font = .monospacedDigitSystemFont(ofSize: CGFloat(style.size) * 1.8, weight: .light); n.textColor = nsColor(style.hex)
                n.frame = NSRect(x: 0, y: max(8, c.frame.minY - ch - 8), width: v.frame.width, height: ch)
            }
        }
    }
    func ensure() {
        let now = NSScreen.screens.map { $0.frame }
        guard now != frames else { return }          // was: only the screen COUNT, so a resolution or arrangement change left a stale overlay
        frames = now
        wins.forEach { $0.orderOut(nil) }; wins = []
        for s in NSScreen.screens {
            let w = NSWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.setFrame(s.frame, display: false)
            w.level = .screenSaver; w.isOpaque = false; w.backgroundColor = .clear; w.ignoresMouseEvents = true; w.isReleasedWhenClosed = false
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            let v = NSVisualEffectView(frame: NSRect(origin: .zero, size: s.frame.size)); v.material = .fullScreenUI; v.blendingMode = .behindWindow; v.state = .active
            let t = NSView(frame: v.frame); t.wantsLayer = true; t.layer?.backgroundColor = NSColor.black.cgColor; t.identifier = NSUserInterfaceItemIdentifier("tint")
            let c = NSTextField(wrappingLabelWithString: ""); c.font = .systemFont(ofSize: 28, weight: .medium); c.textColor = .white; c.alignment = .center
            c.frame = NSRect(x: s.frame.width * 0.2, y: s.frame.height * 0.42, width: s.frame.width * 0.6, height: 120); c.identifier = NSUserInterfaceItemIdentifier("card")
            let n = NSTextField(labelWithString: ""); n.alignment = .center; n.identifier = NSUserInterfaceItemIdentifier("count")
            w.contentView = v; v.addSubview(t); v.addSubview(c); v.addSubview(n); wins.append(w)
        }
        restyle()
    }
    func show(_ o: Out) {
        if o.stage == 0 { wins.forEach { $0.orderOut(nil) }; return }
        ensure()
        for w in wins {
            guard let v = w.contentView as? NSVisualEffectView else { continue }
            let solid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency   // Reduce Transparency turns the blur off, so dim instead
            let blur = lerp(blurCurve, CGFloat(o.level)), tint = lerp(tintCurve, CGFloat(o.level))
            v.alphaValue = solid ? 1 : blur; v.state = solid ? .inactive : .active
            v.subviews.first { $0.identifier?.rawValue == "tint" }?.alphaValue = solid ? max(tint, blur * 0.9) : tint
            (v.subviews.first { $0.identifier?.rawValue == "card" } as? NSTextField)?.stringValue = o.stage >= 3 ? o.reason : ""
            (v.subviews.first { $0.identifier?.rawValue == "count" } as? NSTextField)?.stringValue = o.stage >= 3 && o.breakLeftSec > 0 ? clock(o.breakLeftSec) : ""
            restyle()
            w.orderFrontRegardless()
        }
    }
}

// MARK: app
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var demo = false, item: NSStatusItem!, machine: Machine!, overlay = Overlay(), last = Out(), settings: NSWindow?, lastSave = 0.0
    var fields: [String: NSTextField] = [:]
    var now: Double { Date().timeIntervalSince1970 }

    func applicationDidFinishLaunching(_ n: Notification) {
        machine = Machine(cfg: loadCfg())
        machine.cycle = machine.lengths()
        if let s = loadState() { machine.restore(s, now: now, today: dayFmt.string(from: Date())) }
        machine.log = appendLog; overlay.style = machine.cfg.style
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = focalTemplateIcon(); item.button?.imagePosition = .imageLeading
        let menu = NSMenu(); menu.delegate = self; item.menu = menu     // built when opened. Was rebuilt every second, which fought an open menu
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            guard let s = self, !s.demo else { return }; s.overlay.frames = []; s.overlay.show(s.last) }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        tick()
        if CommandLine.arguments.contains("--smoke") { overlay.ensure(); menuNeedsUpdate(menu); print("smoke ok: \(last.workMin) min block, \(overlay.wins.count) screens, card \(overlay.style.hex) \(Int(overlay.style.size))pt \(overlay.style.pos)"); exit(0) }
        if CommandLine.arguments.contains("--demo-overlay") {   // QA: hold a stage-3 overlay with the saved card style on screen
            demo = true; overlay.show(Out(level: 3, stage: 3, reason: "You worked 12 min past your 50 min block. Step away for 5 min."))
        }
        if CommandLine.arguments.contains("--settings") { openSettings(); NSApp.activate(ignoringOtherApps: true) }   // QA: show the panel on launch
    }
    func applicationWillTerminate(_ n: Notification) { persist() }
    func persist() { saveCfg(machine.cfg); saveState(machine.snapshot(now: now)); lastSave = now }
    func tick() {
        last = machine.tick(now: now, idle: idleSeconds(), onCall: onCall(), today: dayFmt.string(from: Date()))
        if !demo { overlay.show(last) }
        if last.chime { NSSound(named: "Glass")?.play() }
        item.button?.title = last.paused ? "Focal paused" : last.granted ? "Override \(clock(last.grantLeftSec))" : last.stage >= 3 ? "Break \(clock(last.breakLeftSec))" : last.stage > 0 ? "Wrap up" : "Focal \(Int(last.minsLeft.rounded(.up)))m"
        if now - lastSave >= 30 { persist() }      // was: only when the wall clock landed on a multiple of 30, which a drifting timer can skip
    }
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        func add(_ t: String, _ a: Selector?, _ k: String = "") { let i = m.addItem(withTitle: t, action: a, keyEquivalent: k); if a != nil { i.target = self } }
        add(last.paused ? "Paused" : "Block \(num(last.workMin)) min, break \(num(last.breakMin)) min, \(Int(last.minsLeft.rounded(.up))) min left", nil)
        add("Today: \(Int(last.focusTodayMin) / 60)h \(Int(last.focusTodayMin) % 60)m focus, \(last.breaksToday) break\(last.breaksToday == 1 ? "" : "s")", nil)
        m.addItem(.separator())
        if now < machine.cfg.pausedUntil { add("Resume", #selector(resume)) } else { add("Pause 1 hour", #selector(pause)) }
        if last.stage < 3 && !last.paused && !last.granted { add("Start my break now", #selector(breakNow)) }
        if last.stage > 0 { add("Override with a reason…", #selector(override)) }
        add(machine.overrideCopy, nil)
        add("Settings…", #selector(openSettings), ",")
        m.addItem(.separator()); add("Quit Focal Lite", #selector(quit), "q")
    }
    @objc func pause() { machine.cfg.pausedUntil = now + 3600; persist() }
    @objc func resume() { machine.cfg.pausedUntil = 0; persist() }
    @objc func breakNow() { machine.startBreak(); tick() }
    @objc func quit() { NSApp.terminate(nil) }
    func alert(_ t: String) { NSApp.activate(ignoringOtherApps: true); let a = NSAlert(); a.messageText = t; a.runModal() }
    func prompt(_ title: String, _ info: String) -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert(); a.messageText = title; a.informativeText = info; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        let t = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24)); a.accessoryView = t; a.window.initialFirstResponder = t
        return a.runModal() == .alertFirstButtonReturn ? t.stringValue : nil
    }
    @objc func override() {
        guard let r = prompt("Override", "Why do you need \(num(machine.cfg.grantMin)) more minutes? This is logged on this Mac only.") else { return }
        if let err = machine.grant(reason: r, now: now) { alert(err) } else { persist(); tick() }
    }
    // MARK: settings panel
    var soundBox: NSButton!, loginBox: NSButton!
    var colorWell: NSColorWell!, sizeSlider: NSSlider!, sizeValue: NSTextField!, posControl: NSSegmentedControl!, preview: NSTextField!
    func section(_ title: String) -> NSTextField {
        let l = NSTextField(labelWithString: title.uppercased()); l.font = .systemFont(ofSize: 11, weight: .semibold); l.textColor = .secondaryLabelColor; return l
    }
    func row(_ label: String, _ control: NSView) -> NSStackView {
        let l = NSTextField(labelWithString: label); l.font = .systemFont(ofSize: 13); l.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let r = NSStackView(views: [l, control]); r.orientation = .horizontal; r.alignment = .centerY; r.spacing = 12; return r
    }
    func draftStyle() -> CardStyle {
        let c = (colorWell.color.usingColorSpace(.sRGB)) ?? .white
        return CardStyle(hex: hexString(r: Double(c.redComponent), g: Double(c.greenComponent), b: Double(c.blueComponent)),
                         size: sizeSlider.doubleValue.rounded(), pos: CardStyle.positions[max(0, posControl.selectedSegment)]).clamped()
    }
    @objc func styleChanged() {
        let st = draftStyle(); sizeValue.stringValue = "\(Int(st.size)) pt"
        preview.font = .systemFont(ofSize: CGFloat(min(st.size, 22)), weight: .medium); preview.textColor = overlay.nsColor(st.hex)
        preview.alignment = .center
    }
    @objc func resetStyle() {
        let d = CardStyle(); colorWell.color = overlay.nsColor(d.hex); sizeSlider.doubleValue = d.size; posControl.selectedSegment = 1; styleChanged()
    }
    @objc func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 560), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "Focal Lite"; w.titlebarAppearsTransparent = true; w.isReleasedWhenClosed = false; w.isMovableByWindowBackground = true
        let bg = NSVisualEffectView(); bg.material = .sidebar; bg.blendingMode = .behindWindow; bg.state = .active; w.contentView = bg

        let rows: [(String, String, Double)] = [("Block length (min)", "workMin", machine.cfg.workMin), ("Break length (min)", "breakMin", machine.cfg.breakMin),
            ("Minutes per blur stage", "stageEveryMin", machine.cfg.stageEveryMin), ("Overrides per day", "maxGrantsPerDay", Double(machine.cfg.maxGrantsPerDay))]
        fields = [:]
        var cycle: [NSView] = [section("Cycle")]
        for r in rows {
            let t = NSTextField(string: r.2 == r.2.rounded() ? "\(Int(r.2))" : "\(r.2)"); t.alignment = .right; t.widthAnchor.constraint(equalToConstant: 80).isActive = true
            fields[r.1] = t; cycle.append(row(r.0, t))
        }
        soundBox = NSButton(checkboxWithTitle: "Play a soft chime when a break is due", target: nil, action: nil)
        soundBox.state = machine.cfg.soundOn ? .on : .off
        cycle.append(soundBox)
        loginBox = NSButton(checkboxWithTitle: "Start Focal Lite when this Mac starts", target: nil, action: nil)
        loginBox.state = launchAtLoginOn(dir: agentDir) ? .on : .off
        cycle.append(loginBox)

        let st = machine.cfg.style
        colorWell = NSColorWell(); colorWell.color = overlay.nsColor(st.hex); colorWell.target = self; colorWell.action = #selector(styleChanged)
        colorWell.widthAnchor.constraint(equalToConstant: 56).isActive = true; colorWell.heightAnchor.constraint(equalToConstant: 26).isActive = true
        sizeSlider = NSSlider(value: st.size, minValue: 16, maxValue: 72, target: self, action: #selector(styleChanged)); sizeSlider.widthAnchor.constraint(equalToConstant: 150).isActive = true
        sizeValue = NSTextField(labelWithString: ""); sizeValue.textColor = .secondaryLabelColor; sizeValue.widthAnchor.constraint(equalToConstant: 48).isActive = true
        let sz = NSStackView(views: [sizeSlider, sizeValue]); sz.spacing = 8
        posControl = NSSegmentedControl(labels: ["Top", "Center", "Bottom"], trackingMode: .selectOne, target: self, action: #selector(styleChanged))
        posControl.selectedSegment = CardStyle.positions.firstIndex(of: st.pos) ?? 1
        preview = NSTextField(wrappingLabelWithString: "You worked 12 min past your 50 min block. Step away for 5 min.")
        let pv = NSView(); pv.wantsLayer = true; pv.layer?.backgroundColor = NSColor(white: 0.06, alpha: 0.94).cgColor; pv.layer?.cornerRadius = 12
        pv.translatesAutoresizingMaskIntoConstraints = false; pv.heightAnchor.constraint(equalToConstant: 120).isActive = true
        preview.translatesAutoresizingMaskIntoConstraints = false; pv.addSubview(preview)
        NSLayoutConstraint.activate([preview.leadingAnchor.constraint(equalTo: pv.leadingAnchor, constant: 24), preview.trailingAnchor.constraint(equalTo: pv.trailingAnchor, constant: -24), preview.centerYAnchor.constraint(equalTo: pv.centerYAnchor)])
        let reset = NSButton(title: "Reset text style", target: self, action: #selector(resetStyle)); reset.bezelStyle = .inline
        let look: [NSView] = [section("Break message"), row("Text color", colorWell), row("Text size", sz), row("Position", posControl), pv, reset]

        let save = NSButton(title: "Save", target: self, action: #selector(saveSettings)); save.keyEquivalent = "\r"; save.bezelStyle = .rounded
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(closeSettings)); cancel.bezelStyle = .rounded
        let spacer = NSView(); spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bar = NSStackView(views: [spacer, cancel, save]); bar.spacing = 10   // right-aligned like a system dialog

        let cycleStack = NSStackView(views: cycle), lookStack = NSStackView(views: look)
        for sv in [cycleStack, lookStack] { sv.orientation = .vertical; sv.alignment = .leading; sv.spacing = 12 }
        let head = NSTextField(labelWithString: "Settings"); head.font = .systemFont(ofSize: 22, weight: .semibold)
        let root = NSStackView(views: [head, cycleStack, lookStack, bar]); root.orientation = .vertical; root.alignment = .leading; root.spacing = 24
        root.translatesAutoresizingMaskIntoConstraints = false; bg.addSubview(root)
        NSLayoutConstraint.activate([root.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 28), root.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -28),
                                     root.topAnchor.constraint(equalTo: bg.topAnchor, constant: 48), root.bottomAnchor.constraint(equalTo: bg.bottomAnchor, constant: -24), pv.widthAnchor.constraint(equalTo: root.widthAnchor), bar.widthAnchor.constraint(equalTo: root.widthAnchor)])
        bar.setHuggingPriority(.defaultLow, for: .horizontal)
        styleChanged(); bg.layoutSubtreeIfNeeded()
        w.setContentSize(NSSize(width: 460, height: root.fittingSize.height + 48 + 24))   // fit the content so Save/Cancel are never clipped
        w.center(); w.makeKeyAndOrderFront(nil); w.makeFirstResponder(nil); settings = w
    }
    @objc func closeSettings() { settings?.close() }
    @objc func saveSettings() {
        func d(_ k: String) -> Double? { Double((fields[k]?.stringValue ?? "").trimmingCharacters(in: .whitespaces)) }
        if let v = d("workMin") { machine.cfg.workMin = min(240, max(5, v)) }          // was: any number, a 100000 min block switched the app off
        if let v = d("breakMin") { machine.cfg.breakMin = min(60, max(1, v)) }
        if let v = d("stageEveryMin") { machine.cfg.stageEveryMin = min(10, max(0.5, v)) }
        if let v = d("maxGrantsPerDay") { machine.cfg.maxGrantsPerDay = min(10, max(0, Int(v))) }
        machine.cfg.breakSound = soundBox.state == .on
        setLaunchAtLogin(loginBox.state == .on, exe: Bundle.main.executablePath ?? CommandLine.arguments[0], dir: agentDir)
        machine.cfg.card = draftStyle(); overlay.style = machine.cfg.style; overlay.restyle()
        machine.refreshCycle()      // was: a new block length did nothing until the next break
        persist(); settings?.close(); tick()
    }
}
let app = NSApplication.shared; app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
let delegate = App(); app.delegate = delegate; app.run()
