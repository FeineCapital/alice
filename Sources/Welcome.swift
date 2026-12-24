import AppKit
import AVFoundation
import Speech

private final class Page: Slab { override var isFlipped: Bool { true } }
private final class Rule: NSView { override func draw(_ r: NSRect) { Style.line.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill() } }
private final class Dots: NSView {
    var count = 1
    var at = 0 { didSet { needsDisplay = true; setAccessibilityLabel("Page \(at + 1) of \(count)") } }
    override func draw(_ r: NSRect) {
        var x = bounds.midX - CGFloat(count - 1) * 7 - 3
        for i in 0..<count { (i == at ? Style.clay : Style.off).setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: bounds.midY - 3, width: 6, height: 6)).fill(); x += 14 }
    }
}

/// The walkthrough: what Alice is, what to ask, who is in charge, setup, and go. Shown on first launch, and again from settings.
/// macOS is only asked for something when its button is pressed.
@MainActor
final class Welcome: NSObject, NSWindowDelegate {
    private unowned let c: Controller
    private var window: NSWindow?, timer: Timer?, beat = 0
    private var pages: [NSView] = [], at = 0
    private var steps: [(button: Chip, done: NSTextField, ok: () -> Bool)] = []
    private var next: Chip!, back: TextLink!, dots = Dots(), scenes: [NSView] = []
    private var hasKey = false
    private static let W: CGFloat = 560, H: CGFloat = 610, margin: CGFloat = 40, foot: CGFloat = 64

    init(_ c: Controller) { self.c = c; super.init() }

    func show() {
        if window == nil { build() }
        hasKey = Keychain.read() != nil
        go(to: 0, slide: false); refresh()
        timer?.invalidate(); beat = 0
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil); window?.orderFrontRegardless()
    }
    func windowWillClose(_ n: Notification) { timer?.invalidate(); timer = nil }

    private static var canHear: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized && SFSpeechRecognizer.authorizationStatus() == .authorized }
    private static var chrome: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: Mac.chromeID) }

    // MARK: building blocks

    @discardableResult
    private func label(_ v: NSView, _ s: String, _ font: NSFont, _ color: NSColor, _ r: NSRect, _ align: NSTextAlignment = .left, lead: CGFloat = 0) -> NSTextField {
        let f = NSTextField(wrappingLabelWithString: ""), p = NSMutableParagraphStyle(); p.alignment = align; p.lineSpacing = lead
        f.attributedStringValue = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p]); f.isSelectable = false; f.frame = r; v.addSubview(f); return f
    }
    private func page() -> Page { let v = Page(frame: NSRect(x: 0, y: 0, width: Self.W, height: Self.H - Self.foot)); pages.append(v); return v }
    /// A heading and a line under it. Returns where the content starts.
    private func head(_ v: NSView, _ title: String, _ sub: String) -> CGFloat {
        label(v, title, Style.serif(28, .medium), Style.ink, NSRect(x: 0, y: 22, width: Self.W, height: 38), .center)
        label(v, sub, Style.sans(14), Style.soft, NSRect(x: 60, y: 66, width: Self.W - 120, height: 42), .center, lead: 3)
        return 124
    }
    private func card(_ v: NSView, _ y: CGFloat, _ rows: Int, _ h: CGFloat) {
        v.addSubview(Slab(.card, 12, NSRect(x: Self.margin, y: y, width: Self.W - Self.margin * 2, height: h * CGFloat(rows))))
        for i in 1..<rows { v.addSubview(Rule(frame: NSRect(x: Self.margin + 18, y: y + h * CGFloat(i) - 0.5, width: Self.W - Self.margin * 2 - 36, height: 1))) }
    }
    private func icon(_ v: NSView, _ name: String, _ y: CGFloat) {
        let i = NSImageView(frame: NSRect(x: Self.margin + 18, y: y, width: 24, height: 24))
        i.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 16, weight: .medium)); i.contentTintColor = Style.clay; v.addSubview(i)
    }
    private func list(_ title: String, _ sub: String, _ rows: [(String, String, String)]) {
        let v = page(), y = head(v, title, sub), h: CGFloat = 74
        card(v, y, rows.count, h)
        for (i, r) in rows.enumerated() {
            let t = y + CGFloat(i) * h
            icon(v, r.0, t + 25)
            label(v, r.1, Style.sans(14, .medium), Style.ink, NSRect(x: Self.margin + 56, y: t + 17, width: 400, height: 19))
            label(v, r.2, Style.sans(13), Style.soft, NSRect(x: Self.margin + 56, y: t + 38, width: 410, height: 18))
        }
    }

    @discardableResult
    func build() -> NSView {
        // 1. What it is
        let a = page()
        a.addSubview(Mark(frame: NSRect(x: (Self.W - 60) / 2, y: 12, width: 60, height: 60)))
        label(a, "Say it out loud.\nYour Mac does it.", Style.serif(31, .medium), Style.ink, NSRect(x: 0, y: 84, width: Self.W, height: 82), .center, lead: 1)
        label(a, "Alice is a voice assistant that lives on your Mac. Open things, play music, message friends and get answers, just by talking.", Style.sans(14), Style.soft, NSRect(x: 70, y: 176, width: Self.W - 140, height: 44), .center, lead: 3)
        let stage = Slab(.well, 14, NSRect(x: Self.margin, y: 240, width: Self.W - Self.margin * 2, height: 232)); a.addSubview(stage)
        scenes = [scene("What\u{2019}s the weather?", "It\u{2019}s 77\u{B0} and clear in Miami.", nil, "Answers show up under the notch."),
                  scene("Open YouTube and play Hey Jude", nil, nil, "YouTube opens while you\u{2019}re still talking."),
                  scene("Message the chat, I\u{2019}m running late", "Send to #general on Discord\n\nI\u{2019}m running late", "Send", "Nothing is sent until you say so.")]
        for s in scenes { stage.addSubview(s) }
        label(a, "Powered by Claude", Style.sans(12), Style.soft, NSRect(x: 0, y: 490, width: Self.W, height: 16), .center)

        // 2. What to ask
        list("What you can ask", "Say \u{201C}Alice\u{201D} once, then keep talking.\nShe starts on the first part while you say the rest.", [
            ("play.fill", "Open and play", "\u{201C}Open YouTube and play Hey Jude\u{201D}"),
            ("sun.max.fill", "Get a quick answer", "\u{201C}Is it going to rain tomorrow?\u{201D}"),
            ("paperplane.fill", "Message people", "\u{201C}Message the chat saying I\u{2019}m on my way\u{201D}"),
            ("envelope.fill", "Catch up", "\u{201C}What does my latest email say?\u{201D}"),
            ("cursorarrow.click.2", "Get around any page or app", "\u{201C}Click the second one\u{201D}")])

        // 3. Who is in charge
        list("You stay in charge", "Alice works in the open, and you can stop her at any time.\nMove the mouse and she pauses.", [
            ("hand.raised.fill", "Asks before anything goes out", "You see the exact words and who they\u{2019}re for first."),
            ("mic.slash.fill", "The mic really turns off", "Say \u{201C}turn off\u{201D}, or press \(c.hotkeyName) to switch it on and off."),
            ("lock.fill", "Never types passwords", "Card numbers are off limits too."),
            ("waveform", "Your voice stays on this Mac", "Speech is turned into text here, not online."),
            ("eye.fill", "What Claude sees", "Your words as text, and the page or window you ask about.")])

        // 4. Setup
        let s = page(), y = head(s, "Four quick steps", "Alice is free. Claude does the thinking with your own key,\nand Anthropic bills you for what you use."), h: CGFloat = 74
        let rows: [(String, String, String, String, Selector, () -> Bool)] = [
            ("key.fill", "Claude key", "Kept in your Mac\u{2019}s Keychain.", "Add key", #selector(addKey), { [weak self] in self?.hasKey ?? false }),
            ("mic.fill", "Microphone and speech", "So Alice can hear you.", "Allow", #selector(allowMic), { Self.canHear }),
            ("hand.tap.fill", "Accessibility", "So Alice can click and type for you.", "Allow", #selector(allowControl), { AX.trusted(prompt: false) }),
            ("globe", "Chrome", "So Alice can work inside web pages.", Self.chrome == nil ? "Get Chrome" : "Turn on", #selector(turnOnChrome), { [weak self] in self?.c.tools.pages.on ?? false })]
        card(s, y, rows.count, h)
        let right = Self.W - Self.margin - 18
        for (i, r) in rows.enumerated() {
            let t = y + CGFloat(i) * h; icon(s, r.0, t + 25)
            label(s, r.1, Style.sans(14, .medium), Style.ink, NSRect(x: Self.margin + 56, y: t + 17, width: 260, height: 19))
            label(s, r.2, Style.sans(13), Style.soft, NSRect(x: Self.margin + 56, y: t + 38, width: 270, height: 18))
            let b = Chip(r.3, self, r.4); b.setAccessibilityLabel("\(r.3), \(r.1)"); b.frame = NSRect(x: right + Chip.inset - b.fit, y: t + (h - Chip.height) / 2, width: b.fit, height: Chip.height); s.addSubview(b)
            steps.append((b, label(s, "Done", Style.sans(13), Style.soft, NSRect(x: right - 98, y: t + (h - 17) / 2, width: 100, height: 17), .right), r.5))
        }
        let link = TextLink("Where do I get a Claude key?", self, #selector(getKey)); link.frame.origin = NSPoint(x: ((Self.W - link.frame.width) / 2).rounded(), y: y + h * 4 + 18); s.addSubview(link)

        // 5. Go
        list("You\u{2019}re ready", "Try this first: \u{201C}Alice, what\u{2019}s the weather?\u{201D}\nShe\u{2019}ll ask for your city once.", [
            ("quote.bubble.fill", "Say \u{201C}Alice\u{201D} to start", "Then just keep going. No need to repeat her name."),
            ("stop.circle.fill", "Say \u{201C}stop\u{201D} to cancel", "Or press Escape twice."),
            ("power", "Say \u{201C}turn off\u{201D} when you\u{2019}re done", "\(c.hotkeyName) brings her back."),
            ("gearshape.fill", "Click the notch for settings", "Or open the Alice app again.")])

        // Frame
        let v = Page(frame: NSRect(x: 0, y: 0, width: Self.W, height: Self.H)); v.kind = .paper
        for p in pages { p.isHidden = true; v.addSubview(p) }
        back = TextLink("Back", self, #selector(goBack)); back.font = Style.sans(13); back.sizeToFit(); back.frame.origin = NSPoint(x: Self.margin - 2, y: Self.H - 46); v.addSubview(back)
        dots.count = pages.count; dots.frame = NSRect(x: Self.W / 2 - 60, y: Self.H - 48, width: 120, height: 20); v.addSubview(dots)
        next = Chip("Continue", self, #selector(goOn)); next.filled = true; v.addSubview(next)

        let w = NSWindow(contentRect: v.frame, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        w.title = "Welcome to Alice"; w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.backgroundColor = Style.paper
        w.isReleasedWhenClosed = false; w.delegate = self; w.contentView = v; w.center(); window = w
        go(to: 0, slide: false)
        return v
    }

    /// Something said, and what Alice shows back.
    private func scene(_ said: String, _ answer: String?, _ button: String?, _ note: String) -> NSView {
        let w = Self.W - Self.margin * 2, v = Page(frame: NSRect(x: 0, y: 0, width: w, height: 232))
        let sw = (said as NSString).size(withAttributes: [.font: Style.sans(13.5)]).width.rounded(.up) + 34
        let bh: CGFloat = answer == nil ? 0 : button == nil ? 52 : 100, total = 34 + (answer == nil ? 44 : bh + 12), top = (232 - 34 - total) / 2 + 2
        v.addSubview(Slab(.card, 17, NSRect(x: w - 44 - sw, y: top, width: sw, height: 34))); label(v, said, Style.sans(13.5), Style.ink, NSRect(x: w - 44 - sw, y: top + 8, width: sw, height: 18), .center)
        if let answer {
            let b = Slab(.panel, 14, NSRect(x: 44, y: top + 46, width: 300, height: bh)); v.addSubview(b)
            v.addSubview(Mark(frame: NSRect(x: 58, y: top + 46 + 16, width: 20, height: 20)))
            label(v, answer, Style.serif(15), Style.ink, NSRect(x: 88, y: top + 46 + 15, width: 246, height: bh - 24))
            if let button { let k = Chip(button, nil, #selector(goOn)); k.filled = true; k.isEnabled = false; k.setAccessibilityElement(false); k.frame = NSRect(x: 44 + 300 - 12 + Chip.inset - k.fit, y: top + 46 + bh - 12 + Chip.inset - Chip.height, width: k.fit, height: Chip.height); v.addSubview(k) }
        } else {
            let tw = ("Thinking" as NSString).size(withAttributes: [.font: Style.sans(12.5, .medium)]).width.rounded(.up), pw = 55 + tw, x = ((w - pw) / 2).rounded()
            v.addSubview(Slab(.panel, 14, NSRect(x: x, y: top + 50, width: pw, height: 28))); label(v, "Thinking", Style.sans(12.5, .medium), Style.ink, NSRect(x: x + 12, y: top + 56, width: tw + 6, height: 16))
            let m = Mark(frame: NSRect(x: x + pw - 32, y: top + 54, width: 20, height: 20)); m.look = .working; v.addSubview(m)
        }
        label(v, note, Style.sans(12), Style.soft, NSRect(x: 0, y: 200, width: w, height: 16), .center)
        return v
    }

    // MARK: moving through it

    private func go(to n: Int, slide: Bool) {
        let old = pages[at], new = pages[n], forward = n > at
        at = n; dots.at = n; back.isHidden = n == 0
        next.name = n == pages.count - 1 ? "Start talking" : n == 0 ? "See how it works" : "Continue"
        next.frame = NSRect(x: Self.W - Self.margin + Chip.inset - next.fit, y: Self.H - 55, width: next.fit, height: Chip.height)
        for p in pages where p !== new { p.isHidden = true }
        new.isHidden = false; new.alphaValue = 1; new.frame.origin.x = 0
        for (i, s) in scenes.enumerated() { s.alphaValue = i == 0 ? 1 : 0 }
        beat = 0
        if slide, old !== new, !Style.still {
            new.alphaValue = 0; new.frame.origin.x = forward ? 24 : -24
            NSAnimationContext.runAnimationGroup { $0.duration = 0.24; $0.timingFunction = CAMediaTimingFunction(name: .easeOut); new.animator().alphaValue = 1; new.animator().setFrameOrigin(.zero) }
        }
        refresh()
    }
    #if TESTCLI
    func turn(to n: Int, scene: Int = 0) { go(to: n, slide: false); for (i, s) in scenes.enumerated() { s.alphaValue = i == scene ? 1 : 0 } }
    #endif

    private func tick() {
        refresh(); beat += 1
        guard at == 0, beat % 4 == 0 else { return }
        let show = beat / 4 % scenes.count
        NSAnimationContext.runAnimationGroup { $0.duration = Style.still ? 0 : 0.35; for (i, s) in scenes.enumerated() { s.animator().alphaValue = i == show ? 1 : 0 } }
    }
    func refresh() {
        for s in steps { let ok = s.ok(); s.button.isHidden = ok; s.done.isHidden = !ok }
        // A key and a microphone are enough to begin. The rest can wait.
        let ready = at != 3 || (steps[0].ok() && steps[1].ok())
        next.isEnabled = ready; next.alphaValue = ready ? 1 : 0.35
    }

    @objc private func goOn() { if at < pages.count - 1 { go(to: at + 1, slide: true) } else { window?.close(); c.welcomed() } }
    @objc private func goBack() { if at > 0 { go(to: at - 1, slide: true) } }
    @objc private func addKey() { if Keychain.ask() != nil { c.brain.forgetKey(); hasKey = true }; refresh() }
    @objc private func getKey() { NSWorkspace.shared.open(URL(string: "https://platform.claude.com/settings/keys")!) }
    @objc private func allowMic() {
        Task {
            if await Listener.authorize() != nil {     // refused before, so macOS won't ask again
                let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(mic ? "SpeechRecognition" : "Microphone")")!)
            }
            refresh()
        }
    }
    @objc private func allowControl() {
        _ = AX.trusted(prompt: true)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    @objc private func turnOnChrome() {
        guard let u = Self.chrome else { NSWorkspace.shared.open(URL(string: "https://www.google.com/chrome/")!); return }
        Task { try? await Mac.open(u); try? await Task.sleep(nanoseconds: 800_000_000); c.chromeControl() }
    }
}
