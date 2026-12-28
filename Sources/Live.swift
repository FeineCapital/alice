import Foundation

/// Follows one sentence while it is still being spoken and hands out commands as soon as each one is complete.
/// Every clause starts where the last one ended, so nothing in the middle of a dictated message is ever run.
struct Live {
    private(set) var done: [String] = []
    private(set) var site: String?          // where "search ..." and "play ..." go next
    private var words: [String] = []
    private var used = 0, lastStart = 0
    private var last: Fast.Call?, guessed = false

    init(site: String?, app: String? = nil) { self.site = site; self.app = app }
    /// They are somewhere else by now, so "search" and "play" no longer go to the site from before.
    mutating func left() { if done.isEmpty { site = nil } }

    /// Words meant for a text box. They are typed while they are being said.
    struct Dictation { let from: Int, send: Bool, app: String? }
    private(set) var dictation: Dictation?
    /// The app just opened, or in front.
    private(set) var app: String?
    var dictated: [String] { dictation.map { $0.from < words.count ? Array(words[$0.from...]) : [] } ?? [] }
    /// They paused in the middle and went on.
    mutating func carryOn(_ d: Dictation) { dictation = Dictation(from: 0, send: d.send, app: d.app) }

    /// Chats where what is said to them can be typed as it is. "Cloud" is how Claude is often heard.
    static let bots = "claude|cloud|claud|chat ?gpt|gemini|perplexity|grok|copilot"
    private static let chats = "^(?:\(bots)|discord|slack|telegram|whatsapp|microsoft teams|teams|signal|messenger|messages)$"
    static func botName(_ s: String) -> String { s.hasPrefix("cl") ? "claude" : s.replacingOccurrences(of: " ", with: "") }
    private static func has(_ p: String, _ s: String) -> Bool { s.range(of: p, options: .regularExpression) != nil }
    private enum Place { case any, chat, bot }
    private static let leads: [(NSRegularExpression, Place, Bool)] = {
        let noun = "(?:(?:a|an|the|my|this|another) )?(?:(?:quick|new|short|little|long) )?(?:message|text|prompt|reply|response|comment|question)"
        let to = "(?: (?:to|in|into) (?:\(bots)|it|him|her|them|the chat|there|here))?", says = "(?: (?:saying|that says|which says|and say|and tell (?:him|her|it|them)))?"
        let all: [(String, Place, Bool)] = [("(?:type|write|send)(?: out| in| over)? \(noun)\(to)\(says)", .chat, true),
                ("send (\(bots)|it|him|her) \(noun)\(says)", .bot, true),
                ("(?:tell|ask|message|prompt|text)(?: to)? (\(bots)|it|him|her)(?: (?:that|to|saying|and say))?", .bot, true),
                ("(?:say to|write to|send to|type to) (\(bots))(?: (?:that|saying))?", .bot, true),
                ("(?:say|reply|respond|answer)(?: back)?(?: with| saying)?", .chat, true),
                ("(?:type|write)(?: out| in)?(?: the words?)?", .any, false)]
        return all.map { (try! NSRegularExpression(pattern: "^\($0.0)(?= |$)"), $0.1, $0.2) }
    }()
    /// "type ...", "say ...", "tell Claude ...": everything after that is text. Nil while it could still mean something else.
    private func lead(_ a: Int, sure: Bool) -> Dictation? {
        let s = words[a...].map(Self.plain).joined(separator: " "), whole = NSRange(s.startIndex..., in: s), at = app ?? site ?? ""
        for (re, place, send) in Self.leads {
            guard let m = re.firstMatch(in: s, range: whole), let r = Range(m.range, in: s) else { continue }
            let who = m.numberOfRanges > 1 ? Range(m.range(at: 1), in: s).map { String(s[$0]) } : nil, named = who.flatMap { Self.has("^(?:\(Self.bots))$", $0) ? Self.botName($0) : nil }
            if place == .chat, !Self.has(Self.chats, at) { continue }
            if place == .bot, named == nil, !Self.has("^(?:\(Self.bots))$", at) { continue }
            let n = s[r].split(separator: " ").count, rest = s[r.upperBound...].trimmingCharacters(in: .whitespaces), count = words.count - a - n
            // "write a function", "reply that Friday works", "type it in": those need some thought
            if Self.has("^(?:it|that|this|something|anything|stuff|them|those|what i (?:say|said))(?: in| out| up| again)?$", rest) { return nil }
            if send, place == .chat, Self.has("^(?:that|to|about|for|if|asking|telling|explaining|with|of|from|on)\\b", rest) { return nil }
            if !send, Self.has("^(?:(?:a|an|the|my|this|another|some|me)(?: \\w+)?|(?:a|an|the|my) (?:\\w+ )?(?:message|text|prompt|reply|response|email|note|letter|comment|post|tweet)\\b.*)$", rest) { return nil }
            if s.hasPrefix("write"), !send, Self.has("^(?:a|an|the|my|me|some|to|down|about|back|that)\\b", rest) || !Self.has(Self.chats, at) && s.hasPrefix("write") { return nil }
            guard count >= (sure ? 1 : 2) else { return nil }
            return Dictation(from: a + n, send: send, app: named)
        }
        return nil
    }
    /// "tell Claude", "search YouTube for": the place is clear before the rest is, so it opens right then.
    private mutating func there(_ a: Int) -> Fast.Call? {
        let s = words[a...].map(Self.plain).joined(separator: " ").replacingOccurrences(of: "you tube", with: "youtube")
        guard let m = Self.place.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        func g(_ i: Int) -> String? { Range(m.range(at: i), in: s).map { String(s[$0]) } }
        let n = g(1).map(Self.botName) ?? (g(2) ?? g(3) ?? g(4) ?? "").replacingOccurrences(of: "sound cloud", with: "soundcloud")
        guard !opened.contains(n), n != app, n != site, let c = Fast.match("open " + n, exact: true) else { return nil }
        opened.insert(n); if g(1) != nil { app = n; site = nil } else if ["youtube", "soundcloud"].contains(n) { site = n }
        return c
    }
    private var opened: Set<String> = []
    private static let place = try! NSRegularExpression(pattern: "^(?:(?:tell|ask|message|prompt|text|say to|write to|send to|send (?:a |the )?(?:\\w+ )?(?:message|text|prompt|question) to) (\(bots))\\b|(?:search|look|find|check|play|put)(?: up)?(?: for)?(?: me)?(?: (?:a|the|some) (?:songs?|videos?|tracks?))? (?:on|in|through) (?:my )?(youtube|soundcloud|sound cloud|amazon|ebay|walmart|etsy|best buy|reddit|wikipedia)\\b|search (youtube|soundcloud|sound cloud|amazon|ebay|walmart|etsy|best buy|reddit|wikipedia) for\\b|on (youtube|soundcloud|sound cloud) (?:search|look|find|play|put)\\b)")

    /// After "go to the Claude", the word "app" still belongs to the name.
    private func start() -> Int {
        var i = used
        if let l = last, l.tool == "open_app" || l.tool == "chrome", i < words.count, ["app", "website", "desktop"].contains(Self.plain(words[i])) { i += 1 }
        return skipFiller(i)
    }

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
        case "mac": return a != "scroll"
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
        case "mac": return !["scroll", "copy", "save", "paste", "undo", "hide", "quit"].contains(a)
        case "chrome": return (a == "open" && closed(c)) || a == "new"
        case "site": return ["pause", "notifications", "unread", "likes"].contains(a)
        default: return false
        }
    }

    /// Clear the moment it is said, even while the speaker goes on: a site or an app named in full.
    private static func instant(_ c: Fast.Call, _ said: String) -> Bool {
        if c.tool == "chrome", c.input["action"] as? String == "open", let t = c.input["target"] as? String { return Mac.sites[t] != nil && t.count > 2 && t != "google" }
        // "search lofi on YouTube", "play Hey Jude on SoundCloud": naming the place ends it
        if c.tool == "site" || c.tool == "chrome", has(" on (?:soundcloud|sound cloud|youtube|gmail|amazon|ebay|walmart|etsy|best buy|reddit|wikipedia)$", said.lowercased()) { return true }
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
        if dictation != nil { used = words.count; return [] }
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
        while true {
            let a = start()
            if a < words.count, let d = lead(a, sure: settled || final) {
                // "tell Claude ..." from anywhere: there first
                if let n = d.app, n != app, let c = Fast.match("open " + n, exact: true) { out.append(c); site = nil; app = n }
                dictation = d; done.append(text(a, words.count)); used = words.count; break
            }
            if a < words.count, let c = there(a) { out.append(c) }
            guard let c = step(stable: stable, settled: settled, final: final) else { break }
            out.append(c)
        }
        return out
    }

    private mutating func step(stable: Bool, settled: Bool, final: Bool) -> Fast.Call? {
        let a = start()
        guard a < words.count else { return nil }
        func fire(_ c: Fast.Call, _ end: Int) -> Fast.Call {
            done.append(text(a, end)); guessed = false; last = c; lastStart = a; used = end
            switch c.tool {
            case "open_app": site = nil; app = (c.input["name"] as? String)?.lowercased()
            case "quit_app": site = nil; app = nil
            case "chrome": if c.input["action"] as? String == "open" { let t = c.input["target"] as? String ?? ""; app = Self.has(Self.chats, t) ? t : nil; site = Mac.searchSite(t) ?? (Mac.searches[t] != nil ? t : nil) ?? (["youtube", "soundcloud", "gmail", "x", "twitter"].contains(t) ? (t == "twitter" ? "x" : t) : nil) ?? (Mac.sites[t] != nil ? t : nil) }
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
        guard let c = Fast.match(text(a, words.count), site: site, exact: !final) else {
            // The same words as before, which Claude worked out then
            if settled || final, done.isEmpty, !Self.dangling(text(a, words.count)), let h = Habits.find(text(a, words.count)) { Habits.ran(text(a, words.count)); let f = fire(h, words.count); guessed = true; return f }
            return nil
        }
        if Self.instant(c, text(a, words.count)) || final || stable && Self.early(c) { return fire(c, words.count) }
        if settled, !["note", "my_city", "remember", "forget", "memory"].contains(c.tool), c.input["action"] as? String != "send", !Self.dangling(text(a, words.count)) { let f = fire(c, words.count); guessed = true; return f }
        return nil
    }

    /// What is left for Claude once the sentence is over.
    var rest: String { let a = start(); return a < words.count ? text(a, words.count) : "" }

    private static let open = try! NSRegularExpression(pattern: "(?:^|\\s)(?:and|then|also|the|a|an|to|for|my|on|onto|go|play|open(?: up)?|search(?: up)?|find|look up|text|tell|message|email|say|saying|says|called|named|um|uh|uhm|umm|hmm|er|so|but|or|if|because|cause|when|while|where|which|who|with|without|of|from|about|into|than|their|your|our|his|some|every|another|maybe|basically|actually|i|i'm|i'll|we|they|he|she|would|should|don't|not|very|really|tell (?:him|her|them)|(?:search|play|find)(?: up| for)? (?:this|the|a) (?:song|video|track)|.+ play)$", options: .caseInsensitive)
    /// The sentence clearly isn't finished, so give the speaker longer.
    static func dangling(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?"))
        return open.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
    }

    /// "Open up Airbnb and": more is coming, but what stands before the "and" is clear, so it can begin. Nil when there is no such end.
    static func before(_ s: String) -> String? {
        var w = s.split(separator: " ").map(String.init), n = w.count
        while let l = w.last, joiners.contains(plain(l)) || ["so", "um", "uh", "uhm", "umm", "er"].contains(plain(l)) { w.removeLast() }
        n -= w.count; let t = w.joined(separator: " ")
        return n > 0 && w.count > 1 && !dangling(t) ? t : nil
    }
    /// "Go to Airbnb and look up a place in Miami for": who and when are still coming, but what stands before the "for" is enough to begin.
    static func clause(_ s: String) -> String? {
        let w = s.split(separator: " ").map(String.init)
        for i in w.indices.dropFirst(5) where ["for", "from", "with", "and", "then", "between", "starting", "under"].contains(plain(w[i])) { let t = w[..<i].joined(separator: " "); if !dangling(t) { return t } }
        return nil
    }
    /// Going somewhere can start at once. It is easily changed if the rest turns out different.
    static func opens(_ s: String) -> Bool { key(s).range(of: "^(?:(?:hey|alice|ok|okay|so|now|please|can you|could you|i want you to|go ahead and|alright|yo) )*(?:open|open up|go to|go on|go onto|pull up|bring up|take me to|get on|hop on|launch) \\w{3,}", options: .regularExpression) != nil }

    /// "Search on YouTube", and then a breath: what to search for is still coming.
    static func waits(_ s: String) -> Bool { key(s).range(of: "^(?:.* )?(?:search|look up|find)(?: up)?(?: for)?(?: me)?(?: (?:on|in) \\w+)?(?: for)?$|^(?:.* )?(?:play|put on)(?: me)? (?:on|in) \\w+$", options: .regularExpression) != nil }
    /// Short things that are whole as they are, such as yes, send it or stop.
    private static let whole: Set<String> = stops.union(offs).union(goodbyes).union(settings).union(updates).union(goOn).union(holds).union(didIt).union(chatter)
        .union(["yep", "yup", "sure", "nope", "send", "send it", "yes send it", "post it", "delete it", "do it", "yes please", "no thanks", "don't", "keep it"])
    /// How long someone may be silent before the sentence counts as over. People stop for a moment while they think, more so in a long one.
    /// Nobody waits for this: Alice starts on it after a short breath, and only does things that can't be undone once it is over.
    static func patience(_ s: String) -> Double {
        if whole.contains(key(s)) { return 0.85 }
        return dangling(s) ? 2.6 : s.split(separator: " ").count > 11 ? 2 : 1.6
    }

    static let updates: Set<String> = ["update", "update now", "update yourself", "update alice", "install the update", "install update", "check for updates", "check for an update", "get the update"]
    static let settings: Set<String> = ["settings", "your settings", "open your settings", "show your settings", "show me your settings", "pull up your settings", "alice settings", "open alice settings", "dashboard", "open dashboard", "open the dashboard", "open your dashboard", "show the dashboard", "show me the dashboard", "pull up the dashboard"]
    /// Shuts the microphone off completely, until the hotkey.
    static let offs: Set<String> = ["turn off", "turn yourself off", "turn off alice", "turn alice off", "turn off now", "turn off the mic", "turn the mic off", "turn off your mic", "turn your mic off", "turn off the microphone", "turn the microphone off", "mic off",
                                    "shut off", "shut yourself off", "shut down", "shut yourself down", "shut down alice", "shut off the mic", "power off", "stop listening", "you can stop listening", "stop listening alice", "you can turn off", "you can turn off now", "go to sleep"]
    /// Ends the conversation; the name still wakes Alice.
    static let goodbyes: Set<String> = ["goodbye", "goodbye alice", "good bye", "bye", "bye alice", "bye bye", "that's all", "that's all for now", "that is all", "that'll be all",
                                        "you can go", "go away", "thanks that's all", "thank you that's all", "stop alice", "thanks bye"]
    static let stops: Set<String> = ["stop", "cancel", "never mind", "nevermind", "stop it", "stop that", "cancel that", "forget it"]
    static let didIt: Set<String> = ["done", "i did it", "i did", "did it", "all done", "okay done", "it's done", "i'm in", "go ahead"]
    static let goOn: Set<String> = ["continue", "go on", "keep going", "carry on", "resume", "unpause", "keep playing"]
    /// Said while she works: she stops where she is, and "continue" goes on from there.
    static let holds: Set<String> = ["pause", "pause it", "pause that", "pause for a second", "pause for a sec", "pause for a minute", "take a break"]
    static let chatter: Set<String> = ["yeah", "yes", "okay", "ok", "thanks", "thank you", "thanks alice", "thank you alice", "cool", "nice", "perfect", "great", "good", "hmm", "mhm", "oh", "wow", "right", "no", "huh"]
    /// "that's a bug", "report a bug, it opened the wrong tab"
    static func isReport(_ k: String) -> Bool { k.range(of: "^(?:i found |there's |that's |that was |this is |report |log |save )(?:a |the |this |that |another )?(?:small |little |big )?bug\\b", options: .regularExpression) != nil }
    static func isFix(_ k: String, recent: Bool) -> Bool {
        k.range(of: "^(?:try to |go )?(?:fix|repair) (?:the |that |this |your |those )?(?:last )?(?:bugs?|yourself)$|^self fix$", options: .regularExpression) != nil || recent && ["fix it", "fix that", "fix this", "try to fix it"].contains(k)
    }
    static func key(_ s: String) -> String { s.components(separatedBy: " ").map(plain).filter { !$0.isEmpty }.joined(separator: " ") }
}
