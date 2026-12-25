import Foundation

/// Follows one sentence while it is still being spoken and hands out commands as soon as each one is complete.
/// Every clause starts where the last one ended, so nothing in the middle of a dictated message is ever run.
struct Live {
    private(set) var done: [String] = []
    private(set) var site: String?          // where "search ..." and "play ..." go next
    private var words: [String] = []
    private var used = 0, lastStart = 0
    private var last: Fast.Call?, guessed = false

    init(site: String?) { self.site = site }

    static let verbs: Set<String> = ["open", "go", "search", "play", "find", "pause", "turn", "set", "close", "switch", "text", "send", "message", "show", "click", "scroll", "skip", "mute", "unmute", "like", "make", "take",
                                     "start", "check", "reply", "read", "post", "draft", "write", "tell", "email", "put", "look", "pull", "launch", "quit", "resume", "google", "stop", "full", "fullscreen", "refresh", "reload", "hop", "jump", "head", "visit", "load"]
    private static let joiners: Set<String> = ["and", "then", "also"]
    private static let fillers: [[String]] = ["i would like you to", "i want you to", "i need you to", "i'd like you to", "i want to", "go ahead and", "can you", "could you", "would you", "will you", "hey alice", "all right",
                                              "after that", "real quick", "it's right there", "its right there", "it is right there", "it's right here", "right there", "right here", "let's", "alice", "hey", "okay", "ok", "alright", "um", "uh", "so", "yeah", "please", "now", "just", "and", "then", "also", "for me"].map { $0.components(separatedBy: " ") }

    private static func plain(_ w: String) -> String { w.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: ",.!?;:")) }

    private func skipFiller(_ from: Int) -> Int {
        var i = from
        outer: while i < words.count {
            for f in Self.fillers where i + f.count <= words.count && zip(f, words[i...]).allSatisfy({ $0 == Self.plain($1) }) { i += f.count; continue outer }
            break
        }
        return i
    }
    private func text(_ a: Int, _ b: Int) -> String { words[a..<b].joined(separator: " ") }

    private static let point = try! NSRegularExpression(pattern: "^(?:(?:it's|its|it is|that's) (?:right )?(?:there|here)|right (?:there|here)|(?:it's |its |it is |that's |it should be )?(?:like )?the (?:very )?(?:first|second|third|fourth|fifth|top) (?:one|song|video|result|track|link))\\b")
    /// "it's right there", "it's the first song": the speaker is pointing at a result, so the title ended before this.
    private func pointing(_ i: Int) -> Bool {
        let t = words[i..<min(words.count, i + 7)].map(Self.plain).joined(separator: " ")
        return Self.point.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
    }

    private static func same(_ a: Fast.Call?, _ b: Fast.Call) -> Bool { a.map { $0.tool == b.tool && NSDictionary(dictionary: $0.input).isEqual(to: b.input) } ?? false }

    /// Complete on its own: more words can't change what it means.
    private static func closed(_ c: Fast.Call) -> Bool {
        let a = c.input["action"] as? String ?? ""
        switch c.tool {
        case "open_app", "quit_app", "volume", "timer": return true
        case "chrome": return !((c.input["target"] as? String).map { $0.contains("search?q=") || Mac.searchSite($0) != nil } ?? false)
        case "site": return !["search", "play", "send"].contains(a)
        default: return false
        }
    }
    /// Safe to run on a short breath, before knowing what comes next.
    private static func early(_ c: Fast.Call) -> Bool {
        let a = c.input["action"] as? String ?? ""
        switch c.tool {
        case "open_app", "volume": return true
        case "chrome": return (a == "open" && closed(c)) || a == "new"
        case "site": return ["pause", "notifications", "unread", "likes"].contains(a)
        default: return false
        }
    }

    /// Clear the moment it is said, even while the speaker goes on: a site or an app named in full.
    private static func instant(_ c: Fast.Call) -> Bool {
        if c.tool == "chrome", c.input["action"] as? String == "open", let t = c.input["target"] as? String { return Mac.sites[t] != nil && t.count > 2 && t != "google" }
        if c.tool == "open_app", let n = c.input["name"] as? String { return n.count > 3 && !n.contains("chrome") }
        return false
    }
    /// The command as it stands, before it is certain. Used to get a head start on lookups.
    func guess(_ transcript: String) -> Fast.Call? {
        let w = transcript.split(whereSeparator: \.isWhitespace).map(String.init); guard used < w.count else { return nil }
        var i = used; while i < w.count, Self.joiners.contains(Self.plain(w[i])) || ["please", "just"].contains(Self.plain(w[i])) { i += 1 }
        return i < w.count ? Fast.match(w[i...].joined(separator: " "), site: site, exact: true) : nil
    }

    /// `stable`: a short breath. `settled`: long enough that a known command is surely complete.
    mutating func feed(_ transcript: String, stable: Bool = false, settled: Bool = false, final: Bool = false) -> [Fast.Call] {
        let old = used > 0 && used <= words.count ? Self.plain(words[used - 1]) : nil
        words = transcript.split(whereSeparator: \.isWhitespace).map(String.init)
        used = min(used, words.count)
        // The recognizer can rewrite earlier words. Find the place we had reached again.
        if let old, used > 0, Self.plain(words[used - 1]) != old {
            for d in [1, -1, 2, -2, 3, -3] where used + d >= 1 && used + d <= words.count && Self.plain(words[used + d - 1]) == old { used += d; break }
        }
        // "pause" already ran and "the music" arrived: same command, so those words are used up too.
        if let last, used > lastStart {
            for n in stride(from: min(words.count, lastStart + 9), to: used, by: -1) where Self.same(Fast.match(text(lastStart, n), site: site, exact: true), last) { used = n; break }
        }
        var out: [Fast.Call] = []
        // "play hey", a pause, then "jude": the same request, now complete, so it runs again with all of it.
        if settled || final, let l = last, guessed, used < words.count, !Self.joiners.contains(Self.plain(words[used])), !Self.verbs.contains(Self.plain(words[used])),
           let c = Fast.match(text(lastStart, words.count), site: site, exact: true), c.tool == l.tool, c.input["action"] as? String == l.input["action"] as? String {
            if !done.isEmpty { done[done.count - 1] = text(lastStart, words.count) }
            last = c; used = words.count; return [c]
        }
        while let c = step(stable: stable, settled: settled, final: final) { out.append(c) }
        return out
    }

    private mutating func step(stable: Bool, settled: Bool, final: Bool) -> Fast.Call? {
        let a = skipFiller(used)
        guard a < words.count else { return nil }
        func fire(_ c: Fast.Call, _ end: Int) -> Fast.Call {
            done.append(text(a, end)); guessed = false; last = c; lastStart = a; used = end
            switch c.tool {
            case "open_app", "quit_app": site = nil
            case "chrome": if c.input["action"] as? String == "open" { let t = c.input["target"] as? String ?? ""; site = Mac.searchSite(t) ?? (Mac.searches[t] != nil ? t : nil) ?? (["youtube", "soundcloud", "gmail", "x", "twitter"].contains(t) ? (t == "twitter" ? "x" : t) : nil) }
            case "site": if let s = c.input["site"] as? String, s != "media" { site = s }
            default: break
            }
            return c
        }
        for i in (a + 1)..<max(a + 1, words.count) {
            let w = Self.plain(words[i]), join = Self.joiners.contains(w)
            let points = !join && pointing(i)
            guard join || points || Self.verbs.contains(w) else { continue }
            guard let c = Fast.match(text(a, i), site: site, exact: !final), !["note", "remember", "forget"].contains(c.tool), c.input["action"] as? String != "send" else { continue }
            if points { return fire(c, i) }
            if join {
                var n = i; while n < words.count, Self.joiners.contains(Self.plain(words[n])) { n += 1 }
                let next = skipFiller(n)
                if Self.closed(c) || (next < words.count && Self.verbs.contains(Self.plain(words[next]))) { return fire(c, i) }
            } else if Self.early(c) { return fire(c, i) }
        }
        guard let c = Fast.match(text(a, words.count), site: site, exact: !final) else { return nil }
        if Self.instant(c) || final || stable && Self.early(c) { return fire(c, words.count) }
        if settled, !["note", "my_city", "remember", "forget", "memory"].contains(c.tool), c.input["action"] as? String != "send", !Self.dangling(text(a, words.count)) { let f = fire(c, words.count); guessed = true; return f }
        return nil
    }

    /// What is left for Claude once the sentence is over.
    var rest: String { let a = skipFiller(used); return a < words.count ? text(a, words.count) : "" }

    private static let open = try! NSRegularExpression(pattern: "(?:^|\\s)(?:and|then|also|the|a|an|to|for|my|on|onto|go|play|open(?: up)?|search(?: up)?|find|look up|text|tell|message|email|say|saying|says|called|named|um|uh|(?:search|play|find)(?: up| for)? (?:this|the|a) (?:song|video|track)|.+ play)$", options: .caseInsensitive)
    /// The sentence clearly isn't finished, so give the speaker longer.
    static func dangling(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?"))
        return open.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
    }

    static let updates: Set<String> = ["update", "update now", "update yourself", "update alice", "install the update", "install update", "check for updates", "check for an update", "get the update"]
    static let settings: Set<String> = ["settings", "your settings", "open your settings", "show your settings", "show me your settings", "pull up your settings", "alice settings", "open alice settings", "dashboard", "open dashboard", "open the dashboard", "open your dashboard", "show the dashboard", "show me the dashboard", "pull up the dashboard"]
    /// Shuts the microphone off completely, until the hotkey.
    static let offs: Set<String> = ["turn off", "turn yourself off", "turn off alice", "turn alice off", "turn off now", "turn off the mic", "turn the mic off", "turn off your mic", "turn your mic off", "turn off the microphone", "turn the microphone off", "mic off",
                                    "shut off", "shut yourself off", "shut down", "shut yourself down", "shut down alice", "shut off the mic", "power off", "stop listening", "you can stop listening", "stop listening alice", "you can turn off", "you can turn off now", "go to sleep"]
    /// Ends the conversation; the name still wakes Alice.
    static let goodbyes: Set<String> = ["goodbye", "goodbye alice", "good bye", "bye", "bye alice", "bye bye", "that's all", "that's all for now", "that's it", "that is all", "that'll be all",
                                        "i'm done", "we're done", "you can go", "you can stop", "go away", "thanks that's all", "thank you that's all", "stop alice", "thanks bye"]
    static let stops: Set<String> = ["stop", "cancel", "never mind", "nevermind", "stop it", "stop that", "cancel that", "forget it"]
    static let didIt: Set<String> = ["done", "i did it", "i did", "did it", "all done", "okay done", "it's done", "i'm in", "go ahead"]
    static let goOn: Set<String> = ["continue", "go on", "keep going", "carry on", "resume"]
    static let chatter: Set<String> = ["yeah", "yes", "okay", "ok", "thanks", "thank you", "thanks alice", "thank you alice", "cool", "nice", "perfect", "great", "good", "hmm", "mhm", "oh", "wow", "right", "no", "huh"]
    /// "that's a bug", "report a bug, it opened the wrong tab"
    static func isReport(_ k: String) -> Bool { k.range(of: "^(?:i found |there's |that's |that was |this is |report |log |save )(?:a |the |this |that |another )?(?:small |little |big )?bug\\b", options: .regularExpression) != nil }
    static func isFix(_ k: String, recent: Bool) -> Bool {
        k.range(of: "^(?:try to |go )?(?:fix|repair) (?:the |that |this |your |those )?(?:last )?(?:bugs?|yourself)$|^self fix$", options: .regularExpression) != nil || recent && ["fix it", "fix that", "fix this", "try to fix it"].contains(k)
    }
    static func key(_ s: String) -> String { s.components(separatedBy: " ").map(plain).filter { !$0.isEmpty }.joined(separator: " ") }
}
