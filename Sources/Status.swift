import AppKit

/// The word in the pill: what Alice is doing right now.
enum Status {
    static let plain = "Working"

    /// Something happens on the Mac. Looking things up, reading and answering don't count, so the pill stays as it is.
    static func acts(_ tool: String, _ a: [String: Any]) -> Bool {
        let act = (a["action"] as? String ?? "").lowercased()
        switch tool {
        case "dictate", "page_act", "app_act", "click_at", "drag", "draw", "open_app", "quit_app", "note", "chrome": return true
        case "mac", "press": return true
        case "messages": return act != "read"
        case "site": return !["read", "latest", "unread", "notifications", "replies"].contains(act)
        default: return false
        }
    }
    /// Words that say little about a job.
    static let vague: Set<String> = [plain, "Checking", "Looking", "Searching", "Reading"]

    /// From the step she is taking.
    static func word(_ tool: String, _ a: [String: Any]) -> String {
        let act = (a["action"] as? String ?? "").lowercased(), target = (a["target"] as? String ?? "").lowercased()
        switch tool {
        case "screenshot" where a["wait"] is NSNumber: return "Waiting"
        case "look_at_user", "screenshot", "zoom": return "Looking"
        case "page_read": return (a["wait_for"] as? String ?? "").isEmpty ? "Reading" : "Waiting"
        case "app_read": return "Reading"
        case "page_act", "app_act":
            return ["click": "Clicking", "type": "Typing", "key": "Typing", "scroll": "Scrolling", "select": "Choosing", "drag": "Dragging"][act] ?? plain
        case "click_at": return (a["how"] as? String)?.lowercased() == "scroll" ? "Scrolling" : "Clicking"
        case "drag": return "Dragging"
        case "mac": return Quick.word(a)
        case "press": return "Clicking"
        case "dictate": return "Writing"
        case "draw": return "Drawing"
        case "open_app", "memory": return "Opening"
        case "quit_app": return "Closing"
        case "volume": return "Adjusting"
        case "timer": return ["cancel": "Stopping the timer", "stop": "Stopping the timer", "left": "Checking"][act] ?? "Setting a timer"
        case "note": return "Taking a note"
        case "weather", "mac_info": return "Checking"
        case "web_search": return "Searching"
        case "remember": return "Remembering"
        case "forget": return "Forgetting"
        case "my_city": return "Saving"
        case "ask_user": return "Asking"
        case "messages": return ["read": "Reading", "open": "Opening", "send": "Writing"][act] ?? plain
        case "chrome":
            if act == "open" || act.isEmpty { return target.range(of: "[?&](q|query|search_query|k|_nkw|text)=|/search|/results|/maps", options: .regularExpression) != nil ? "Searching" : "Opening" }
            return ["new": "Opening", "switch": "Switching", "profile": "Switching", "close": "Closing", "back": "Going back", "forward": "Going forward", "reload": "Reloading"][act] ?? plain
        case "site":
            return ["search": "Searching", "play": "Playing", "first": "Playing", "likes": "Playing", "resume": "Playing", "pause": "Pausing", "next": "Skipping", "previous": "Going back", "skip": "Skipping", "fullscreen": "Opening",
                    "open": "Opening", "read": "Reading", "latest": "Checking", "unread": "Checking", "notifications": "Checking", "replies": "Checking",
                    "compose": "Writing", "reply": "Writing", "post": "Writing", "send": "Writing",
                    "repost": "Reposting", "like": "Liking", "bookmark": "Saving", "unrepost": "Undoing", "unlike": "Undoing", "unbookmark": "Undoing"][act] ?? plain
        default: return plain
        }
    }

    /// From what the user asked, before the first step. Works for things nobody planned for: the verb itself becomes the word.
    static func guess(_ said: String) -> String {
        if Eyes.wanted(said) != nil { return "Looking" }
        var s = said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " .,!?"))
        let lead = "^(?:(?:hey|alice|ok|okay|so|now|and|also|then|please|just|actually|quickly|go ahead and|go and|go|can you|could you|would you|will you|i want you to|i need you to|i'd like you to|i want to|i need to|help me(?: to)?|try to|try and|let's|you should|you can|for me)(?: *,? +))+"
        let whole = s; s = s.replacingOccurrences(of: lead, with: "", options: .regularExpression)
        func has(_ p: String) -> Bool { s.range(of: "^(?:\(p))\\b", options: .regularExpression) != nil }
        for (p, w) in [("look (?:up|for)|search|google|find|hunt", "Searching"), ("look|see|watch|show me what", "Looking"), ("play|put on|listen", "Playing"), ("open|pull up|bring up|launch|head|hop|to|on|onto|into|take me|show", "Opening"),
                       ("tell|text|message|email|dm|say|write|draft|reply|respond|answer|type|post|tweet", "Writing"), ("read|summari[sz]e me", "Reading"), ("check|is|are|was|were|does|do|did|what|what's|who|who's|when|when's|where|where's|which|why|how|how's|will|has|have|am", "Checking"),
                       ("add .* to (?:my |the )?(?:cart|bag|basket)|shop|buy|order|purchase", "Shopping"), ("turn (?:it |the \\w+ )?(?:up|down)|set the volume", "Adjusting"), ("make sure", "Checking"), ("remind", "Setting a reminder"), ("delete", "Deleting"), ("get rid|remove|clear", "Removing"), ("fill", "Filling it in"), ("sign up|sign me up", "Signing up"), ("figure|work out|calculate|add up", "Working it out")] where has(p) {
            // "go to" left only "to", which means opening. A bare "on" or "to" anywhere else means nothing.
            if ["to", "on", "onto", "into"].contains(s.components(separatedBy: " ")[0]), whole.range(of: "\\bgo (?:to|on|onto|into)\\b", options: .regularExpression) == nil { return plain }
            // "Go to YouTube and search lofi" is about the search
            if w == "Opening", let r = s.range(of: " and (?:then )?", options: .regularExpression) { let next = guess(String(s[r.upperBound...])); if next != plain { return next } }
            return w
        }
        return gerund(s.components(separatedBy: CharacterSet.letters.inverted)[0]) ?? plain
    }

    /// compare becomes Comparing. Nil when the result isn't a word.
    /// What pressing a button does: "Send" is Sending, "Delete service" is Deleting.
    static func pressing(_ button: String) -> String? { Safety.act(button).lowercased().components(separatedBy: CharacterSet.letters.inverted).compactMap { gerund($0) }.first }
    static func gerund(_ v: String) -> String? {
        let skip: Set<String> = ["be", "get", "want", "need", "let", "can", "could", "should", "would", "i", "it", "that", "this", "the", "my", "a", "no", "yes", "not", "do", "use", "have", "keep", "give", "start", "stop", "wait", "like", "love", "hate", "know", "think", "one", "two", "all", "any", "some", "more", "thing", "long", "even", "good", "evening", "morning", "sorry", "thanks"]
        guard (3...12).contains(v.count), !skip.contains(v), !v.hasSuffix("ing"), v.allSatisfy(\.isLetter) else { return nil }
        let vowels = Set("aeiou"), c = Array(v), n = c.count
        var w = v
        if v.hasSuffix("ie") { w = v.dropLast(2) + "y" }
        else if v.hasSuffix("e"), !["ee", "oe", "ye"].contains(String(v.suffix(2))) { w = String(v.dropLast()) }
        else if !vowels.contains(c[n - 1]), !"wxyh".contains(c[n - 1]), vowels.contains(c[n - 2]), n == 2 || !vowels.contains(c[n - 3]) {
            // run, running. Longer verbs only when the end is stressed.
            if c.filter(vowels.contains).count == 1 || ["submit", "commit", "permit", "admit", "forget", "begin", "control", "refer", "transfer", "prefer", "unzip", "unpin", "reset", "input"].contains(v) { w = v + String(c[n - 1]) }
        }
        let g = w + "ing"
        guard NSSpellChecker.shared.checkSpelling(of: g, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound else { return nil }
        return g.prefix(1).uppercased() + g.dropFirst()
    }
}
