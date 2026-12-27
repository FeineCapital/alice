import AppKit
import AVFoundation
import ServiceManagement
import Speech

private final class Flipped: Slab { override var isFlipped: Bool { true } }

/// Every setting in one window, on one grid. Nothing here runs while the window is closed.
@MainActor
final class Dashboard: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private unowned let c: Controller
    private var window: NSWindow?
    private var timer: Timer?, outside: Any?
    private let status = NSTextField(labelWithString: ""), spend = NSTextField(labelWithString: ""), chrome = NSTextField(labelWithString: ""), rights = NSTextField(labelWithString: "")
    private let mark = Mark(), mic = Toggle(), wake = Toggle(), login = Toggle(), auto = Toggle(), city = NSTextField()
    private let models = Segments(Brain.models.map(\.0), each: 80)
    private var hotkey: Chip!, chromeOn: Chip!, allow: Chip!, update: Chip!
    private var missing = "", notice = "", noticeUntil = Date.distantPast
    private static let access = [("Microphone", "Microphone"), ("Speech", "SpeechRecognition"), ("Accessibility", "Accessibility"), ("Screen", "ScreenCapture"), ("iMessage", "AllFiles")]
    // The grid: every row is 44 high, every control ends on the same line.
    private static let W: CGFloat = 460, margin: CGFloat = 20, pad: CGFloat = 16, H: CGFloat = 44

    init(_ c: Controller) { self.c = c; super.init() }

    func show() {
        if window == nil { build() }
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
        window?.makeFirstResponder(nil)
        Task { _ = await c.tools.pages.ready(); refresh() }
        // Only sees clicks that land in other apps, so Alice's own questions and buttons don't close it.
        if outside == nil { outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.window?.close() } } }
    }
    func windowWillClose(_ n: Notification) {
        timer?.invalidate(); timer = nil
        if let o = outside { NSEvent.removeMonitor(o); outside = nil }
        if city.currentEditor() != nil { saveCity() }     // keep a city that was typed but not entered
    }

    /// Also used by the tests to draw the window.
    @discardableResult
    func build() -> NSView {
        let v = Flipped(); v.kind = .paper
        let left = Self.margin + Self.pad, right = Self.W - Self.margin - Self.pad
        var y: CGFloat = 8

        func label(_ f: NSTextField, _ font: NSFont, _ color: NSColor, _ r: NSRect, _ align: NSTextAlignment = .left) { f.font = font; f.textColor = color; f.alignment = align; f.lineBreakMode = .byTruncatingTail; f.frame = r; v.addSubview(f) }
        func row(_ title: String, _ control: NSView, value: NSTextField? = nil, tip: String? = nil) {
            label(NSTextField(labelWithString: title), Style.sans(13), Style.ink, NSRect(x: left - 2, y: y + 14, width: 190, height: 17))
            // Some controls draw a little inside their frame; line up what is seen, not the frame.
            var size = control.frame.size, inset: CGFloat = 0
            if let k = control as? Chip { size = NSSize(width: k.fit, height: Chip.height); inset = Chip.inset } else if control is Toggle { size = Toggle.size; inset = Toggle.inset; control.setAccessibilityLabel(title) }
            control.frame = NSRect(x: right + inset - size.width, y: y + (Self.H - size.height) / 2, width: size.width, height: size.height); control.toolTip = tip
            v.addSubview(control)
            if let value { label(value, Style.sans(13), Style.soft, NSRect(x: right - 200 + 2, y: y + 14, width: 200, height: 17), .right); value.toolTip = tip }
            y += Self.H
        }
        func card(_ rows: [() -> Void]) {
            let top = y
            v.addSubview(Slab(.card, 12, NSRect(x: Self.margin, y: top, width: Self.W - Self.margin * 2, height: Self.H * CGFloat(rows.count))))
            for (i, r) in rows.enumerated() {
                if i > 0 { let l = Hair(frame: NSRect(x: left, y: y - 0.5, width: right - left, height: 1)); v.addSubview(l) }
                r()
            }
            y += 14
        }
        func chip(_ t: String, _ s: Selector) -> Chip { Chip(t, self, s) }

        // Header
        mark.frame = NSRect(x: Self.margin - 2, y: y - 1, width: 58, height: 58); v.addSubview(mark)
        label(NSTextField(labelWithString: "Alice"), Style.serif(25, .medium), Style.ink, NSRect(x: 90, y: y + 1, width: 300, height: 32))
        label(status, Style.sans(13), Style.soft, NSRect(x: 90, y: y + 33, width: Self.W - 90 - Self.margin, height: 18))
        update = Chip("Update", self, #selector(installUpdate)); update.filled = true; update.isHidden = true
        update.frame = NSRect(x: Self.W - Self.margin + Chip.inset - update.fit, y: y + 11, width: update.fit, height: Chip.height); v.addSubview(update)
        y += 56 + 20

        for (t, a) in [(mic, #selector(flipMic)), (wake, #selector(flipWake)), (login, #selector(flipLogin)), (auto, #selector(flipAuto))] { t.target = self; t.action = a }
        hotkey = chip("", #selector(newHotkey)); hotkey.name = c.hotkeyName
        chromeOn = chip("Turn on", #selector(turnOnChrome)); allow = chip("Allow iMessage", #selector(openAccess))
        models.onPick = { [weak self] i in Brain.choice = Brain.models[i].1; self?.refresh() }

        city.isBordered = false; city.drawsBackground = false; city.focusRingType = .none; city.textColor = Style.ink; city.font = Style.sans(13); city.alignment = .right
        city.delegate = self; city.target = self; city.action = #selector(saveCity); city.setAccessibilityLabel("Your city, for the weather")
        let right2 = NSMutableParagraphStyle(); right2.alignment = .right
        city.placeholderAttributedString = NSAttributedString(string: "Type your city", attributes: [.foregroundColor: Style.soft, .font: Style.sans(13), .paragraphStyle: right2])
        let well = Slab(.well, 8, NSRect(x: 0, y: 0, width: 204, height: 28)); city.frame = NSRect(x: 8, y: 5, width: 188, height: 17); well.addSubview(city)

        card([{ row("Microphone", self.mic, tip: "Off means fully off, until you turn it back on.") },
              { row("Answer to \u{201C}Alice\u{201D}", self.wake, tip: "Her name starts a conversation. After that she just listens. Off means only the hotkey starts it.") },
              { row("Hotkey", self.hotkey, tip: "Click to change it.") },
              { row("Start at login", self.login) },
              { row("Bypass permissions", self.auto, tip: "Say it once and she does it, with nothing to click. Buying still needs you to say yes.") }])
        card([{ row("Thinking", self.models, tip: "Auto picks for you. Quickest answers about twice as fast as Smartest and costs about twice as much. Cheapest costs the least.") },
              { row("Claude key", chip("Change", #selector(self.key))) },
              { row("Cost this month", NSView(), value: self.spend, tip: "An estimate. The Claude Console has the real bill.") },
              { row("City for weather", well) },
              { row("Memory", chip("Open", #selector(self.openMemory)), tip: "What Alice remembers about you.") }])
        card([{ row("Chrome control", self.chromeOn, value: self.chrome, tip: "Lets Alice read and click inside pages.") },
              { row("Permissions", self.allow, value: self.rights) },
              { row("Something wrong?", chip("Report a bug", #selector(self.report))) }])

        let links = [TextLink("Tour", self, #selector(tour)), TextLink("Action log", self, #selector(openLog)), TextLink("Bug reports", self, #selector(reports)), TextLink("Quit Alice", self, #selector(quitApp))]
        // Even gaps between the words, edges on the cards
        let gap = (Self.W - Self.margin * 2 + 4 - links.reduce(0) { $0 + $1.frame.width }) / CGFloat(links.count - 1)
        var lx = Self.margin - 2
        for l in links { l.frame.origin = NSPoint(x: lx.rounded(), y: y); lx += l.frame.width + gap }
        for l in links { v.addSubview(l) }
        y += 34

        v.frame = NSRect(x: 0, y: 0, width: Self.W, height: y)
        let h = min(y, (NSScreen.main?.visibleFrame.height ?? 900) - 40)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Self.W, height: h), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: true)
        w.title = "Alice"; w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.backgroundColor = Style.paper
        w.isReleasedWhenClosed = false; w.delegate = self; w.animationBehavior = .documentWindow
        w.level = .floating; w.collectionBehavior = [.moveToActiveSpace]     // never hides behind another app
        if h < y { let s = NSScrollView(frame: NSRect(x: 0, y: 0, width: Self.W, height: h)); s.drawsBackground = false; s.hasVerticalScroller = true; s.documentView = v; w.contentView = s } else { w.contentView = v }
        w.center(); window = w
        return v
    }

    func refresh() {
        guard window != nil else { return }
        let up = c.updater, name = up.busy ? "Updating" : "Update"
        update.isHidden = up.ready == nil; update.isEnabled = !up.busy; update.alphaValue = up.busy ? 0.5 : 1
        if update.name != name { let r = update.frame.maxX; update.name = name; update.frame = NSRect(x: r - update.fit, y: update.frame.minY, width: update.fit, height: Chip.height) }
        status.stringValue = Date() < noticeUntil ? notice : up.busy ? "She'll restart by herself." : up.ready.map { "Version \($0.version) is ready." } ?? (c.micOff ? "Off. Press \(c.hotkeyName) to turn it on." : c.talking ? "Listening to you now." : c.wakeOn ? "Say \u{201C}Alice\u{201D} to start." : "Press \(c.hotkeyName) to start.")
        mark.look = c.micOff ? .off : .full
        // Line up what is seen with the cards: the shape on light, the tail of the A on dark
        if let v = mark.superview { mark.frame.origin.x = Self.margin + (v.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 2.5 : -4.5) }
        mic.set(!c.micOff); wake.set(c.wakeOn); auto.set(c.autoSend); login.set(SMAppService.mainApp.status == .enabled)
        if hotkey.name != c.hotkeyName { let r = hotkey.frame.maxX; hotkey.name = c.hotkeyName; hotkey.frame = NSRect(x: r - hotkey.fit, y: hotkey.frame.minY, width: hotkey.fit, height: Chip.height) }
        models.chosen = Brain.models.firstIndex { $0.1 == Brain.choice } ?? 0
        spend.stringValue = Spend.line
        if city.currentEditor() == nil { city.stringValue = Answers.home?.label ?? "" }
        /// Either a quiet word or a button, never both.
        func pick(_ l: NSTextField, _ s: String?, _ b: Chip) { l.stringValue = s ?? ""; l.isHidden = s == nil; b.isHidden = s != nil }
        pick(chrome, c.tools.pages.on ? "On" : nil, chromeOn)
        let first = Self.access.first { !Self.allowed($0.1) }
        missing = first?.1 ?? ""
        if let first, allow.name != "Allow \(first.0)" { let r = allow.frame.maxX; allow.name = "Allow \(first.0)"; allow.frame = NSRect(x: r - allow.fit, y: allow.frame.minY, width: allow.fit, height: Chip.height) }
        pick(rights, first == nil ? "All allowed" : nil, allow)
    }

    /// Only looks. None of these make macOS ask anything.
    private static func allowed(_ pane: String) -> Bool {
        #if TESTCLI
        return pane != "AllFiles"
        #else
        switch pane {
        case "Microphone": return AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case "SpeechRecognition": return SFSpeechRecognizer.authorizationStatus() == .authorized
        case "Accessibility": return AX.trusted(prompt: false)
        case "ScreenCapture": return CGPreflightScreenCaptureAccess()
        default:
            let f = open(NSHomeDirectory() + "/Library/Messages/chat.db", O_RDONLY)
            if f >= 0 { close(f) }
            return f >= 0
        }
        #endif
    }

    #if TESTCLI
    func pressMic() { mic.performClick(nil) }
    #endif
    @objc private func flipMic() { c.summonMic(on: mic.state == .on); refresh() }
    @objc private func flipAuto() { c.autoSend = auto.state == .on; if c.autoSend { say("Say it once and she does it.") }; refresh() }
    @objc private func flipWake() { c.toggleWake(); refresh() }
    @objc private func flipLogin() { c.toggleLogin(); refresh() }
    @objc private func newHotkey() { c.changeHotkey(); refresh() }
    @objc private func key() { c.newKey() }
    @objc private func turnOnChrome() { c.chromeControl() }
    @objc private func openAccess() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(missing)")!) }
    @objc private func reports() { c.openBugs() }
    @objc private func report() { c.report.show() }
    @objc private func installUpdate() { c.updater.install() }
    @objc private func openMemory() { c.memory.show() }
    @objc private func tour() { window?.close(); c.tour() }
    @objc private func openLog() { c.openLog() }
    @objc private func quitApp() { c.quit() }
    private func say(_ s: String) { notice = s; noticeUntil = Date().addingTimeInterval(5) }
    @objc private func saveCity() {
        let t = city.stringValue.trimmingCharacters(in: .whitespaces)
        window?.makeFirstResponder(nil)
        guard !t.isEmpty, t != Answers.home?.label else { return }
        Task {
            do { Answers.home = try await Answers.place(t); say("Weather set to \(Answers.home?.label ?? t).") } catch { say(error.localizedDescription) }
            refresh()
        }
    }
}

private final class Hair: NSView { override func draw(_ r: NSRect) { Style.line.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill() } }

/// Adds up what Claude reports using, at list prices. An estimate; the Claude Console has the real bill.
@MainActor
enum Spend {
    private static let prices: [(String, Double, Double, Double)] = [("opus", 4, 20, 0.2), ("sonnet", 2, 10, 0.1), ("haiku", 0.1, 0.5, 0.01)]   // $ per million: input, output, cache read
    private static var month: String { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM"; return f.string(from: Date()) }

    static func cost(_ model: String, _ u: [String: Any]) -> Double {
        let p = prices.first { model.contains($0.0) } ?? prices[0]
        func n(_ k: String) -> Double { (u[k] as? NSNumber)?.doubleValue ?? 0 }
        let searches = ((u["server_tool_use"] as? [String: Any])?["web_search_requests"] as? NSNumber)?.doubleValue ?? 0
        return (u["speed"] as? String == "fast" ? 2 : 1) * (n("input_tokens") * p.1 + n("cache_creation_input_tokens") * p.1 * 1.25 + n("cache_read_input_tokens") * p.3 + n("output_tokens") * p.2) / 1e6 + searches * 0.01
    }
    /// This month so far.
    static var total: Double { let d = UserDefaults.standard; return d.string(forKey: "spendMonth") == month ? d.double(forKey: "spend") : 0 }
    static func add(_ r: [String: Any]) {
        guard let u = r["usage"] as? [String: Any] else { return }
        let d = UserDefaults.standard, m = month
        d.set((d.string(forKey: "spendMonth") == m ? d.double(forKey: "spend") : 0) + cost(r["model"] as? String ?? Brain.model, u), forKey: "spend")
        d.set(m, forKey: "spendMonth")
        if d.string(forKey: "spendSince") == nil { let f = DateFormatter(); f.dateFormat = "MMM d"; d.set(f.string(from: Date()), forKey: "spendSince"); d.set(m, forKey: "spendSinceMonth") }
    }
    static var line: String {
        let d = UserDefaults.standard
        guard d.string(forKey: "spendMonth") == month else { return "$0.00" }
        let since = d.string(forKey: "spendSinceMonth") == month ? " since \(d.string(forKey: "spendSince") ?? "")" : ""
        return String(format: "$%.2f", d.double(forKey: "spend")) + since
    }
}
