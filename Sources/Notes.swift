import Foundation

/// What Alice noted down by herself while the user was talking, the way a friend remembers things. One file on this Mac.
/// Apart from Memory, which holds the user's standing orders. Only the user's own words ever get to the note taker,
/// so nothing from a page, an email or a chat can end up in here.
enum Notes {
    struct Note: Codable, Equatable { var id: Int, text: String, said: String, until: String? }      // days as 2026-12-26
    private struct Kept: Codable { var next = 1, notes: [Note] = [], nudged: [String: String] = [:] }
    /// Tests can live on another day.
    static var now: () -> Date = { Date() }
    static let most = 400

    private static let file: URL = {
        #if TESTCLI
        let d = URL(fileURLWithPath: NSTemporaryDirectory() + "alice-test-notes-\(ProcessInfo.processInfo.processIdentifier)")
        #else
        let d = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Alice")
        #endif
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return d.appendingPathComponent("notes.json")
    }()
    private static var loaded: Kept?
    private static var kept: Kept {
        get { if let loaded { return loaded }; let k = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } ?? Kept(); loaded = k; return k }
        set {
            loaded = newValue; let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let d = try? e.encode(newValue) else { return }
            try? d.write(to: file, options: .atomic); try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }
    /// Something was added, changed or taken out.
    static var onChange: (() -> Void)?
    static var all: [Note] { kept.notes }
    static func remove(_ id: Int) { kept.notes.removeAll { $0.id == id }; onChange?() }
    static func clear() { kept = Kept(next: kept.next); told = []; onChange?() }
    /// The ones that hold every word that matters.
    static func about(_ words: String) -> [Note] { let hits = Set(Memory.matches(words, all.map(\.text))); return all.filter { hits.contains($0.text) } }

    // MARK: days

    private static func style(_ f: String) -> DateFormatter { let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = f; return d }
    private static let iso = style("yyyy-MM-dd"), short = style("MMM d"), long = style("MMM d, yyyy")
    static func day(_ s: String) -> String { iso.date(from: s).map { (Calendar.current.isDate($0, equalTo: now(), toGranularity: .year) ? short : long).string(from: $0) } ?? s }
    private static func left(_ n: Note) -> Int? {
        guard let u = n.until.flatMap(iso.date) else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now()), to: Calendar.current.startOfDay(for: u)).day
    }
    /// "2027-01-25", or "+30" for so many days from today.
    private static func last(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if s.hasPrefix("+"), let n = Int(s.dropFirst()), (0...4000).contains(n) { return Calendar.current.date(byAdding: .day, value: n, to: now()).map(iso.string) }
        return iso.date(from: s).map(iso.string)
    }
    static func line(_ n: Note) -> String { "\(day(n.said)): \(n.text)" + (n.until.map { " (until \(day($0)))" } ?? "") }

    // MARK: what Claude gets to see

    private static var told: Set<Int> = []
    private static let skip: Set<String> = ["the", "and", "for", "with", "that", "this", "what", "when", "where", "who", "how", "you", "your", "they", "their", "them", "have", "has", "had", "are", "was", "were", "can", "could", "would", "should", "about", "just", "like", "know", "tell", "open", "show", "did", "does", "don't", "it's", "i'm", "get", "got", "from", "into", "some", "want", "need", "think", "really", "going", "today", "there", "here", "then", "than", "been", "will", "not", "but", "all", "any", "one", "two", "now", "time", "day"]
    private static func words(_ s: String) -> Set<String> {
        Set(s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'")).inverted)
            .map { w in let t = w.hasSuffix("'s") ? String(w.dropLast(2)) : w; return t.count > 3 && t.hasSuffix("s") && !t.hasSuffix("ss") ? String(t.dropLast()) : t }.filter { $0.count > 2 && !skip.contains($0) })
    }
    /// The notes that go along with a request. All of them when a conversation starts, or the ones that matter once there are many.
    static func told(_ said: String, fresh: Bool) -> String {
        if fresh { told = [] }
        let live = all.filter { (left($0) ?? 0) >= -3 }; guard !live.isEmpty else { return "" }
        let w = words(said), hits = live.filter { !words($0.text).isDisjoint(with: w) }
        let soon = live.filter { (0...7).contains(left($0) ?? 99) }
        let picked = !fresh ? hits.suffix(12) : live.count <= 40 ? live[...] : (hits.suffix(15) + soon + live.suffix(20))[...]
        var out: [String] = []
        for n in picked where told.insert(n.id).inserted { out.append("- " + line(n)) }
        var t = out.isEmpty ? "" : "\n\n[Your own notes about them, with the day they said it:\n\(out.joined(separator: "\n"))]"
        // Something about to run out comes up once a day at most, and not in the conversation in which they said it
        let today = iso.string(from: now()), due = soon.filter { fresh && $0.said != today && kept.nudged["\($0.id)"] != today }
        if !due.isEmpty {
            for n in due { kept.nudged["\(n.id)"] = today }
            t += "\n\n[Coming up: " + due.map { "\($0.text) \(left($0) == 0 ? "Last day is today" : "Last day is \(day($0.until!)), in \(left($0)!) day\(left($0) == 1 ? "" : "s")")." }.joined(separator: " ") + " Bring it up in your answer now, in a few natural words, also when they only asked you to do something.]"
        }
        return t
    }

    // MARK: taking notes

    /// Passwords, codes and numbers of cards or accounts are never noted, and a sentence with one isn't even looked at.
    static func isPrivate(_ s: String) -> Bool {
        Memory.isSecret(s) || s.range(of: "\\b(?:pin|otp|cvc|security number|account number|licen[sc]e number|passport number|combination (?:is|to|for|lock)|login|log-in)\\b|\\b(?:door|gate|alarm|garage|access|entry|safe|lock|locker|verification|security|backup|pass|unlock|sign-?in|2fa|confirmation|two-?factor) ?codes?\\b|\\bcodes? (?:is|are|was|for)\\b|\\d{3,}.{0,20}\\b(?<!zip |area |postal |promo |discount |dress |error )codes?\\b", options: [.regularExpression, .caseInsensitive]) != nil
            || s.range(of: "(?:\\d[ -]?){9,}", options: .regularExpression) != nil
    }
    private static var held: [String] = [], asking = false
    /// Words that could hold something about their life. Plain commands and passing remarks don't cost a request.
    private static func maybe(_ s: String) -> Bool {
        s.split(separator: " ").count > 2 && s.range(of: "\\b(?:i|i'm|i've|i'll|i'd|im|my|mine|me|we|we're|we've|we'll|our|us|he|she|his|her|he's|she's|they|their)\\b", options: [.regularExpression, .caseInsensitive]) != nil
    }
    /// Something the user said to her, once it has been dealt with. `after`: the question of hers it answered, when nothing from outside could be in it.
    static func heard(_ said: String, after question: String?, did: [(tool: String, input: [String: Any])] = []) {
        let s = said.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\n", with: " ")
        guard !isPrivate(s), question != nil || maybe(s) || did.count > 1 else { return }
        // A sentence that went on after a pause comes again as a whole
        held.removeAll { s.contains($0) }
        held = (held + [(question.map { "(You had asked: \($0)) " } ?? "") + String(s.prefix(700)) + how(did)]).suffix(8)
    }
    static func dropHeld() { held = [] }
    /// Which way she did it. Only names of sites and apps she knows, never words from a page.
    private static func how(_ did: [(tool: String, input: [String: Any])]) -> String {
        var out: [String] = []
        for d in did { let t = ((d.input["target"] ?? d.input["site"]) as? String ?? "").lowercased(), n = d.tool == "open_app" ? (d.input["name"] as? String ?? "").filter { $0.isLetter || $0 == " " } : Mac.sites[t] != nil ? t : ""; let w = n.isEmpty ? d.tool : "\(d.tool) \(n.prefix(30))"; if out.last != w { out.append(w) } }
        return out.isEmpty ? "" : " (You did this for them, in \(did.count) steps: \(out.prefix(10).joined(separator: ", ")))"
    }

    static let model = "claude-haiku-5-5"
    private static let guide = """
    You are the private memory of a voice assistant. You get what one person just said to it, in their own words, and the notes you have about them. Decide what a good friend would still want to know in a few weeks: people and who they are to them, plans, purchases, dates, deadlines, things that run out, places, work, health, likes and dislikes, what is going on in their life. Speech recognition makes small mistakes, so fix obvious ones.
    Learn how they like things done, too. When it will hold for the next time, note it for that kind of thing and never for one page or one day: what they always want taken care of, what they corrected and how they want it instead, what they chose when there was a choice, what they mean by a word. "When looking for a place to stay, gives city, dates and guests and wants all of it filled in." "By the chat they mean their stream's chat." When you learn more about something you have, change that note and don't add another one like it.
    Leave every list empty for a plain one-off command, questions, jokes, guesses, passing remarks and things you already have.
    add: new things, one fact per note, only what they said and nothing you concluded. Short and plain, starting without a subject, and "their" for the person: "Brother Sam is allergic to peanuts." "Works at their uncle's bakery." Put real dates in place of words such as tomorrow or next Friday, counted from today.
    until: only for something that runs out or happens on a day: its last day as 2027-01-25, or as +30 for 30 days from today. A purchase, a person, a preference, a birthday or anything else that stays true has null. So "bought a road bike and got a free 60 day tune-up" is two notes: "Bought a road bike." with null, and "Has a free tune-up from the bike shop." with +60.
    change: when something you have moved, turned out differently or got more precise, give the whole new text for that id instead of adding another one. drop: ids of notes that are over or that they took back.
    Never note passwords, PINs, codes, card or account numbers or ID numbers.
    """
    private static let shape: [String: Any] = {
        func obj(_ p: [String: Any]) -> [String: Any] { ["type": "object", "properties": p, "required": Array(p.keys).sorted(), "additionalProperties": false] }
        let text: [String: Any] = ["type": "string"], until: [String: Any] = ["type": ["string", "null"]]
        return obj(["add": ["type": "array", "items": obj(["text": text, "until": until])], "change": ["type": "array", "items": obj(["id": ["type": "integer"], "text": text, "until": until])], "drop": ["type": "array", "items": ["type": "integer"]]])
    }()
    private struct Wants: Decodable { struct New: Decodable { let text: String, until: String? }; struct Fix: Decodable { let id: Int, text: String, until: String? }; let add: [New], change: [Fix], drop: [Int] }

    /// Looks through what was said since the last time. Runs after she has answered, so it never holds anything up.
    @MainActor static func take(_ brain: Brain) async {
        guard !held.isEmpty, !asking else { return }
        asking = true; defer { asking = false }
        let said = held; held = []
        let near = all.filter { (left($0) ?? 0) >= -30 }.suffix(120)
        let ask = "Today is \(style("EEEE, MMMM d, yyyy").string(from: now())).\n\nYour notes:\n\(near.isEmpty ? "(none yet)" : near.map { "[\($0.id)] " + line($0) }.joined(separator: "\n"))\n\nKept elsewhere, don't note these again:\n\(Memory.facts.isEmpty ? "(nothing)" : Memory.facts.joined(separator: "\n"))\n\nThey just said:\n\(said.map { "- " + $0 }.joined(separator: "\n"))"
        guard let r = try? await brain.post(["model": model, "max_tokens": 3000, "output_config": ["effort": "low", "format": ["type": "json_schema", "schema": shape]], "system": guide, "messages": [["role": "user", "content": ask]]], timeout: 30),
              let t = (r["content"] as? [[String: Any]])?.last(where: { $0["type"] as? String == "text" })?["text"] as? String, let w = try? JSONDecoder().decode(Wants.self, from: Data(t.utf8)) else {
            held = (said + held).suffix(8); Log.action("notes: not now, trying again later"); return      // no internet, for one
        }
        put(w)
    }
    private static func put(_ w: Wants) {
        var k = kept; let today = iso.string(from: now()); var n = (0, 0, 0)
        func clean(_ s: String) -> String? { let t = s.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces); return t.count < 4 || isPrivate(t) ? nil : String(t.prefix(300)) }
        for d in w.drop where k.notes.contains(where: { $0.id == d }) { k.notes.removeAll { $0.id == d }; n.2 += 1 }
        for c in w.change { if let i = k.notes.firstIndex(where: { $0.id == c.id }), let t = clean(c.text) { k.notes[i] = Note(id: c.id, text: t, said: today, until: last(c.until)); k.nudged["\(c.id)"] = nil; told.remove(c.id); n.1 += 1 } }
        for a in w.add.prefix(12) { if let t = clean(a.text), !k.notes.contains(where: { $0.text.lowercased() == t.lowercased() }) { k.notes.append(Note(id: k.next, text: t, said: today, until: last(a.until))); told.insert(k.next); k.next += 1; n.0 += 1 } }
        guard n != (0, 0, 0) else { return }
        // Full: what ran out long ago goes first, then the oldest
        while k.notes.count > most { k.notes.remove(at: k.notes.indices.min { (left(k.notes[$0]) ?? 9999, k.notes[$0].id) < (left(k.notes[$1]) ?? 9999, k.notes[$1].id) }!) }
        kept = k; Log.action("notes: \(n.0) new, \(n.1) changed, \(n.2) dropped"); onChange?()
    }
    #if TESTCLI
    static func put(_ json: String) { put(try! JSONDecoder().decode(Wants.self, from: Data(json.utf8))) }
    static var waiting: [String] { held }
    #endif
}
