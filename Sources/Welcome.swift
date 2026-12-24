import AppKit
import AVFoundation
import Speech

private final class Page: Slab { override var isFlipped: Bool { true } }
private final class Rule: NSView { override func draw(_ r: NSRect) { Style.line.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill() } }

/// Shown the first time Alice opens. Each step asks macOS for one thing, only when its button is pressed.
@MainActor
final class Welcome: NSObject, NSWindowDelegate {
    private unowned let c: Controller
    private var window: NSWindow?, timer: Timer?
    private var steps: [(button: Chip, done: NSTextField, ok: () -> Bool)] = []
    private var start: Chip!
    private var hasKey = false
    private static let W: CGFloat = 480, margin: CGFloat = 24, pad: CGFloat = 16, H: CGFloat = 60

    init(_ c: Controller) { self.c = c; super.init() }

    func show() {
        if window == nil { build() }
        hasKey = Keychain.read() != nil
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil); window?.orderFrontRegardless()
    }
    func windowWillClose(_ n: Notification) { timer?.invalidate(); timer = nil }

    private static var canHear: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized && SFSpeechRecognizer.authorizationStatus() == .authorized }
    private static var chrome: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: Mac.chromeID) }

    @discardableResult
    func build() -> NSView {
        let v = Page(); v.kind = .paper
        let left = Self.margin + Self.pad, right = Self.W - Self.margin - Self.pad
        var y: CGFloat = 12
        func label(_ s: String, _ font: NSFont, _ color: NSColor, _ r: NSRect, _ align: NSTextAlignment = .left) -> NSTextField {
            let f = NSTextField(wrappingLabelWithString: s); f.font = font; f.textColor = color; f.alignment = align; f.isSelectable = false; f.frame = r; v.addSubview(f); return f
        }
        let mark = Mark(frame: NSRect(x: (Self.W - 68) / 2, y: y, width: 68, height: 68)); v.addSubview(mark); y += 80
        _ = label("Welcome to Alice", Style.serif(27, .medium), Style.ink, NSRect(x: 0, y: y, width: Self.W, height: 36), .center); y += 40
        _ = label("Alice is free. She thinks with Claude, using your own key.", Style.sans(13), Style.soft, NSRect(x: 0, y: y, width: Self.W, height: 18), .center); y += 36

        let rows: [(String, String, String, Selector, () -> Bool)] = [
            ("Claude key", "Kept in your Keychain. Anthropic bills your use.", "Add key", #selector(addKey), { [weak self] in self?.hasKey ?? false }),
            ("Microphone and speech", "Your voice is turned into text on this Mac.", "Allow", #selector(allowMic), { Self.canHear }),
            ("Accessibility", "Lets Alice click and type for you.", "Allow", #selector(allowControl), { AX.trusted(prompt: false) }),
            ("Chrome", "Lets Alice work inside web pages.", Self.chrome == nil ? "Get Chrome" : "Turn on", #selector(turnOnChrome), { [weak self] in self?.c.tools.pages.on ?? false }),
        ]
        v.addSubview(Slab(.card, 12, NSRect(x: Self.margin, y: y, width: Self.W - Self.margin * 2, height: Self.H * CGFloat(rows.count))))
        for (i, r) in rows.enumerated() {
            if i > 0 { v.addSubview(Rule(frame: NSRect(x: left, y: y - 0.5, width: right - left, height: 1))) }
            let b = Chip(r.2, self, r.3); b.setAccessibilityLabel("\(r.2), \(r.0)")
            b.frame = NSRect(x: right + Chip.inset - b.fit, y: y + (Self.H - Chip.height) / 2, width: b.fit, height: Chip.height)
            _ = label(r.0, Style.sans(13, .medium), Style.ink, NSRect(x: left - 2, y: y + 12, width: 290, height: 17))
            _ = label(r.1, Style.sans(12), Style.soft, NSRect(x: left - 2, y: y + 30, width: 300, height: 17))
            let done = label("Done", Style.sans(13), Style.soft, NSRect(x: right - 98, y: y + (Self.H - 17) / 2, width: 100, height: 17), .right)
            v.addSubview(b); steps.append((b, done, r.4)); y += Self.H
        }
        y += 20
        let link = TextLink("Where do I get a key?", self, #selector(getKey)); link.frame.origin = NSPoint(x: Self.margin - 2, y: y + 8); v.addSubview(link)
        start = Chip("Start", self, #selector(begin)); start.filled = true; start.frame = NSRect(x: Self.W - Self.margin + Chip.inset - 90, y: y, width: 90, height: Chip.height); v.addSubview(start)
        y += Chip.height + 20

        v.frame = NSRect(x: 0, y: 0, width: Self.W, height: y)
        let w = NSWindow(contentRect: v.frame, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        w.title = "Welcome to Alice"; w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.backgroundColor = Style.paper
        w.isReleasedWhenClosed = false; w.delegate = self; w.contentView = v; w.center(); window = w
        return v
    }

    func refresh() {
        for s in steps { let ok = s.ok(); s.button.isHidden = ok; s.done.isHidden = !ok }
        // A key and a microphone are enough to begin. The rest can wait.
        let ready = steps.count > 1 && steps[0].ok() && steps[1].ok()
        start.isEnabled = ready; start.alphaValue = ready ? 1 : 0.35
    }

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
    @objc private func begin() { window?.close(); c.welcomed() }
}
