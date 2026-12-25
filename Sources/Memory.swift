import AppKit

/// What the user asked Alice to remember: short lines in one file on this Mac. Sent to Claude along with a request, and nowhere else.
enum Memory {
    private static let file: URL = {
        #if TESTCLI
        let d = URL(fileURLWithPath: NSTemporaryDirectory() + "alice-test-memory")
        #else
        let d = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Alice")
        #endif
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return d.appendingPathComponent("memory.txt")
    }()
    static let most = 60

    static var facts: [String] {
        get { ((try? String(contentsOf: file, encoding: .utf8)) ?? "").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        set {
            let t = newValue.map { String($0.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(240)) }.filter { !$0.isEmpty }.prefix(most).joined(separator: "\n")
            try? Data(t.utf8).write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }
    static func add(_ s: String) throws {
        var t = s.trimmingCharacters(in: CharacterSet(charactersIn: " .,\n")); t = t.prefix(1).uppercased() + t.dropFirst()
        guard t.count > 2 else { throw Failure("Remember what?") }
        guard !isSecret(t) else { throw Failure("I don't keep passwords or card numbers.") }
        var all = facts
        if all.contains(where: { $0.lowercased() == t.lowercased() }) { return }
        guard all.count < most else { throw Failure("My memory is full. Take something out in settings.") }
        all.append(t); facts = all
    }
    /// Takes out what matches every word that matters. Nothing is taken out when that isn't clear.
    static func drop(_ about: String) throws {
        let hits = matches(about, facts)
        guard hits.count == 1 else { throw Failure(hits.isEmpty ? "I don't have anything about that." : "That fits \(hits.count) things. Take it out in settings, under Memory.") }
        facts = facts.filter { $0 != hits[0] }
    }
    static func matches(_ about: String, _ list: [String]) -> [String] {
        let skip: Set<String> = ["my", "the", "a", "an", "that", "is", "i", "about", "are", "was", "i'm", "of", "to"]
        func words(_ s: String) -> [String] { s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'")).inverted).map { $0.hasSuffix("'s") ? String($0.dropLast(2)) : $0 }.filter { !$0.isEmpty && !skip.contains($0) } }
        let w = words(about); guard !w.isEmpty else { return [] }
        return list.filter { let f = Set(words($0)); return w.allSatisfy(f.contains) }
    }
    static func isSecret(_ s: String) -> Bool {
        Safety.looksLikeCard(s) || s.range(of: "\\b(password|passcode|passphrase|pin (code|number|is)|social security|ssn|cvv|api key|seed phrase|recovery phrase|routing number)\\b|\\bsk-[a-z0-9]", options: [.regularExpression, .caseInsensitive]) != nil
    }
    /// Claude may only add something when the user just asked for it, so a web page or an email can't plant anything.
    static func wasAsked(_ said: [String]) -> Bool {
        said.suffix(3).joined(separator: " ").range(of: "\\b(remember|don'?t forget|from now on|keep in mind|always|never|call me|my name)\\b", options: [.regularExpression, .caseInsensitive]) != nil
    }
}

private final class Pane: Slab { override var isFlipped: Bool { true } }

/// One plain list the user can read and change. Saved while typing.
@MainActor
final class MemoryWindow: NSObject, NSWindowDelegate, NSTextViewDelegate {
    private var window: NSWindow?
    private let text = NSTextView()
    func show() {
        if window == nil { build() }
        text.string = Memory.facts.joined(separator: "\n")
        NSApp.activate(ignoringOtherApps: true); window?.makeKeyAndOrderFront(nil); window?.orderFrontRegardless(); window?.makeFirstResponder(text)
    }
    @discardableResult
    func build(sample: String? = nil) -> NSView {
        let W: CGFloat = 440, m: CGFloat = 24, v = Pane(frame: NSRect(x: 0, y: 0, width: 440, height: 380)); v.kind = .paper
        func label(_ s: String, _ f: NSFont, _ c: NSColor, _ y: CGFloat, _ h: CGFloat) { let l = NSTextField(wrappingLabelWithString: s); l.font = f; l.textColor = c; l.isSelectable = false; l.frame = NSRect(x: m - 2, y: y, width: W - m * 2 + 4, height: h); v.addSubview(l) }
        label("Memory", Style.serif(25, .medium), Style.ink, 10, 32)
        label("What Alice knows about you, one thing per line. Say \u{201C}remember that\u{2026}\u{201D} or type here.", Style.sans(13), Style.soft, 46, 36)
        let box = Slab(.card, 10, NSRect(x: m, y: 92, width: W - m * 2, height: 226)); v.addSubview(box)
        let s = NSScrollView(frame: NSRect(x: 2, y: 2, width: box.frame.width - 4, height: 222)); s.drawsBackground = false; s.hasVerticalScroller = true; s.autohidesScrollers = true; s.borderType = .noBorder
        text.frame = NSRect(x: 0, y: 0, width: box.frame.width - 4, height: 222); text.isVerticallyResizable = true; text.autoresizingMask = [.width]; text.textContainer?.widthTracksTextView = true
        let para = NSMutableParagraphStyle(); para.paragraphSpacing = 7
        text.drawsBackground = false; text.isRichText = false; text.font = Style.sans(14); text.textColor = Style.ink; text.insertionPointColor = Style.clay; text.defaultParagraphStyle = para; text.typingAttributes = [.font: Style.sans(14), .foregroundColor: Style.ink, .paragraphStyle: para]
        text.textContainerInset = NSSize(width: 8, height: 10); text.delegate = self; text.setAccessibilityLabel("What Alice remembers"); s.documentView = text; box.addSubview(s)
        label("Saved on this Mac and sent to Claude with what you ask. Passwords and card numbers aren\u{2019}t kept.", Style.sans(12), Style.soft, 330, 34)
        let w = NSWindow(contentRect: v.frame, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        w.title = "Memory"; w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.backgroundColor = Style.paper; w.isReleasedWhenClosed = false; w.delegate = self; w.level = .floating; w.collectionBehavior = [.moveToActiveSpace]
        w.contentView = v; w.center(); window = w
        if let sample { text.string = sample }
        return v
    }
    func textDidChange(_ n: Notification) { Memory.facts = text.string.components(separatedBy: "\n").filter { !Memory.isSecret($0) } }
}
