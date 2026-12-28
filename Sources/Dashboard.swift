import AppKit
import AVFoundation
import ServiceManagement
import Speech

private final class Flipped: Slab { override var isFlipped: Bool { true } }
private final class Hair: NSView { override func draw(_ r: NSRect) { Style.line.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill() } }
/// Escape closes it, like any pop-up.
private final class PopUp: NSWindow {
    override func cancelOperation(_ s: Any?) { performClose(nil) }
    override func keyDown(with e: NSEvent) { if e.keyCode == 53 { performClose(nil) } else { super.keyDown(with: e) } }
}

/// Everything about her on one page: on the left herself, in the middle how she works, on the right what she knows.
/// One click on the menu bar opens it in the middle of the screen. Nothing here runs while it is closed.
@MainActor
final class Dashboard: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private unowned let c: Controller
    private var window: NSWindow?, timer: Timer?, outside: Any?
    /// What was in front before. It is in front again once this closes.
    private var before: NSRunningApplication?
    private let hello = NSTextField(labelWithString: ""), today = NSTextField(labelWithString: ""), status = NSTextField(wrappingLabelWithString: ""), spend = NSTextField(labelWithString: ""), chrome = NSTextField(labelWithString: ""), rights = NSTextField(labelWithString: "")
    private let mark = Mark(), mic = Toggle(), wake = Toggle(), login = Toggle(), auto = Toggle(), city = NSTextField()
    private let models = Segments(Brain.models.map(\.0), each: 84)
    private var start: Chip!, hotkey: Chip!, chromeOn: Chip!, allow: Chip!, update: Chip!, fix: SideLink!
    private var missing = "", notice = "", noticeUntil = Date.distantPast
    private static let access = [("Microphone", "Microphone"), ("Speech", "SpeechRecognition"), ("Accessibility", "Accessibility"), ("Screen", "ScreenCapture"), ("iMessage", "AllFiles")]
    /// As big as the window of a real app. The page needs `tall`; on a smaller screen it scrolls.
    static let full = NSSize(width: 1350, height: 850)
    private static let side: CGFloat = 244, tall: CGFloat = 830, H: CGFloat = 48

    init(_ c: Controller) { self.c = c; super.init() }

    /// The middle of the screen the pointer is on.
    private static func place() -> NSRect {
        let s = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main, v = s?.visibleFrame ?? NSRect(origin: .zero, size: full)
        let w = min(full.width, (v.width * 0.92).rounded()), h = min(full.height, (v.height * 0.94).rounded())
        return NSRect(x: (v.midX - w / 2).rounded(), y: (v.midY - h / 2).rounded(), width: w, height: h)
    }
    var isOpen: Bool { window?.isVisible == true }
    /// A second click on the icon closes it again.
    func toggle() { if isOpen, NSApp.isActive { window?.close() } else { show() } }
    func show() {
        let at = Self.place(), front = NSWorkspace.shared.frontmostApplication
        if window?.frame.size != at.size { window?.delegate = nil; window?.orderOut(nil); build(at.size) }
        if front != .current { before = front }
        if !isOpen { window?.setFrame(at, display: false) }
        c.memory.reload(); refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
        window?.makeFirstResponder(nil)
        Task { _ = await c.tools.pages.ready(); refresh() }
        // Only sees clicks that land in other apps, so Alice's own questions and buttons don't close it. The app that was clicked comes forward by itself.
        if outside == nil { outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated {
            // A click on her own icon is a second click, and toggle sees to that
            guard let s = self, s.c.icon?.contains(NSEvent.mouseLocation) != true else { return }
            s.before = nil; s.window?.close()
        } } }
    }
    /// She starts listening or working, and needs what is behind it.
    func leave() { if isOpen { window?.close() } }
    func windowWillClose(_ n: Notification) {
        timer?.invalidate(); timer = nil
        if let o = outside { NSEvent.removeMonitor(o); outside = nil }
        if city.currentEditor() != nil { saveCity() }     // keep a city that was typed but not entered
        mark.look = c.micOff ? .off : .full
        if NSApp.isActive, let b = before, !b.isTerminated { NSApp.yieldActivation(to: b); b.activate(from: .current) }
        before = nil
        // A window this big is only kept while it is of use. Opening it again takes a blink.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in guard let s = self, !s.isOpen else { return }; s.window?.delegate = nil; s.window = nil }
    }
    /// How loud the voice is, for the bars on her mark.
    func hear(_ level: CGFloat) { if isOpen { mark.level = level } }

    /// Also used by the tests to draw the window.
    @discardableResult
    func build(_ size: NSSize = Dashboard.full) -> NSView {
        let v = Flipped(frame: NSRect(origin: .zero, size: size)); v.kind = .ground
        var page: NSView = v, y: CGFloat = 0
        func label(_ f: NSTextField, _ font: NSFont, _ color: NSColor, _ r: NSRect, _ align: NSTextAlignment = .left) { f.font = font; f.textColor = color; f.alignment = align; f.isSelectable = false; f.frame = r; page.addSubview(f) }
        func chip(_ t: String, _ s: Selector) -> Chip { Chip(t, self, s) }

        // On the left: herself
        let edge: CGFloat = 22, inner = Self.side - edge * 2
        mark.frame = NSRect(x: 12.5, y: 56, width: 84, height: 84); v.addSubview(mark)
        label(NSTextField(labelWithString: "Alice"), Style.serif(30, .medium), Style.ink, NSRect(x: edge - 2, y: 150, width: inner, height: 38))
        label(status, Style.sans(13.5), Style.soft, NSRect(x: edge - 2, y: 190, width: inner + 4, height: 36))
        start = chip("Start", #selector(talk)); start.filled = true; start.big = true; start.frame = NSRect(x: edge - Chip.inset, y: 238, width: inner + Chip.inset * 2, height: 46); v.addSubview(start)
        let type = chip("Type", #selector(typing)); type.big = true; type.toolTip = "Write to her instead of talking."; type.frame = NSRect(x: edge - Chip.inset, y: 284, width: inner + Chip.inset * 2, height: 46); v.addSubview(type)
        fix = SideLink("Fix saved bugs", "wrench.and.screwdriver", self, #selector(fixBugs)); fix.isHidden = true
        let links = [fix!, SideLink("Tour", "play.circle", self, #selector(tour)), SideLink("Report a bug", "exclamationmark.bubble", self, #selector(report)), SideLink("Bug reports", "folder", self, #selector(reports)), SideLink("Action log", "list.bullet", self, #selector(openLog)), SideLink("Quit Alice", "power", self, #selector(quitApp))]
        for (i, l) in links.enumerated() { l.frame = NSRect(x: edge - 10, y: size.height - 46 - SideLink.height * CGFloat(links.count - i), width: inner + 20, height: SideLink.height); v.addSubview(l) }
        label(NSTextField(labelWithString: "Version \(Updater.current)"), Style.sans(12), Style.soft, NSRect(x: edge - 2, y: size.height - 36, width: inner, height: 16))

        // On the right: the page
        let panel = Slab(.panel, 16, NSRect(x: Self.side, y: 10, width: size.width - Self.side - 10, height: size.height - 20)); v.addSubview(panel)
        let body = Flipped(frame: NSRect(x: 0, y: 0, width: panel.frame.width, height: max(Self.tall, panel.frame.height)))
        if panel.frame.height < Self.tall { let s = NSScrollView(frame: panel.bounds.insetBy(dx: 1, dy: 1)); s.slim(); s.documentView = body; panel.addSubview(s) } else { panel.addSubview(body) }
        page = body
        let pad: CGFloat = 40, gap: CGFloat = 28, col = ((body.frame.width - pad * 2 - gap) / 2).rounded(.down), two = pad + col + gap
        label(hello, Style.serif(30, .medium), Style.ink, NSRect(x: pad - 2, y: 32, width: body.frame.width - pad * 2 - 120, height: 38))
        label(today, Style.sans(14), Style.soft, NSRect(x: pad - 2, y: 73, width: body.frame.width - pad * 2 - 120, height: 19))
        update = chip("Update", #selector(installUpdate)); update.filled = true; update.isHidden = true
        update.frame = NSRect(x: body.frame.width - pad + Chip.inset - update.fit, y: 46, width: update.fit, height: Chip.height); page.addSubview(update)

        func title(_ t: String, _ hint: String, _ x: CGFloat) {
            label(NSTextField(labelWithString: t), Style.sans(15, .medium), Style.ink, NSRect(x: x - 2, y: y, width: col, height: 20))
            label(NSTextField(labelWithString: hint), Style.sans(13), Style.soft, NSRect(x: x + 2, y: y + 2, width: col, height: 17), .right); y += 28
        }
        func row(_ t: String, _ control: NSView, value: NSTextField? = nil, tip: String? = nil) {
            label(NSTextField(labelWithString: t), Style.sans(14), Style.ink, NSRect(x: pad + 14, y: y + 15, width: 200, height: 18))
            // Some controls draw a little inside their frame; line up what is seen, not the frame.
            var size = control.frame.size, inset: CGFloat = 0; let right = pad + col - 16
            if let k = control as? Chip { size = NSSize(width: k.fit, height: Chip.height); inset = Chip.inset } else if control is Toggle { size = Toggle.size; inset = Toggle.inset; control.setAccessibilityLabel(t) }
            control.frame = NSRect(x: right + inset - size.width, y: y + (Self.H - size.height) / 2, width: size.width, height: size.height); control.toolTip = tip
            page.addSubview(control)
            if let value { label(value, Style.sans(14), Style.soft, NSRect(x: right - 220 + 2, y: y + 15, width: 220, height: 18), .right); value.toolTip = tip }
            y += Self.H
        }
        func card(_ t: String, _ rows: [() -> Void]) {
            title(t, "", pad)
            page.addSubview(Slab(.card, 12, NSRect(x: pad, y: y, width: col, height: Self.H * CGFloat(rows.count))))
            for (i, r) in rows.enumerated() { if i > 0 { page.addSubview(Hair(frame: NSRect(x: pad + 16, y: y - 0.5, width: col - 32, height: 1))) }; r() }
            y += 26
        }

        for (t, a) in [(mic, #selector(flipMic)), (wake, #selector(flipWake)), (login, #selector(flipLogin)), (auto, #selector(flipAuto))] { t.target = self; t.action = a }
        hotkey = chip("", #selector(newHotkey)); hotkey.name = c.hotkeyName
        chromeOn = chip("Turn on", #selector(turnOnChrome)); allow = chip("Allow iMessage", #selector(openAccess))
        models.onPick = { [weak self] i in Brain.choice = Brain.models[i].1; self?.refresh() }

        city.isBordered = false; city.drawsBackground = false; city.focusRingType = .none; city.textColor = Style.ink; city.font = Style.sans(13); city.alignment = .right
        city.delegate = self; city.target = self; city.action = #selector(saveCity); city.setAccessibilityLabel("Your city, for the weather")
        let right2 = NSMutableParagraphStyle(); right2.alignment = .right
        city.placeholderAttributedString = NSAttributedString(string: "Type your city", attributes: [.foregroundColor: Style.soft, .font: Style.sans(13), .paragraphStyle: right2])
        let well = Slab(.well, 8, NSRect(x: 0, y: 0, width: 204, height: 28)); city.frame = NSRect(x: 8, y: 5, width: 188, height: 17); well.addSubview(city)

        let first: CGFloat = 122; y = first
        card("Listening", [{ row("Microphone", self.mic, tip: "Off means fully off, until you turn it back on.") },
              { row("Answer to \u{201C}Alice\u{201D}", self.wake, tip: "Her name starts a conversation. After that she just listens. Off means only the hotkey starts it.") },
              { row("Hotkey", self.hotkey, tip: "Click to change it.") }])
        let second = y
        card("Working", [{ row("Thinking", self.models, tip: "Faster handles almost everything. Smarter is for hard tasks: slower, and it costs many times more.") },
              { row("Bypass permissions", self.auto, tip: "Say it once and she does it, with nothing to click. Buying still needs you to say yes.") },
              { row("Claude key", chip("Change", #selector(self.key))) },
              { row("Cost this month", NSView(), value: self.spend, tip: "An estimate. The Claude Console has the real bill.") }])
        card("On this Mac", [{ row("Chrome control", self.chromeOn, value: self.chrome, tip: "Lets Alice read and click inside pages.") },
              { row("Permissions", self.allow, value: self.rights) },
              { row("City for weather", well) },
              { row("Start at login", self.login) }])
        let end = y - 26

        // What she knows, on the same lines as the cards next to it
        y = first; title("Your standing orders", "How you want things done, one per line.", two)
        let orders = c.memory.orders(NSSize(width: col, height: second - 26 - y)); orders.setFrameOrigin(NSPoint(x: two, y: y)); page.addSubview(orders)
        y = second; title("Her notes", "What she picked up by herself.", two)
        let notes = c.memory.notes(NSSize(width: col, height: end - 46 - y)); notes.setFrameOrigin(NSPoint(x: two, y: y)); page.addSubview(notes)
        label(NSTextField(wrappingLabelWithString: "Both stay on this Mac and go to Claude with what you ask. Passwords, codes and card numbers are never kept."), Style.sans(12), Style.soft, NSRect(x: two - 2, y: end - 34, width: col + 4, height: 34))

        let w = PopUp(contentRect: v.frame, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        w.title = "Alice"; w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.backgroundColor = Style.well; w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false; w.delegate = self; w.animationBehavior = .documentWindow; w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        w.contentView = v; window = w
        return v
    }

    private static func greeting() -> String {
        let h = Calendar.current.component(.hour, from: Date()), t = (5..<12).contains(h) ? "Good morning" : (12..<18).contains(h) ? "Good afternoon" : "Good evening"
        #if TESTCLI
        let name = ProcessInfo.processInfo.environment["WHO"] ?? ""
        #else
        let name = NSFullUserName().components(separatedBy: " ")[0]
        #endif
        return name.isEmpty ? t : "\(t), \(name.prefix(1).uppercased() + name.dropFirst())"
    }
    func refresh() {
        guard window != nil else { return }
        let up = c.updater, name = up.busy ? "Updating" : "Update"
        update.isHidden = up.ready == nil; update.isEnabled = !up.busy; update.alphaValue = up.busy ? 0.5 : 1
        if update.name != name { let r = update.frame.maxX; update.name = name; update.frame = NSRect(x: r - update.fit, y: update.frame.minY, width: update.fit, height: Chip.height) }
        let d = DateFormatter(); d.setLocalizedDateFormatFromTemplate("EEEEMMMMd")
        hello.stringValue = Self.greeting()
        today.stringValue = Date() < noticeUntil ? notice : up.busy ? "She'll restart by herself." : up.ready.map { "Version \($0.version) is ready." } ?? d.string(from: Date())
        status.stringValue = c.micOff ? "Off. Press \(c.hotkeyName) to turn her on." : c.talking ? "Listening to you now." : c.wakeOn ? "Say \u{201C}Alice\u{201D} or press \(c.hotkeyName)." : "Press \(c.hotkeyName) and talk."
        start.name = c.talking ? "Stop" : "Start"
        mark.look = c.micOff ? .off : c.talking ? .listening : .full
        // Line up what is seen with her name below: the shape on light, the tail of the A on dark
        if let v = mark.superview { mark.frame.origin.x = v.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua && mark.look != .listening ? 25 : 12.5 }
        fix.isHidden = !Fixer.canFix || !c.fixReady && Bugs.open().isEmpty; fix.title = c.fixReady ? "Install fix" : "Fix saved bugs"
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
    @objc private func tour() { before = nil; window?.close(); c.tour() }
    /// Both need the screen, so the dashboard makes room.
    @objc private func talk() { if !c.talking { leave() }; c.summon(); refresh() }
    @objc private func typing() { leave(); c.typeMode() }
    @objc private func fixBugs() { leave(); c.fixBugs() }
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

/// Adds up what Claude reports using, at list prices. An estimate; the Claude Console has the real bill.
@MainActor
enum Spend {
    private static let prices: [(String, Double, Double, Double)] = [("sonnet", 2, 10, 0.1), ("haiku", 0.1, 0.5, 0.01)]   // $ per million: input, output, cache read
    private static var month: String { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM"; return f.string(from: Date()) }

    static func cost(_ model: String, _ u: [String: Any]) -> Double {
        let p = prices.first { model.contains($0.0) } ?? prices[0]
        func n(_ k: String) -> Double { (u[k] as? NSNumber)?.doubleValue ?? 0 }
        let searches = ((u["server_tool_use"] as? [String: Any])?["web_search_requests"] as? NSNumber)?.doubleValue ?? 0
        // The small one costs five times as much when more than 100,000 tokens go along
        let long = model.contains("haiku") && n("input_tokens") + n("cache_creation_input_tokens") + n("cache_read_input_tokens") > 100_000 ? 5.0 : 1
        return long * (n("input_tokens") * p.1 + n("cache_creation_input_tokens") * p.1 * 1.25 + n("cache_read_input_tokens") * p.3 + n("output_tokens") * p.2) / 1e6 + searches * 0.01
    }
    /// This month so far.
    static var total: Double { let d = UserDefaults.standard; return d.string(forKey: "spendMonth") == month ? d.double(forKey: "spend") : 0 }
    static func add(_ r: [String: Any]) {
        guard let u = r["usage"] as? [String: Any] else { return }
        let d = UserDefaults.standard, m = month
        d.set((d.string(forKey: "spendMonth") == m ? d.double(forKey: "spend") : 0) + cost(r["model"] as? String ?? Brain.choice, u), forKey: "spend")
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
