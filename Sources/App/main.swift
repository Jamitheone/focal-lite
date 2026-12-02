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
let logURL = supportDir.appendingPathComponent("overrides.log")

func loadCfg() -> Config { (try? JSONDecoder().decode(Config.self, from: Data(contentsOf: cfgURL))) ?? Config() }
func saveCfg(_ c: Config) {
    try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
    try? JSONEncoder().encode(c).write(to: cfgURL)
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
    o = m.tick(now: t + 1, idle: 0, onCall: false, today: "d"); ok(o.granted && o.stage == 0, "grant clears the blur")
    t += 1000; _ = m.grant(reason: "second real reason here ok", now: t)
    ok(m.grant(reason: "third real reason here ok", now: t + 1) != nil, "daily cap of 2 enforced")
    ok(m.overrideCopy == "Overrides: 2 per day, none left today", "copy says none left after the cap")
    let mc = Machine(cfg: Config())
    ok(mc.overrideCopy == "Overrides: 2 per day, 1 left" || mc.overrideCopy == "Overrides: 2 per day, 2 left", "copy fresh day")
    mc.grantsToday = 1; ok(mc.overrideCopy == "Overrides: 2 per day, 1 left", "copy shows 1 left")
    mc.cfg.maxGrantsPerDay = 0; ok(mc.overrideCopy == "Overrides: off", "copy when cap is 0")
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
    let old = try? JSONDecoder().decode(Config.self, from: Data(#"{"adaptive":true,"workMin":45,"breakMin":5,"stageEveryMin":2,"holdSec":120,"easeAfterSec":120,"easeRate":2,"grantMin":15,"maxGrantsPerDay":2,"reasonMinChars":15,"cooldownSec":20,"pausedUntil":0,"wakeTs":0,"license":""}"#.utf8))
    ok(old?.workMin == 45 && old?.style == CardStyle(), "config saved by an older build (extra keys) still loads")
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
let callApps: Set<String> = ["us.zoom.xos", "com.microsoft.teams2", "com.apple.FaceTime", "com.google.Chrome.app.kjgfgldnnfoeklkmfkjfagphfepbbdan"]
func onCall() -> Bool { micInUse() || callApps.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "") }

// MARK: overlay
let blurCurve: [CGFloat] = [0, 0.30, 0.92, 1, 1, 1], tintCurve: [CGFloat] = [0, 0.08, 0.30, 0.45, 0.55, 0.65]
func lerp(_ a: [CGFloat], _ l: CGFloat) -> CGFloat { let i = min(4, Int(l)); return a[i] + (a[i + 1] - a[i]) * (min(5, l) - CGFloat(i)) }

final class Overlay {
    var wins: [NSWindow] = []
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
        }
    }
    func ensure() {
        guard wins.count != NSScreen.screens.count else { return }
        wins.forEach { $0.orderOut(nil) }; wins = []
        for s in NSScreen.screens {
            let w = NSWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver; w.isOpaque = false; w.backgroundColor = .clear; w.ignoresMouseEvents = true
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
            let v = NSVisualEffectView(frame: NSRect(origin: .zero, size: s.frame.size)); v.material = .fullScreenUI; v.blendingMode = .behindWindow; v.state = .active
            let t = NSView(frame: v.frame); t.wantsLayer = true; t.layer?.backgroundColor = NSColor.black.cgColor; t.identifier = NSUserInterfaceItemIdentifier("tint")
            let c = NSTextField(wrappingLabelWithString: ""); c.font = .systemFont(ofSize: 28, weight: .medium); c.textColor = .white; c.alignment = .center
            c.frame = NSRect(x: s.frame.width * 0.2, y: s.frame.height * 0.42, width: s.frame.width * 0.6, height: 120); c.identifier = NSUserInterfaceItemIdentifier("card")
            w.contentView = v; v.addSubview(t); v.addSubview(c); wins.append(w)
        }
        restyle()
    }
    func show(_ o: Out) {
        if o.stage == 0 { wins.forEach { $0.orderOut(nil) }; return }
        ensure()
        for w in wins {
            guard let v = w.contentView else { continue }
            v.alphaValue = lerp(blurCurve, CGFloat(o.level))
            v.subviews.first { $0.identifier?.rawValue == "tint" }?.alphaValue = lerp(tintCurve, CGFloat(o.level))
            (v.subviews.first { $0.identifier?.rawValue == "card" } as? NSTextField)?.stringValue = o.stage >= 3 ? o.reason : ""
            restyle()
            w.orderFrontRegardless()
        }
    }
}

// MARK: app
final class App: NSObject, NSApplicationDelegate {
    var demo = false, item: NSStatusItem!, machine: Machine!, overlay = Overlay(), last = Out(), settings: NSWindow?
    var fields: [String: NSTextField] = [:]

    func applicationDidFinishLaunching(_ n: Notification) {
        var c = loadCfg(); if c.workMin < 1 { c = Config() }
        machine = Machine(cfg: c)
        machine.cycle = machine.lengths()
        machine.log = appendLog; overlay.style = machine.cfg.style
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = focalTemplateIcon(); item.button?.imagePosition = .imageLeading
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        tick()
        if CommandLine.arguments.contains("--smoke") { overlay.ensure(); print("smoke ok: \(last.workMin) min block, \(overlay.wins.count) screens, card \(overlay.style.hex) \(Int(overlay.style.size))pt \(overlay.style.pos)"); exit(0) }
        if CommandLine.arguments.contains("--demo-overlay") {   // QA: hold a stage-3 overlay with the saved card style on screen
            demo = true; overlay.show(Out(level: 3, stage: 3, reason: "You worked 12 min past your 50 min block. Step away for 5 min."))
        }
        if CommandLine.arguments.contains("--settings") { openSettings(); NSApp.activate(ignoringOtherApps: true) }   // QA: show the panel on launch
    }
    func tick() {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        last = machine.tick(now: Date().timeIntervalSince1970, idle: idleSeconds(), onCall: onCall(), today: f.string(from: Date()))
        if !demo { overlay.show(last) }
        if last.chime { NSSound(named: "Glass")?.play() }
        item.button?.title = last.paused ? "Focal paused" : last.stage > 0 ? "Break now" : "Focal \(Int(last.minsLeft))m"
        if Int(Date().timeIntervalSince1970) % 30 == 0 { saveCfg(machine.cfg) }
        buildMenu()
    }
    func buildMenu() {
        let m = NSMenu()
        m.addItem(withTitle: last.paused ? "Paused" : "Block \(Int(last.workMin)) min, break \(Int(last.breakMin)) min, \(Int(last.minsLeft)) min left", action: nil, keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(withTitle: "Pause 1 hour", action: #selector(pause), keyEquivalent: "").target = self
        if last.paused { m.addItem(withTitle: "Resume", action: #selector(resume), keyEquivalent: "").target = self }
        m.addItem(withTitle: "Override with a reason…", action: #selector(override), keyEquivalent: "").target = self
        m.addItem(withTitle: machine.overrideCopy, action: nil, keyEquivalent: "")
        m.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        m.addItem(.separator()); m.addItem(withTitle: "Quit Focal Lite", action: #selector(quit), keyEquivalent: "q").target = self
        item.menu = m
    }
    @objc func pause() { machine.cfg.pausedUntil = Date().timeIntervalSince1970 + 3600; saveCfg(machine.cfg) }
    @objc func resume() { machine.cfg.pausedUntil = 0; saveCfg(machine.cfg) }
    @objc func quit() { saveCfg(machine.cfg); NSApp.terminate(nil) }
    func prompt(_ title: String, _ info: String) -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert(); a.messageText = title; a.informativeText = info; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        let t = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24)); a.accessoryView = t
        return a.runModal() == .alertFirstButtonReturn ? t.stringValue : nil
    }
    @objc func override() {
        guard let r = prompt("Override", "Why do you need 15 more minutes? This is logged on this Mac only.") else { return }
        if let err = machine.grant(reason: r, now: Date().timeIntervalSince1970) { let a = NSAlert(); a.messageText = err; a.runModal() }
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
        func d(_ k: String) -> Double? { Double(fields[k]?.stringValue ?? "") }
        if let v = d("workMin"), v >= 1 { machine.cfg.workMin = v }
        if let v = d("breakMin"), v >= 1 { machine.cfg.breakMin = v }
        if let v = d("stageEveryMin"), v >= 0.5 { machine.cfg.stageEveryMin = v }
        if let v = d("maxGrantsPerDay"), v >= 0 { machine.cfg.maxGrantsPerDay = Int(v) }
        if last.stage == 0 { machine.cycle = machine.lengths() }   // new lengths apply now unless a break is already due
        machine.cfg.breakSound = soundBox.state == .on
        setLaunchAtLogin(loginBox.state == .on, exe: Bundle.main.executablePath ?? CommandLine.arguments[0], dir: agentDir)
        machine.cfg.card = draftStyle(); overlay.style = machine.cfg.style; overlay.restyle()
        saveCfg(machine.cfg); settings?.close()
    }
}
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let delegate = App(); app.delegate = delegate; app.run()
