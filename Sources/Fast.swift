import Foundation

/// Common commands matched on the Mac so they run instantly, without Claude. Anything unclear returns nil and goes to Claude.
enum Fast {
    typealias Call = (tool: String, input: [String: Any])

    static func match(_ raw: String, site ctx: String? = nil, exact: Bool = false) -> Call? {
        var s = raw.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " .,!?"))
        s = s.replacingOccurrences(of: "^(?:(?:hey|alice|please|can you|could you)(?: *, *| +))+", with: "", options: .regularExpression)
        for p in [" please", " for me", " real quick", " right now"] where s.hasSuffix(p) { s = String(s.dropLast(p.count)) }
        func app(_ n: String) -> Bool { Mac.findApp(n, exact: exact) != nil }
        func m(_ p: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: "^(?:\(p))$"), let r = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
            return (1..<max(1, r.numberOfRanges)).map { i in Range(r.range(at: i), in: s).map { String(s[$0]) } ?? "" }
        }
        // Anything the user asked to be remembered comes before the usual meaning of a command
        if Memory.needed(for: s), m("(?:please )?(?:remember|forget|add|save|put|keep|store|clear|erase|what do you|what's in|show|open).*memor.*|(?:remember|forget) .+|what do you (?:remember|know).*") == nil { return Memory.learned(s) }
        // In an open Discord chat, "say ..." is a message. It keeps the original wording and is still confirmed before it goes out.
        if ctx == "discord", let g = m("(?:say|type|write|(?:send|write|type)(?: them| everyone)?(?: a)?(?: message| text)? (?:saying|that says)|(?:message|text)(?: them| everyone| in there| in here| in the chat| the chat| in the server)(?: and say| saying| that says)?|send (?:a )?message (?:to|in) (?:them|the chat|there)(?: and say| saying| that says)?) (.+)"),
           !["something", "it", "that", "this", "a message", "something funny"].contains(g[0]) {
            let t = raw.range(of: g[0], options: [.caseInsensitive, .backwards]).map { String(raw[$0]) } ?? g[0]
            return ("site", ["site": "discord", "action": "send", "text": t.prefix(1).uppercased() + t.dropFirst()])
        }
        // Notes keep the original wording and may contain "and".
        if let g = m("(?:make|take|save|add|create|write) (?:a )?note(?: that| saying| to|:)? (.+)|note(?: that|:) (.+)") {
            let t = g[0].isEmpty ? g[1] : g[0]
            if let r = raw.range(of: t, options: .caseInsensitive) { return ("note", ["text": String(raw[r])]) }
            return ("note", ["text": t])
        }
        // Kept in the user's own words, like a note.
        if m("what do you (?:remember|know)(?: about me)?|(?:show|open)(?: me)?(?: up)? (?:your |my )?memory|what's in your memory") != nil { return ("memory", [:]) }
        if m("forget everything(?: you know| you remember)?(?: about me)?|clear your memory|erase your memory") != nil { return ("forget", ["about": "everything"]) }
        if let g = m("forget (?:that|about) (.+)") { return ("forget", ["about": g[0]]) }
        if let g = m("(?:please )?(?:add|save|put|keep|store|write)(?: this| that| it)? (?:to|in|into) (?:your |the |my )?memory(?: that|:|,)* (.+)|(?:add|save|put|keep|store) (.+?) (?:to|in|into) (?:your |the |my )?memory") {
            let t = g[0].isEmpty ? g[1] : g[0]
            if !["this", "that", "it", "these", "all that", "all of that", "all this"].contains(t) { return ("remember", ["fact": raw.range(of: t, options: [.caseInsensitive, .backwards]).map { String(raw[$0]) } ?? t]) }
        }
        // "If I tell you to open my calendar, that means Google Calendar" is a rule for later, not something to do now
        if m("(?:and |also |so |okay |ok |from now on,? )*(?:if|when|whenever|every time|any time) (?:i|we) (?:say|tell you|ask you|ask|mention|talk about)\\b.*\\b(?:means?|meant|i want|you should|only|always|never|use|instead|not|open|go to|do)\\b.*|(?:and |also |so |okay |ok )*from now on,? .+") != nil {
            return ("remember", ["fact": raw.replacingOccurrences(of: "^\\s*(?:(?:hey|alice|and|also|so|okay|ok|please)[ ,]+)+", with: "", options: [.regularExpression, .caseInsensitive])])
        }
        if let g = m("remember(?: that)? (.+)"), g[0].range(of: "^(?:to|when(?! (?:i|we) (?:say|tell|ask|mention|want|talk)| you)|how|what|who|where|why|if(?! (?:i|we) (?:say|tell|ask|mention|want|talk))|me|it|this|that|the time|last)\\b", options: .regularExpression) == nil {
            return ("remember", ["fact": raw.range(of: g[0], options: [.caseInsensitive, .backwards]).map { String(raw[$0]) } ?? g[0]])
        }
        if s.range(of: "\\b(and|then|after|but)\\b", options: .regularExpression) != nil, m("play .+ on (?:soundcloud|youtube)|(?:search|find|look up|look for) .+") == nil { return nil }

        if let a = Answers.match(s) { return a }
        // Saying it is the yes. Only words that mean X, or X being the site in use.
        let post = "(?: (?:this|that|it|the|my))?(?: (?:one|main|top))?(?: (?:tweet|post|one))?", there = "(?: (?:on|to) (?:my )?(?:x|twitter)(?: account| page| profile)?)?"
        if m("(?:repost|retweet)\(post)\(there)") != nil { return ("site", ["site": "x", "action": "repost"]) }
        if m("(?:undo (?:the |that |my )?(?:repost|retweet)|(?:unrepost|unretweet)\(post))\(there)") != nil { return ("site", ["site": "x", "action": "unrepost"]) }
        if m("(like|unlike|bookmark|unbookmark) (?:this|that|the) (?:tweet|post)\(there)") != nil || ctx == "x" && m("(like|unlike|bookmark|unbookmark) (?:this|that|it)(?: one)?") != nil {
            return ("site", ["site": "x", "action": s.components(separatedBy: " ")[0]])
        }
        if m("pause|pause (?:it|the )?(?:music|song|video|track)|(?:stop|turn off|shut off) (?:the )?(?:music|song|video)|turn (?:the )?(?:music|song|video) off|stop playing") != nil { return ("site", ["site": "media", "action": "pause"]) }
        if m("resume|unpause|keep playing|(?:resume|continue) (?:the )?(?:music|song|video)|play|play (?:the )?music") != nil { return ("site", ["site": "media", "action": "resume"]) }
        if m("skip (?:the |this )?ads?") != nil { return ("site", ["site": "youtube", "action": "skip"]) }
        if m("next|skip|skip (?:it|this)|(?:next|skip)(?: this| the)? (?:song|track|video)|skip this song") != nil { return ("site", ["site": "media", "action": "next"]) }
        if m("(?:previous|last) (?:song|track)|go back a (?:song|track)") != nil { return ("site", ["site": "soundcloud", "action": "previous"]) }
        if m("like (?:this|it|this song|this track|the song)") != nil { return ("site", ["site": "soundcloud", "action": "like"]) }
        if m("full ?screen|make it full ?screen|(?:go|enter) full ?screen|full ?screen (?:the )?video") != nil { return ("site", ["site": "youtube", "action": "fullscreen"]) }
        if m("play (?:my |some of my )?(?:soundcloud )?(?:likes|liked songs)(?: on soundcloud)?") != nil { return ("site", ["site": "soundcloud", "action": "likes"]) }
        if let g = m("play (.+) on (soundcloud|sound cloud|youtube)") { return ("site", ["site": g[1].hasPrefix("s") ? "soundcloud" : "youtube", "action": "play", "query": g[0]]) }
        if let g = m("(?:search up|search for|search|find me|find|look up|look for|pull up) (.+) on (soundcloud|sound cloud|youtube|gmail)|(?:search) (soundcloud|sound cloud|youtube|gmail) for (.+)") {
            let site = g[1].isEmpty ? g[2] : g[1], q = g[0].isEmpty ? g[3] : g[0]
            return ("site", ["site": site.replacingOccurrences(of: " ", with: ""), "action": "search", "query": q])
        }
        let shops = "amazon|ebay|walmart|etsy|best buy|reddit|wikipedia|google maps|google", picky = "^(?:my|this|that|it|one|the (?:first|second|third|last|best|cheapest|other|next|one))\\b"
        if let g = m("(?:search up|search for|search|look for|look up|find me|find|shop for) (.+) on (\(shops))|(?:search|check) (\(shops)) for (.+)") {
            let site = g[1].isEmpty ? g[2] : g[1], q = g[0].isEmpty ? g[3] : g[0]
            if q.range(of: picky, options: .regularExpression) == nil, let u = Mac.search(site, q) { return ("chrome", ["action": "open", "target": u]) }
        }
        if let ctx, Mac.searches[ctx] != nil, let g = m("(?:search|find|look up|look for|shop for)(?: up)?(?: me)?(?: for)?(?: some| a| an)? (.+)"), g[0].range(of: picky, options: .regularExpression) == nil, let u = Mac.search(ctx, g[0]) {
            return ("chrome", ["action": "open", "target": u])
        }
        if ctx == "x", m("(?:check|open|show|see|read|go to|look at)(?: me)? (?:my |the )?(?:notifications|mentions)") != nil { return ("site", ["site": "x", "action": s.contains("mentions") ? "replies" : "notifications"]) }
        // On a site already: "search ..." and "play ..." mean there
        if let ctx, ["youtube", "soundcloud", "gmail", "x"].contains(ctx) {
            let vague: Set<String> = ["this", "that", "it", "one", "something", "this song", "that song", "the song", "a song", "this video", "that video", "a video", "the video", "this one", "that one", "another one", "another", "songs", "music", "some music", "the next one", "the second one", "the third one", "the last one", "the other one"]
            let named = "(?:(?:this|that|the|a) (?:song|video|track|artist)(?: called| named| by)? )?"
            if let g = m("(?:search|find|look up|look for|search up)(?: up)?(?: me)?(?: for)? \(named)(.+)"), !vague.contains(g[0]), !g[0].hasPrefix("for ") {
                if ctx == "x" { return ("chrome", ["action": "open", "target": "https://x.com/search?q=" + (g[0].addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")]) }
                return ("site", ["site": ctx, "action": "search", "query": g[0]])
            }
            if ctx == "youtube" || ctx == "soundcloud" {
                let nth = "(?:the )?(?:very )?(first|top|second|third|fourth|fifth)", thing = " (?:one|video|song|track|result|link)"
                if let g = m("(?:play|open|click|click on|put on|pick|choose|select|go to|i want) \(nth)(?:\(thing))?|(?:it's |its |it is |that's |it should be )?(?:like )?\(nth)\(thing)") {
                    let n = ["first": 1, "top": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5][g[0].isEmpty ? g[1] : g[0]] ?? 1
                    return ("site", n == 1 ? ["site": ctx, "action": "first"] : ["site": ctx, "action": "first", "index": n])
                }
                if let g = m("(?:play|put on) \(named)(.+)"), !vague.contains(g[0]), g[0].range(of: "\\b(?:first|second|third|last|my)\\b", options: .regularExpression) == nil { return ("site", ["site": ctx, "action": "play", "query": g[0]]) }
            }
        }
        if let g = m("(?:google|search (?:google |the web )?for) (.+)"), g[0].range(of: " (?:on|in) ", options: .regularExpression) == nil { return ("chrome", ["action": "open", "target": "https://www.google.com/search?q=" + (g[0].addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")]) }

        if let g = m("(?:set |turn |put )?(?:the )?volume (?:to |at |up to |down to )?(\\d{1,3})(?: ?%| percent)?") { return ("volume", ["level": Int(g[0])!]) }
        if m("volume up|(?:turn|crank) (?:it|the volume|the music) up|turn up (?:the )?(?:volume|music)|louder") != nil { return ("volume", ["delta": 12]) }
        if m("volume down|turn (?:it|the volume|the music) down|turn down (?:the )?(?:volume|music)|quieter|softer") != nil { return ("volume", ["delta": -12]) }
        if m("mute|mute (?:it|the (?:sound|volume|mac))") != nil { return ("volume", ["mute": true]) }
        if m("unmute|unmute (?:it|the (?:sound|volume|mac))") != nil { return ("volume", ["mute": false]) }

        if let g = m("(?:set |start )?(?:a |an )?(?:timer (?:for )?)?([a-z0-9.]+)[ -](second|sec|minute|min|hour)s?(?: timer)?"), s.contains("timer"), let n = number(g[0]) {
            return ("timer", ["minutes": n * (g[1].hasPrefix("s") ? 1 / 60 : g[1].hasPrefix("h") ? 60 : 1)])
        }

        if let g = m("(?:switch to|use|open|go to|change to|pull up)(?: up)?(?: chrome)?(?: with| in| as| on)? (?:the |my )?(.+?) (?:chrome )?profile(?: (?:on|in) chrome)?|(?:open|start) (?:google )?chrome (?:with|in|as|on) (?:the |my )?(.+?)(?: profile)?") {
            let n = g[0].isEmpty ? g[1] : g[0]
            if !["the", "my", "a", "this", "that", "other", "new", "another", "chrome", "different"].contains(n) { return ("chrome", ["action": "profile", "target": n]) }
        }
        if m("close (?:this |the |the current |current )?tab") != nil { return ("chrome", ["action": "close"]) }
        if m("(?:open (?:a )?)?new tab") != nil { return ("chrome", ["action": "new"]) }
        if m("go back|back") != nil { return ("chrome", ["action": "back"]) }
        if m("go forward") != nil { return ("chrome", ["action": "forward"]) }
        if m("(?:reload|refresh)(?: (?:the |this )?(?:page|tab))?") != nil { return ("chrome", ["action": "reload"]) }
        if let g = m("close (?:the |my )?(.+) tab") { return ("chrome", ["action": "close", "target": g[0]]) }
        if let g = m("(?:open|go to|go in|go into|switch to|pull up|click on|click|show)(?: up)?(?: me)? (?:the |my |our )?(.+?)(?: discord)? server(?: (?:on|in) discord)?|(?:open|go to|switch to|pull up)(?: up)? (?:the |my |our )?(.+?) discord") {
            let n = g[0].isEmpty ? g[1] : g[0]
            if !["the", "my", "a", "this", "that", "new", "web", ""].contains(n) { return ("site", ["site": "discord", "action": "open", "server": n]) }
        }
        if let g = m("(?:switch to|go to|show|open) (?:the |my )?(.+) tab") { return ("chrome", ["action": "switch", "target": g[0]]) }
        if m("(?:open|check|show)(?: me)? (?:my )?(?:x|twitter) notifications|check (?:my )?notifications on (?:x|twitter)") != nil { return ("site", ["site": "x", "action": "notifications"]) }
        if m("(?:open|show|check)(?: me)? (?:my )?unread (?:emails?|mail)") != nil { return ("site", ["site": "gmail", "action": "unread"]) }

        if let g = m("(?:open|launch|start|load|visit|go to|go on|go onto|go over to|get on|get onto|get me on|hop on|hop onto|jump on|jump onto|head to|head over to|take me to|bring me to|put me on|switch to|pull up|bring up|show me|show)(?: up)?(?: to)? (?:the |my )?(.+?)(?: app| website| real quick)?") {
            let t = g[0]
            if s.hasSuffix(" app"), app(t) { return ("open_app", ["name": t]) }
            if Mac.sites[t] != nil { return ("chrome", ["action": "open", "target": t]) }
            if t.range(of: "^[a-z0-9-]+(\\.[a-z0-9-]+)*\\.(com|org|net|io|ai|co|dev|gov|edu|app|gg|tv|me|xyz)$", options: .regularExpression) != nil { return ("chrome", ["action": "open", "target": t]) }
            if app(t) { return ("open_app", ["name": t]) }
        }
        if let g = m("(?:quit|close|exit) (.+)"), g[0] != "alice", app(g[0]) { return ("quit_app", ["name": g[0]]) }
        return nil
    }

    static func number(_ s: String) -> Double? {
        if let d = Double(s) { return d }
        let w = ["a": 1.0, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "twelve": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "sixty": 60, "ninety": 90]
        return w[s]
    }
}
