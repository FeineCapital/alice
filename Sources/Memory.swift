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

    /// Read from disk once. Every word that is heard gets checked against it.
    private static var kept: [String]?
    private static var names: [String] = []

    static var facts: [String] {
        get {
            if let kept { return kept }
            let l = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            kept = l; names = terms(l); return l
        }
        set {
            defer { kept = nil }
            let t = newValue.map { String($0.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(240)) }.filter { !$0.isEmpty }.prefix(most).joined(separator: "\n")
            try? Data(t.utf8).write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }
    static func add(_ s: String) throws {
        var t = s.replacingOccurrences(of: "^\\s*(?:please )?(?:remember|memorize)(?: that| this)?\\s*[:,]?\\s+", with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: CharacterSet(charactersIn: " .,:\n")); t = t.prefix(1).uppercased() + t.dropFirst()
        guard t.count > 2 else { throw Failure("Remember what?") }
        guard !isSecret(t) else { throw Failure("I don't keep passwords or card numbers.") }
        var all = facts
        if all.contains(where: { $0.lowercased() == t.lowercased() }) { return }
        guard all.count < most else { throw Failure("My memory is full. Take something out in settings.") }
        all.append(t); facts = all
        guard facts.contains(String(t.prefix(240)).trimmingCharacters(in: .whitespaces)) else { throw Failure("I couldn't save that. Try again.") }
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
    /// For logs and bug reports: a sentence with a password or card number in it is left out whole.
    static func clean(_ s: String) -> String { isSecret(s) ? "(left out, it had something private in it)" : s }
    /// The user's own names for things: "the chat" in "The chat means #general".
    static func terms(_ l: [String]) -> [String] {
        l.compactMap { f in
            guard let r = f.range(of: " (?:means|is short for|stands for|refers to) ", options: [.regularExpression, .caseInsensitive]) else { return nil }
            let t = plain(String(f[..<r.lowerBound])); return t.count > 1 ? t : nil
        }
    }
    private static func plain(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " .,!?\"'\u{201C}\u{201D}\u{2018}")) }
    /// Words too common to say what a command is about.
    private static let dull: Set<String> = ["open", "go", "to", "the", "a", "an", "my", "me", "up", "on", "in", "at", "of", "it", "this", "that", "is", "are", "and", "or", "please", "for", "with", "from", "now", "get", "show", "pull", "take", "hop", "head", "over", "onto", "into", "bring", "switch", "launch", "start", "load", "visit", "check", "look", "some", "new", "one", "i", "you", "your", "alice", "hey", "can", "could", "would", "want", "need", "do", "does", "turn", "set", "make", "put", "page", "tab", "app", "website", "site", "what", "what's", "whats", "how", "play", "search", "find", "close", "quit", "not", "no", "be", "will", "just", "only", "when", "if", "tell", "say", "mean", "remember", "like", "love", "care", "prefer",
                                           "have", "has", "had", "should", "shouldn't", "something", "about", "thing", "own", "opened", "save", "don't", "i'm", "way", "much", "many", "time"]
    /// What a command does. A saved rule with "always" or "every" is about all commands of that kind.
    private static let kinds: Set<String> = ["open", "play", "search", "find", "check", "close", "message", "text", "note", "turn", "reply", "repost", "like", "save"]
    private static let brands: [(full: String, rest: String)] = Mac.sites.keys.filter { $0.contains(" ") }.map { ($0, $0.components(separatedBy: " ").dropFirst().joined(separator: " ")) }
    private static func words(_ s: String) -> [String] {
        plain(s).components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'#")).inverted).filter { !$0.isEmpty }
            .map { w in let t = w.hasSuffix("'s") ? String(w.dropLast(2)) : w; return t.count > 3 && t.hasSuffix("s") && !t.hasSuffix("ss") ? String(t.dropLast()) : t }
    }
    /// The site that one of their rules names for a plain word, such as google calendar for calendar. Nil when it isn't clear.
    static func means(_ word: String) -> String? {
        guard word.count > 3 else { return nil }
        let hits = Set(facts.flatMap { f -> [String] in
            let t = plain(f)
            return Mac.sites.keys.filter { n in
                let w = n.split(separator: " ").map(String.init)
                return w.count > 1 && w.last == word && t.range(of: "\\b" + NSRegularExpression.escapedPattern(for: n) + "\\b", options: .regularExpression) != nil
                    && t.range(of: "\\b(?:not|never|don't|dont|instead of|stop|except)\\b", options: .regularExpression) == nil
            }
        })
        // Another rule about the same thing: Claude weighs them
        guard hits.count == 1, let n = hits.first, facts.allSatisfy({ let t = plain($0); return t.range(of: "\\b" + word + "\\b", options: .regularExpression) == nil || t.contains(n) }) else { return nil }
        return n
    }
    /// True when something the user saved touches this command, so the saved words decide and not the quick meaning.
    static func needed(for said: String) -> Bool {
        let all = facts
        guard !all.isEmpty else { return false }
        let s = plain(said)
        if s.range(of: "\\b(?:something|anything|music|songs?|stuff|videos?)\\b.*\\bi(?:'d|'ll|'m)?\\b|\\b(?:my|the) (?:usual|favou?rites?)\\b", options: .regularExpression) != nil { return true }
        if names.contains(where: { s.range(of: "(?<![a-z0-9])" + NSRegularExpression.escapedPattern(for: $0) + "(?![a-z0-9])", options: .regularExpression) != nil }) { return true }
        let mine = Set(words(s)), about = mine.subtracting(dull), does = mine.intersection(kinds)
        return all.contains { f in
            // A rule about Google Calendar isn't one about everything with Google in its name
            let w = Set(words(brands.reduce(plain(f)) { $0.replacingOccurrences(of: $1.full, with: $1.rest) }))
            if !about.isDisjoint(with: w) { return true }
            return !does.isDisjoint(with: w) && !w.isDisjoint(with: ["alway", "never", "every", "any", "anything", "everything", "whenever", "all"])
        }
    }

    // What Claude made of a command, given what is saved. The next time it runs right away, until the saved list changes.
    private static let store = UserDefaults.standard
    private static var stamp: String { facts.joined(separator: "\n") }
    static func learned(_ said: String) -> (tool: String, input: [String: Any])? {
        guard store.string(forKey: "learnedFrom") == stamp, let j = (store.dictionary(forKey: "learned") as? [String: String])?[plain(said)],
              let o = (try? JSONSerialization.jsonObject(with: Data(j.utf8))) as? [String: Any], let t = o["tool"] as? String, let i = o["input"] as? [String: Any] else { return nil }
        return (t, i)
    }
    /// Only for opening things. Nothing that sends, writes or should be different every time.
    static func learn(_ said: String, _ tool: String, _ input: [String: Any]) {
        let act = input["action"] as? String ?? ""
        guard tool == "open_app" || tool == "chrome" && act == "open" || tool == "site" && input["site"] as? String == "discord" && act == "open", needed(for: said), said.split(separator: " ").count <= 10,
              let d = try? JSONSerialization.data(withJSONObject: ["tool": tool, "input": input]) else { return }
        var all = store.string(forKey: "learnedFrom") == stamp ? store.dictionary(forKey: "learned") as? [String: String] ?? [:] : [:]
        if all.count > 80 { all = [:] }
        all[plain(said)] = String(decoding: d, as: UTF8.self)
        store.set(all, forKey: "learned"); store.set(stamp, forKey: "learnedFrom")
    }
    /// Most of the words that matter were the user's own, lately.
    static func fromUser(_ fact: String, _ said: [String]) -> Bool {
        let w = Set(words(fact)).subtracting(dull).filter { $0.count > 2 && !["user", "they", "their", "want", "wants", "always", "never", "when", "means", "mean", "say", "says", "refers", "asked", "should", "prefer", "like"].contains($0) }
        let own = Set(said.flatMap(words)); return w.isEmpty || w.filter(own.contains).count * 10 >= w.count * 6
    }
}

/// A white brain on Alice's clay dot.
private final class BrainDot: NSView {
    override func draw(_ r: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.addPath(Style.blob(bounds)); g.setFillColor(Style.clay.cgColor); g.fillPath()
        let c = NSImage.SymbolConfiguration(pointSize: bounds.width * 0.5, weight: .medium).applying(.init(paletteColors: [Style.white]))
        guard let i = NSImage(systemSymbolName: "brain", accessibilityDescription: nil)?.withSymbolConfiguration(c) else { return }
        i.draw(in: NSRect(x: bounds.midX - i.size.width / 2, y: bounds.midY - i.size.height / 2, width: i.size.width, height: i.size.height))
    }
}

private final class Pane: Slab { override var isFlipped: Bool { true } }

/// One of her notes: the day, the words, and a way to take it out.
private final class NoteRow: NSView {
    private let id: Int
    override var isFlipped: Bool { true }
    init(_ n: Notes.Note, width w: CGFloat) {
        id = n.id; super.init(frame: .zero)
        let t = NSTextField(wrappingLabelWithString: n.text); t.font = Style.sans(14); t.textColor = Style.ink; t.isSelectable = true
        let h = t.sizeThatFits(NSSize(width: w - 14 - 40, height: 1000)).height.rounded(.up); t.frame = NSRect(x: 12, y: 9, width: w - 14 - 40, height: h)
        let d = NSTextField(labelWithString: Notes.day(n.said) + (n.until.map { "  \u{00B7}  until " + Notes.day($0) } ?? "")); d.font = Style.sans(12); d.textColor = Style.soft; d.frame = NSRect(x: 12, y: 11 + h, width: w - 60, height: 16)
        let x = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Delete this note")!.withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))!, target: self, action: #selector(gone))
        x.isBordered = false; x.contentTintColor = Style.soft; x.toolTip = "Delete this note"; x.setAccessibilityLabel("Delete the note: \(n.text)"); x.frame = NSRect(x: w - 36, y: 7, width: 24, height: 24)
        for v in [t, d, x] { addSubview(v) }
        frame = NSRect(x: 0, y: 0, width: w, height: h + 36)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func gone() { Notes.remove(id) }
    override func draw(_ r: NSRect) { Style.line.setFill(); NSRect(x: 12, y: bounds.height - 1, width: bounds.width - 24, height: 1).fill() }
}
private final class Stack: NSView { override var isFlipped: Bool { true } }

/// What she knows: the notes she keeps by herself, and the user's standing orders, which can be typed here.
@MainActor
final class MemoryWindow: NSObject, NSWindowDelegate, NSTextViewDelegate {
    private var window: NSWindow?
    private let text = NSTextView(), list = Stack(), none = NSTextField(wrappingLabelWithString: "Nothing yet. Tell her about your day and she\u{2019}ll keep what matters.")
    private var scroll: NSScrollView?
    func show() {
        if window == nil { build() }
        reload()
        NSApp.activate(ignoringOtherApps: true); window?.makeKeyAndOrderFront(nil); window?.orderFrontRegardless()
    }
    /// Something was added or taken out while the window is open.
    func reload() {
        guard window != nil else { return }
        let t = Memory.facts.joined(separator: "\n"); if text.string != t, window?.firstResponder !== text { text.string = t }
        fill(Notes.all)
    }
    private func fill(_ notes: [Notes.Note]) {
        guard let s = scroll else { return }
        list.subviews.forEach { $0.removeFromSuperview() }
        var y: CGFloat = 0; let w = s.contentSize.width
        for n in notes.reversed() { let r = NoteRow(n, width: w); r.setFrameOrigin(NSPoint(x: 0, y: y)); list.addSubview(r); y += r.frame.height }      // the newest first
        list.frame = NSRect(x: 0, y: 0, width: w, height: max(y, s.contentSize.height)); none.isHidden = !notes.isEmpty
    }
    @discardableResult
    func build(sample: String? = nil, notes: [Notes.Note]? = nil) -> NSView {
        let W: CGFloat = 460, m: CGFloat = 24, H: CGFloat = 610, v = Pane(frame: NSRect(x: 0, y: 0, width: W, height: H)); v.kind = .paper
        func label(_ s: String, _ f: NSFont, _ c: NSColor, _ y: CGFloat, _ h: CGFloat) { let l = NSTextField(wrappingLabelWithString: s); l.font = f; l.textColor = c; l.isSelectable = false; l.frame = NSRect(x: m - 2, y: y, width: W - m * 2 + 4, height: h); v.addSubview(l) }
        func box(_ y: CGFloat, _ h: CGFloat, _ doc: NSView) -> NSScrollView {
            let b = Slab(.card, 10, NSRect(x: m, y: y, width: W - m * 2, height: h)); v.addSubview(b)
            let s = NSScrollView(frame: NSRect(x: 2, y: 2, width: b.frame.width - 4, height: h - 4)); s.drawsBackground = false; s.hasVerticalScroller = true; s.autohidesScrollers = true; s.scrollerStyle = .overlay; s.borderType = .noBorder
            s.documentView = doc; b.addSubview(s); return s
        }
        v.addSubview(BrainDot(frame: NSRect(x: m, y: 6, width: 38, height: 38)))
        let t = NSTextField(labelWithString: "Memory"); t.font = Style.serif(25, .medium); t.textColor = Style.ink; t.frame = NSRect(x: m + 48, y: 9, width: 200, height: 32); v.addSubview(t)
        label("Her notes", Style.sans(15, .medium), Style.ink, 58, 20)
        label("What she picked up from you, by herself.", Style.sans(13), Style.soft, 78, 18)
        list.frame = NSRect(x: 0, y: 0, width: W - m * 2 - 4, height: 240); scroll = box(104, 244, list)
        none.font = Style.sans(14); none.textColor = Style.soft; none.isSelectable = false; none.frame = NSRect(x: m + 14, y: 116, width: W - m * 2 - 28, height: 40); v.addSubview(none)
        label("Your standing orders", Style.sans(15, .medium), Style.ink, 366, 20)
        label("How you want things done, one per line. Type here, or just tell her.", Style.sans(13), Style.soft, 386, 18)
        text.frame = NSRect(x: 0, y: 0, width: W - m * 2 - 4, height: 116); text.isVerticallyResizable = true; text.autoresizingMask = [.width]; text.textContainer?.widthTracksTextView = true
        let para = NSMutableParagraphStyle(); para.paragraphSpacing = 7
        text.drawsBackground = false; text.isRichText = false; text.font = Style.sans(14); text.textColor = Style.ink; text.insertionPointColor = Style.clay; text.defaultParagraphStyle = para; text.typingAttributes = [.font: Style.sans(14), .foregroundColor: Style.ink, .paragraphStyle: para]
        text.textContainerInset = NSSize(width: 8, height: 10); text.delegate = self; text.setAccessibilityLabel("Standing orders"); _ = box(412, 120, text)
        label("Both stay on this Mac and go to Claude with what you ask. Passwords, codes and card numbers are never kept.", Style.sans(12), Style.soft, 546, 34)
        let w = NSWindow(contentRect: v.frame, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        w.title = "Memory"; w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.backgroundColor = Style.paper; w.isReleasedWhenClosed = false; w.delegate = self; w.level = .floating; w.collectionBehavior = [.moveToActiveSpace]
        w.contentView = v; w.center(); window = w
        if let sample { text.string = sample }
        if let notes { fill(notes) }
        return v
    }
    func textDidChange(_ n: Notification) { Memory.facts = text.string.components(separatedBy: "\n").filter { !Memory.isSecret($0) } }
}
