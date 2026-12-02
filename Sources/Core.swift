import Foundation

// Focal Lite core: pure logic, no UI, no network. Everything here is covered by `focal-lite --selftest`.

struct Config: Codable {
    var workMin = 50.0, breakMin = 5.0
    var stageEveryMin = 2.0        // active overtime minutes per blur stage, full blur at 5
    var holdSec = 120.0            // idle below this still counts as working
    var easeAfterSec = 120.0, easeRate = 2.0
    var grantMin = 15.0, maxGrantsPerDay = 2, reasonMinChars = 15, cooldownSec = 20.0
    var pausedUntil = 0.0          // "pause 1 hour" lands here
    var card: CardStyle?           // optional so older configs still decode (a missing key would reset everything)
    var style: CardStyle { (card ?? CardStyle()).clamped() }
    var breakSound: Bool?          // optional (old configs decode); nil = off, chime once when blur first appears
    var soundOn: Bool { breakSound ?? false }
}

/// Load a saved config. Missing keys take the defaults (so a partial or older file still loads), junk falls back to a clean config.
func decodeConfig(_ data: Data) -> Config {
    guard let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let base = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Config())) as? [String: Any],
          let d = try? JSONSerialization.data(withJSONObject: base.merging(saved) { _, s in s }),
          let c = try? JSONDecoder().decode(Config.self, from: d), c.workMin >= 1, c.breakMin >= 1 else { return Config() }
    return c
}
/// What survives a quit: without it a relaunch cleared the blur and reset the daily override cap.
struct Saved: Codable { var day = "", grantsToday = 0, breaksToday = 0, focusTodaySec = 0.0, activeSec = 0.0, overSec = 0.0, grantUntil = 0.0, savedAt = 0.0 }

/// User-set look of the overlay message: color (hex), size (pt), vertical position.
struct CardStyle: Codable, Equatable {
    var hex = "FFFFFF", size = 28.0, pos = "center"
    static let positions = ["top", "center", "bottom"]
    func clamped() -> CardStyle {
        CardStyle(hex: parseHex(hex) == nil ? "FFFFFF" : hex.uppercased().replacingOccurrences(of: "#", with: ""),
                  size: min(72, max(16, size)), pos: CardStyle.positions.contains(pos) ? pos : "center")
    }
}
/// "#RRGGBB" or "RRGGBB" -> 0...1 components, nil if malformed.
func parseHex(_ h: String) -> (r: Double, g: Double, b: Double)? {
    let t = h.trimmingCharacters(in: CharacterSet(charactersIn: "# \n"))
    guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
    return (Double(v >> 16 & 255) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255)
}
func hexString(r: Double, g: Double, b: Double) -> String {
    String(format: "%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
}
/// Bottom edge of the card box (AppKit y grows upward) for a screen of height h.
func cardOriginY(pos: String, screenH h: Double, boxH: Double) -> Double {
    switch pos { case "top": return h * 0.78 - boxH; case "bottom": return h * 0.12; default: return h * 0.5 - boxH / 2 }
}

struct Out { var level = 0.0, stage = 0, workMin = 50.0, breakMin = 5.0, minsLeft = 0.0, paused = false, granted = false, reason = "", chime = false
             var breakLeftSec = 0.0, grantLeftSec = 0.0, focusTodayMin = 0.0, breaksToday = 0, grantsLeft = 0 }

final class Machine {
    var cfg: Config
    var activeSec = 0.0, overSec = 0.0, lastNow = 0.0, focusTodaySec = 0.0
    var day = ""
    var grantUntil = 0.0, grantsToday = 0, stageSince = 0.0, lastGrantAsk = 0.0
    var log: (String) -> Void = { _ in }
    var cycle: (work: Double, brk: Double) = (50, 5)
    var prevStage = 0, breaksToday = 0

    init(cfg: Config) { self.cfg = cfg }

    var stageSec: Double { cfg.stageEveryMin * 60 }

    func lengths() -> (work: Double, brk: Double) { (cfg.workMin, cfg.breakMin) }

    func tick(now: Double, idle: Double, onCall: Bool, today: String) -> Out {
        if today != day { day = today; grantsToday = 0; focusTodaySec = 0; breaksToday = 0 }
        let gap = lastNow == 0 ? 0 : max(now - lastNow, 0)
        let dt = min(gap, 5)
        lastNow = now
        let paused = now < cfg.pausedUntil || onCall
        let away = max(idle, gap)                  // a slept Mac or a stalled app is time away too: input idle resets on wake
        let granted = now < grantUntil
        if away >= cycle.brk * 60 {                // a real break, counted even while paused or on a call
            if activeSec >= 60 { breaksToday += 1 }
            activeSec = 0; overSec = 0; cycle = lengths()
        } else if paused { /* no progress, no blur */ }
        else if idle < cfg.holdSec {
            activeSec += dt; focusTodaySec += dt
            if activeSec > cycle.work * 60 && !granted { overSec += dt }   // an override buys real time: overtime does not pile up behind it
        } else if idle >= cfg.easeAfterSec { overSec = max(0, overSec - dt * cfg.easeRate) }
        var o = Out(); o.workMin = cycle.work; o.breakMin = cycle.brk; o.paused = paused
        o.granted = granted
        o.level = (paused || granted) ? 0 : min(5, overSec / stageSec)
        o.stage = o.level <= 0 ? 0 : min(5, Int(o.level.rounded(.up)))
        o.minsLeft = max(0, cycle.work - activeSec / 60)
        o.breakLeftSec = max(0, cycle.brk * 60 - idle); o.grantLeftSec = max(0, grantUntil - now)
        o.focusTodayMin = focusTodaySec / 60; o.breaksToday = breaksToday; o.grantsLeft = max(0, cfg.maxGrantsPerDay - grantsToday)
        o.chime = cfg.soundOn && prevStage == 0 && o.stage > 0   // once per overtime episode, not per stage
        if !(paused || granted) { prevStage = o.stage }   // override/pause must not end the episode
        if o.stage >= 3 {
            if stageSince == 0 { stageSince = now }
            o.reason = "You worked \(Int(overSec / 60)) min past your \(Int(cycle.work)) min block. Step away for \(Int(cycle.brk)) min."
        } else { stageSince = 0 }
        return o
    }

    /// Settings changed: apply the new lengths now, not after the next break.
    func refreshCycle() { cycle = lengths() }
    /// "Start my break now": jump straight to the break card.
    func startBreak() { activeSec = max(activeSec, cycle.work * 60 + 1); overSec = 5 * stageSec }
    func snapshot(now: Double) -> Saved {
        Saved(day: day, grantsToday: grantsToday, breaksToday: breaksToday, focusTodaySec: focusTodaySec, activeSec: activeSec, overSec: overSec, grantUntil: grantUntil, savedAt: now)
    }
    func restore(_ s: Saved, now: Double, today: String) {
        guard s.day == today, s.savedAt <= now else { return }          // another day, or a clock set backwards: start clean
        day = s.day; grantsToday = s.grantsToday; breaksToday = s.breaksToday; focusTodaySec = s.focusTodaySec; grantUntil = s.grantUntil
        if now - s.savedAt < cycle.brk * 60 { activeSec = s.activeSec; overSec = s.overSec }   // quit for a full break length = a break
        else if s.activeSec >= 60 { breaksToday += 1 }
    }

    /// Menu copy for the daily override cap, e.g. "Overrides: 2 per day, 1 left".
    var overrideCopy: String {
        let cap = cfg.maxGrantsPerDay, left = max(0, cap - grantsToday)
        return cap <= 0 ? "Overrides: off" : left == 0 ? "Overrides: \(cap) per day, none left today" : "Overrides: \(cap) per day, \(left) left"
    }

    /// Override: typed reason, cooldown after the card shows, daily cap. Returns nil on success or the refusal text.
    func grant(reason: String, now: Double) -> String? {
        let r = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        if overSec <= 0 || now < grantUntil { return "Nothing to override right now." }   // was: burned a daily override with no blur up
        if grantsToday >= cfg.maxGrantsPerDay { return "Daily override limit reached (\(cfg.maxGrantsPerDay))." }
        if r.count < cfg.reasonMinChars { return "Give a real reason, at least \(cfg.reasonMinChars) characters." }
        if stageSince > 0 && now - stageSince < cfg.cooldownSec { return "Wait \(Int(cfg.cooldownSec - (now - stageSince))) more seconds." }
        grantsToday += 1; grantUntil = now + cfg.grantMin * 60; overSec = 0; stageSince = 0   // was: blur slammed back at full the second the grant ended
        log("\(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: now)))\t\(Int(cfg.grantMin))min\t\(r)")
        return nil
    }
}

// MARK: start at login (a per-user LaunchAgent, works for the plain binary and a bundle alike)
let agentLabel = "com.focallite.app"
func launchAgentPlist(exe: String) -> String {
    let e = exe.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
    return """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict><key>Label</key><string>\(agentLabel)</string><key>ProgramArguments</key><array><string>\(e)</string></array><key>RunAtLoad</key><true/></dict></plist>

    """
}
/// Writes or removes the agent file in `dir`. Takes effect at next login, never touches launchctl. Source of truth is the file itself.
func setLaunchAtLogin(_ on: Bool, exe: String, dir: URL) {
    let f = dir.appendingPathComponent("\(agentLabel).plist")
    if on { try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try? launchAgentPlist(exe: exe).write(to: f, atomically: true, encoding: .utf8) }
    else { try? FileManager.default.removeItem(at: f) }
}
func launchAtLoginOn(dir: URL) -> Bool { FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(agentLabel).plist").path) }
