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
    /// What counts as a rule. "You should have opened a new tab" and "when I meant the homepage" were about one moment, and following them later goes wrong.
    static var rules: [String] { facts.filter(lasting) }
    static func lasting(_ s: String) -> Bool { plain(s).range(of: "^(?:no,? |but )?(?:you|she|it|that) (?:should|could|shouldn't|didn't|did|was|were|wasn't|had)\\b|^when i (?:meant|said|asked|told)\\b|^i (?:meant|said)\\b", options: .regularExpression) == nil }
    static func add(_ s: String) throws {
        var t = s.replacingOccurrences(of: "^\\s*(?:please )?(?:remember|memorize)(?: that| this)?\\s*[:,]?\\s+", with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: CharacterSet(charactersIn: " .,:\n")); t = t.prefix(1).uppercased() + t.dropFirst()
        guard t.count > 2 else { throw Failure("Remember what?") }
        guard lasting(t) else { throw Failure("Not kept: that was about just now, not a rule for later.") }
        guard !isSecret(t) else { throw Failure("I don't keep passwords or card numbers.") }
        var all = facts
        if all.contains(where: { $0.lowercased() == t.lowercased() }) { return }
        guard all.count < most else { throw Failure("My memory is full. Take something out in my dashboard.") }
        all.append(t); facts = all
        guard facts.contains(String(t.prefix(240)).trimmingCharacters(in: .whitespaces)) else { throw Failure("I couldn't save that. Try again.") }
    }
    /// Takes out what matches every word that matters. Nothing is taken out when that isn't clear.
    static func drop(_ about: String) throws {
        let hits = matches(about, facts)
        guard hits.count == 1 else { throw Failure(hits.isEmpty ? "I don't have anything about that." : "That fits \(hits.count) things. Take it out in my dashboard.") }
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
        let hits = Set(rules.flatMap { f -> [String] in
            let t = plain(f)
            return Mac.sites.keys.filter { n in
                let w = n.split(separator: " ").map(String.init)
                return w.count > 1 && w.last == word && t.range(of: "\\b" + NSRegularExpression.escapedPattern(for: n) + "\\b", options: .regularExpression) != nil
                    && t.range(of: "\\b(?:not|never|don't|dont|instead of|stop|except)\\b", options: .regularExpression) == nil
            }
        })
        // Another rule about the same thing: Claude weighs them
        guard hits.count == 1, let n = hits.first, rules.allSatisfy({ let t = plain($0); return t.range(of: "\\b" + word + "\\b", options: .regularExpression) == nil || t.contains(n) }) else { return nil }
        return n
    }
    /// True when something the user saved touches this command, so the saved words decide and not the quick meaning.
    static func needed(for said: String) -> Bool {
        let all = rules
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

/// What she knows: the notes she keeps by herself, and the user's standing orders, which can be typed here. Two cards in the dashboard.
@MainActor
final class MemoryCards: NSObject, NSTextViewDelegate {
    private let text = NSTextView(), list = Stack(), none = NSTextField(wrappingLabelWithString: "Nothing yet. Tell her about your day and she\u{2019}ll keep what matters."), like = NSTextField(labelWithString: "Like: when I say calendar, I mean Google Calendar")
    private var scroll: NSScrollView?
    private func card(_ size: NSSize, _ doc: NSView) -> (Slab, NSScrollView) {
        let b = Slab(.card, 12, NSRect(origin: .zero, size: size)), s = NSScrollView(frame: b.bounds.insetBy(dx: 2, dy: 2))
        s.slim()
        doc.frame = NSRect(origin: .zero, size: s.contentSize); s.documentView = doc; b.addSubview(s); return (b, s)
    }
    /// Her notes, the newest first.
    func notes(_ size: NSSize) -> NSView {
        let (b, s) = card(size, list); scroll = s
        none.font = Style.sans(14); none.textColor = Style.soft; none.isSelectable = false; none.frame = NSRect(x: 14, y: size.height - 52, width: size.width - 28, height: 40); b.addSubview(none)
        fill(Notes.all); return b
    }
    /// How they want things done, one line each.
    func orders(_ size: NSSize) -> NSView {
        let b = card(size, text).0, para = NSMutableParagraphStyle(); para.paragraphSpacing = 7
        // Shows what goes here until something does. A click goes through it to the text.
        like.font = Style.sans(14); like.textColor = Style.soft; like.frame = NSRect(x: 13, y: size.height - 31, width: size.width - 26, height: 18); b.addSubview(like, positioned: .below, relativeTo: nil); like.isHidden = !text.string.isEmpty
        text.isVerticallyResizable = true; text.autoresizingMask = [.width]; text.textContainer?.widthTracksTextView = true
        text.drawsBackground = false; text.isRichText = false; text.font = Style.sans(14); text.textColor = Style.ink; text.insertionPointColor = Style.clay; text.defaultParagraphStyle = para; text.typingAttributes = [.font: Style.sans(14), .foregroundColor: Style.ink, .paragraphStyle: para]
        text.textContainerInset = NSSize(width: 8, height: 11); text.delegate = self; text.setAccessibilityLabel("Standing orders")
        return b
    }
    /// Something was added or taken out.
    func reload() {
        guard scroll != nil else { return }
        let t = Memory.facts.joined(separator: "\n"); if text.string != t, text.window == nil || text.window?.firstResponder !== text { text.string = t }
        like.isHidden = !text.string.isEmpty; fill(Notes.all)
    }
    private func fill(_ notes: [Notes.Note]) {
        guard let s = scroll else { return }
        list.subviews.forEach { $0.removeFromSuperview() }
        var y: CGFloat = 0; let w = s.contentSize.width
        for n in notes.reversed() { let r = NoteRow(n, width: w); r.setFrameOrigin(NSPoint(x: 0, y: y)); list.addSubview(r); y += r.frame.height }
        list.frame = NSRect(x: 0, y: 0, width: w, height: max(y, s.contentSize.height)); none.isHidden = !notes.isEmpty
    }
    func textDidChange(_ n: Notification) { like.isHidden = !text.string.isEmpty; Memory.facts = text.string.components(separatedBy: "\n").filter { !Memory.isSecret($0) } }
    #if TESTCLI
    func pretend(_ orders: String, _ notes: [Notes.Note]) { text.string = orders; like.isHidden = !orders.isEmpty; fill(notes) }
    #endif
}
