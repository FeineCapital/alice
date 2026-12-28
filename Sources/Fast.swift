import Foundation

/// Common commands matched on the Mac so they run instantly, without Claude. Anything unclear returns nil and goes to Claude.
enum Fast {
    typealias Call = (tool: String, input: [String: Any])

    /// The website in front right now, such as www.facebook.com. "My messages" there are that site's.
    static var here: String?
    // What they are in the middle of. The controller sets it when they start to talk.
    /// She is doing something for them, or was a moment ago, and it isn't music or a video. Then "keep playing", "next" and "skip" are about that.
    static var busy = false
    /// She is at it right now, so "pause" means her.
    static var working = false
    /// Something that plays music or videos is in front.
    static var player = false
    /// Another app than Chrome is in front.
    static var away = false
    /// Sound is coming out of the Mac.
    static var sounding: () -> Bool = { true }
    private static let players = "(?:^|\\.)(?:youtube|soundcloud|spotify|netflix|hulu|disneyplus|primevideo|twitch|vimeo|tidal|pandora|deezer|max|hbomax|peacocktv|paramountplus|crunchyroll|plex)\\.(?:com|tv)$|^(?:music|tv|podcasts)\\.apple\\.com$"
    static func plays(host: String?) -> Bool { host.map { has(players, $0) } ?? false }
    static func plays(app: String?) -> Bool { app.map { ["com.apple.Music", "com.spotify.client", "com.apple.TV", "com.apple.podcasts", "com.apple.QuickTimePlayerX", "org.videolan.vlc", "com.colliderli.iina", "com.tidal.desktop"].contains($0) } ?? false }
    /// Needs common sense: "elon musk's account", "the latest video", "my order". Typing that into a search box is never what they mean.
    static func thinks(_ q: String) -> Bool {
        q.range(of: "\\b(?:accounts?|profiles?|pages?|channels?|handle|feed|latest|newest|most recent|recent|oldest|my|his|her|their|our|your|this|that|these|those|same|other|another|again|instead|similar|someone|something|somewhere|anything|he|she|they|them|him|i|we|you|not|didn't|doesn't|don't|isn't|wasn't)\\b|\\b(?:the|a) (?:first|second|third|last|next|one|guy|girl|person|thing|place)\\b", options: [.regularExpression, .caseInsensitive]) != nil
    }
    static func match(_ raw: String, site ctx: String? = nil, exact: Bool = false) -> Call? {
        guard let c = find(raw, site: ctx, exact: exact) else { return nil }
        // Songs are the one place where such words are usually just the title
        if let q = c.input["query"] as? String, thinks(q), !(c.input["action"] as? String == "play" && !has("\\b(?:accounts?|profiles?|pages?|channels?|latest|newest|most recent|recent|my|his|her|their|again|another|other|same|not|didn't|doesn't|don't)\\b", q)) { return nil }
        if c.tool == "chrome", c.input["action"] as? String == "open", let t = c.input["target"] as? String, let r = t.range(of: "[?&](?:q|k|query|search_query|_nkw|st|search|destination)=|/maps/search/", options: .regularExpression), thinks(String(t[r.upperBound...]).removingPercentEncoding ?? "") { return nil }
        return c
    }
    private static func has(_ p: String, _ s: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
    private static func find(_ raw: String, site ctx: String?, exact: Bool) -> Call? {
        var s = raw.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " .,!?"))
        s = s.replacingOccurrences(of: "^(?:(?:hey|alice|please|can you|could you)(?: *, *| +))+", with: "", options: .regularExpression)
        for p in [" please", " for me", " real quick", " right now"] where s.hasSuffix(p) { s = String(s.dropLast(p.count)) }
        s = s.replacingOccurrences(of: "\\byou tube\\b", with: "youtube", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\bair ?(?:bnb|b ?(?:n|and|&|'?n'?) ?b|b and be|bee and bee)\\b", with: "airbnb", options: .regularExpression)
        func g0(_ p: String) -> Bool { s.range(of: p, options: .regularExpression) != nil }
        func app(_ n: String) -> Bool { Mac.findApp(n, exact: exact) != nil }
        func m(_ p: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: "^(?:\(p))$"), let r = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
            return (1..<max(1, r.numberOfRanges)).map { i in Range(r.range(at: i), in: s).map { String(s[$0]) } ?? "" }
        }
        // On a website, its own messages, notifications or settings are meant, not an app on the Mac. Claude sees which site it is.
        if let here, !here.isEmpty, m("(?:open|check|show|see|read|view|pull up|go to|look at|take me to|bring up)(?: me)?(?: up)? (?:my |the |our )?(?:new |unread |recent )?(?:messages|message|inbox|dms?|chats?|messenger|notifications|profile|account|settings|friends|followers|orders?|cart|history|subscriptions|playlists?|library|watch later|saved)(?: (?:page|tab|section))?") != nil { return nil }
        // Anything the user asked to be remembered comes before the usual meaning of a command
        // "Go home" on a website is that site's front page
        if let here, here.contains("."), m("(?:go|go back|get back|take me|bring me)(?: back)?(?: to)?(?: the)? home ?(?:page|screen)?|(?:open|show)(?: me)?(?: the)? home ?page") != nil { return ("chrome", ["action": "open", "target": "https://\(here)/"]) }
        // "Open Google Drive": a full name is clear, also when one of their rules happens to share a word with it
        if let g = m("(?:open|open up|pull up|bring up|show me|go to|take me to)(?: up)? (?:my |the )?([a-z']+(?: [a-z']+)+)"), Mac.sites[g[0]] != nil, !Memory.facts.contains(where: { $0.lowercased().contains(g[0]) }) { return ("chrome", ["action": "open", "target": g[0]]) }
        // "Open my calendar", when they once said that it means Google Calendar
        if let g = m("(?:open|open up|pull up|bring up|show me|show|go to|take me to)(?: up)? (?:my |the )?([a-z]+)"), let site = Memory.means(g[0]) { return ("chrome", ["action": "open", "target": site]) }
        if Memory.needed(for: s), m("(?:please )?(?:remember|forget|add|save|put|keep|store|clear|erase|what do you|what's in|show|open).*memor.*|(?:remember|forget) .+|what do you (?:remember|know).*") == nil { return Memory.learned(s) }
        // In an open Discord chat, "say ..." is a message. It keeps the original wording and is still confirmed before it goes out.
        if ctx == "discord", let g = m("(?:say|type|write|(?:send|write|type)(?: them| everyone)?(?: a)?(?: message| text)? (?:saying|that says)|(?:message|text)(?: them| everyone| in there| in here| in the chat| the chat| in the server)(?: and say| saying| that says)?|send (?:a )?message (?:to|in) (?:them|the chat|there)(?: and say| saying| that says)?) (.+)"),
           !["something", "it", "that", "this", "a message", "something funny"].contains(g[0]) {
            // "Message in the chat that's open and say hi": only the end of that is the message, so Claude works it out
            func has(_ p: String) -> Bool { g[0].range(of: p, options: .regularExpression) != nil }
            if has("\\b(?:and say|saying|that says) |(?:^| )(?:on|in) (?:discord|(?:my )?(?:google )?chrome)$") || m("(?:say|type|write) .+") == nil && has("^(?:that|which|right now|on discord|in discord)\\b") { return nil }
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
        if m("what do you (?:remember|know)(?: about me)?|(?:show|open)(?: me)?(?: up)? (?:your |my )?memory|what's in your memory|(?:show|open)(?: me)?(?: up)? (?:your|her) notes(?: about me)?|what (?:have you|did you) (?:noted|note|write|written) down(?: about me)?") != nil { return ("memory", [:]) }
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
        // The place can come first: "search on YouTube for lofi", "on YouTube play Hey Jude", "find a song on YouTube called Hey Jude"
        let places = "youtube|soundcloud|sound cloud|gmail|amazon|ebay|walmart|etsy|best buy|reddit|wikipedia", ask = "(search|look|find|check|play|put on|pull)(?: up)?(?: for)?(?: me)?"
        func turned(_ verb: String, _ q: String, _ at: String) -> Call? {
            guard q.range(of: "^(?:for|up|me|a|an|the|some|my|called|named|by|and|on|in)$|^(?:and|then) ", options: .regularExpression) == nil else { return nil }
            return match((["play", "put on"].contains(verb) ? "play " : "search ") + q + " on " + at, site: ctx, exact: exact)
        }
        if let g = m("\(ask) (?:on|in|through) (?:my )?(\(places))(?: for| and (?:search|look|find|play)(?: up)?(?: for)?)?(?: (?:a|the|this|that) (?:song|video|track) (?:called|named))? (.+)") { return turned(g[0], g[2], g[1]) }
        if let g = m("on (\(places)),? \(ask) (.+)") { return turned(g[1], g[2], g[0]) }
        if let g = m("\(ask) (?:a|the|this|that|some) (songs?|videos?|tracks?) on (\(places)) (called|named|by|about|from) (.+)") { return turned(g[0], ["called", "named"].contains(g[3]) ? g[4] : "\(g[1]) \(g[3]) \(g[4])", g[2]) }
        if !exact, let g = m("(?:search|look)(?: up)? on (?:my )?(\(places))") { return match("open " + g[0]) }      // and that was all
        // Saying it is the yes. Only words that mean X, or X being the site in use.
        let post = "(?: (?:this|that|it|the|my))?(?: (?:one|main|top))?(?: (?:tweet|post|one))?", there = "(?: (?:on|to) (?:my )?(?:x|twitter)(?: account| page| profile)?)?"
        if m("(?:repost|retweet)\(post)\(there)") != nil { return ("site", ["site": "x", "action": "repost"]) }
        if m("(?:undo (?:the |that |my )?(?:repost|retweet)|(?:unrepost|unretweet)\(post))\(there)") != nil { return ("site", ["site": "x", "action": "unrepost"]) }
        if m("(like|unlike|bookmark|unbookmark) (?:this|that|the) (?:tweet|post)\(there)") != nil || ctx == "x" && m("(like|unlike|bookmark|unbookmark) (?:this|that|it)(?: one)?") != nil {
            return ("site", ["site": "x", "action": s.components(separatedBy: " ")[0]])
        }
        // Named, it is the music. A bare "play", "next" or "stop playing" is whatever they are in the middle of: a game, a slideshow, a list.
        // Only when that is nothing else does it mean the music. Claude knows what the two of them were doing.
        if m("pause (?:it|the )?(?:music|song|video|track)|(?:stop|turn off|shut off) (?:the )?(?:music|song|video)|turn (?:the )?(?:music|song|video) off") != nil { return ("site", ["site": "media", "action": "pause"]) }
        if m("(?:resume|continue|unpause|play|keep playing) (?:the |my )?(?:music|song|video)") != nil { return ("site", ["site": "media", "action": "resume"]) }
        if m("pause") != nil { return player || !working ? ("site", ["site": "media", "action": "pause"]) : nil }
        if m("stop playing") != nil { return player || !busy ? ("site", ["site": "media", "action": "pause"]) : nil }
        if m("resume|unpause|keep playing|play") != nil { return player || !busy ? ("site", ["site": "media", "action": "resume"]) : nil }
        if m("skip (?:the |this )?ads?") != nil { return ("site", ["site": "youtube", "action": "skip"]) }
        if m("(?:next|skip)(?: this| the)?(?: next)? (?:song|track|video)|(?:play )?the next (?:song|track|video)") != nil { return ("site", ["site": "media", "action": "next"]) }
        if m("next|skip|skip (?:it|this)") != nil { return player || !busy && sounding() ? ("site", ["site": "media", "action": "next"]) : nil }
        if m("(?:previous|last) (?:song|track)|go back a (?:song|track)") != nil { return ("site", ["site": "soundcloud", "action": "previous"]) }
        if m("like (?:this song|this track|the song)") != nil || ctx == "soundcloud" && m("like (?:this|it)") != nil { return ("site", ["site": "soundcloud", "action": "like"]) }
        if m("full ?screen|make it full ?screen|(?:go|enter) full ?screen|full ?screen (?:the )?video") != nil {
            if has("(?:^|\\.)youtube\\.com$", here ?? "") || (here ?? "").isEmpty && !away { return ("site", ["site": "youtube", "action": "fullscreen"]) }
            return player || s.hasSuffix("video") ? nil : ("mac", ["action": "full screen"])
        }
        if m("play (?:my |some of my )?(?:soundcloud )?(?:likes|liked songs)(?: on soundcloud)?") != nil { return ("site", ["site": "soundcloud", "action": "likes"]) }
        if let g = m("(?:play|put on) (?:me )?(.+) on (soundcloud|sound cloud|youtube)") { if Self.vague.contains(g[0]) { return nil }; return ("site", ["site": g[1].hasPrefix("s") ? "soundcloud" : "youtube", "action": "play", "query": g[0]]) }
        if let g = m("(?:search up|search for|search|find me|find|look up|look for|pull up) (.+) on (soundcloud|sound cloud|youtube|gmail)|(?:search) (soundcloud|sound cloud|youtube|gmail) for (.+)") {
            let site = g[1].isEmpty ? g[2] : g[1], q = g[0].isEmpty ? g[3] : g[0]
            if Self.vague.contains(q) { return nil }      // "search a song on YouTube", and its name comes next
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
            let vague = Self.vague, here = g0("^(?:search|find|look|play|put) .*\\b(?:on|in) (?:\(places))$|^(?:search|look)(?: up)? on\\b")
            if here { return nil }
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
                if let g = m("(?:play|put on)(?: me)? \(named)(.+)"), !vague.contains(g[0]), g[0].range(of: "\\b(?:first|second|third|last|my)\\b", options: .regularExpression) == nil { return ("site", ["site": ctx, "action": "play", "query": g[0]]) }
            }
        }
        if let here, !here.isEmpty, m("(?:keep |just )?scroll(?:ing)?(?: down)?(?: the page)?(?: nice and| real| really| very)? slow(?:ly)?(?: down)?(?: the page)?|(?:slowly|slow) scroll(?: down)?") != nil { return ("page_act", ["action": "scroll", "text": "slowly"]) }
        // "Open the second one", on any page with a clear list. When it isn't clear, Claude has a look.
        if let here, !here.isEmpty, !["x.com", "discord.com", "mail.google.com"].contains(here), let g = m("(?:open|open up|click|click on|pick|choose|select|go to|go into|show me|pull up|let's see|let me see|try) (?:the )?(first|top|second|third|fourth|fifth|sixth) (?:one|result|link|home|house|place|listing|rental|hotel|apartment|item|product|option|article|story|post|video)") {
            return ("page_act", ["action": "click", "nth": ["first": 1, "top": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6][g[0]] ?? 1])
        }
        // On some other site already, "search for Miami" is about that site, and Claude knows its way around there
        let web = m("(?:google|search (?:google|the web) for) .+") != nil || (ctx == nil || ctx == "google") && (here ?? "").replacingOccurrences(of: "www.google.com", with: "").isEmpty
        if web, let g = m("(?:google|search (?:google |the web )?for) (.+)"), g[0].range(of: " (?:on|in) ", options: .regularExpression) == nil { return ("chrome", ["action": "open", "target": "https://www.google.com/search?q=" + (g[0].addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")]) }

        if let g = m("(?:set |turn |put )?(?:the )?volume (?:to |at |up to |down to )?(\\d{1,3})(?: ?%| percent)?") { return ("volume", ["level": Int(g[0])!]) }
        if m("volume up|(?:turn|crank) (?:it|the volume|the music) up|turn up (?:the )?(?:volume|music)|louder") != nil { return ("volume", ["delta": 12]) }
        if m("volume down|turn (?:it|the volume|the music) down|turn down (?:the )?(?:volume|music)|quieter|softer") != nil { return ("volume", ["delta": -12]) }
        if m("mute|mute (?:it|the (?:sound|volume|mac))") != nil { return ("volume", ["mute": true]) }
        if m("unmute|unmute (?:it|the (?:sound|volume|mac))") != nil { return ("volume", ["mute": false]) }

        if m("(?:cancel|stop|clear|delete|remove|end|kill|turn off) (?:the |my |that |all (?:the |my )?)?timers?") != nil { return ("timer", ["action": "cancel"]) }
        if m("how (?:much time|long|much longer)(?: is| do i have|'s)?(?: left| to go)?(?: (?:on|in|for) (?:the |my )?timer)?|(?:check )?(?:the |my )?timer") != nil, s.contains("timer") || s.contains("left") { return ("timer", ["action": "left"]) }
        if let g = m("(?:set |start )?(?:a |an )?(?:timer (?:for )?)?([a-z0-9.]+)[ -](second|sec|minute|min|hour)s?(?: timer)?"), s.contains("timer"), let n = number(g[0]) {
            return ("timer", ["minutes": n * (g[1].hasPrefix("s") ? 1 / 60 : g[1].hasPrefix("h") ? 60 : 1)])
        }

        if let g = m("(?:switch to|use|open|go to|change to|pull up)(?: up)?(?: chrome)?(?: with| in| as| on)? (?:the |my )?(.+?) (?:chrome )?profile(?: (?:on|in) chrome)?|(?:open|start) (?:google )?chrome (?:with|in|as|on) (?:the |my )?(.+?)(?: profile)?") {
            let n = g[0].isEmpty ? g[1] : g[0]
            if !["the", "my", "a", "this", "that", "other", "new", "another", "chrome", "different"].contains(n) { return ("chrome", ["action": "profile", "target": n]) }
        }
        if m("close (?:this |the |the current |current )?tab") != nil { return ("chrome", ["action": "close"]) }
        if m("(?:open (?:a )?)?new tab") != nil { return ("chrome", ["action": "new"]) }
        // In another app these are that app's, not those of a browser behind it
        if m("go back|back") != nil { return away ? nil : ("chrome", ["action": "back"]) }
        if m("go forward") != nil { return away ? nil : ("chrome", ["action": "forward"]) }
        if m("(?:reload|refresh)(?: (?:the |this )?(?:page|tab))?") != nil { return away ? nil : ("chrome", ["action": "reload"]) }
        if let g = m("close (?:the |my )?(.+) tab") { return ("chrome", ["action": "close", "target": g[0]]) }
        if let g = m("(?:open|go to|go in|go into|switch to|pull up|click on|click|show)(?: up)?(?: me)? (?:the |my |our )?(.+?)(?: discord)? server(?: (?:on|in) discord)?|(?:open|go to|switch to|pull up)(?: up)? (?:the |my |our )?(.+?) discord") {
            let n = g[0].isEmpty ? g[1] : g[0]
            if !["the", "my", "a", "this", "that", "new", "web", ""].contains(n) { return ("site", ["site": "discord", "action": "open", "server": n]) }
        }
        if let g = m("(?:switch to|go to|show|open) (?:the |my )?(.+) tab"), !["next", "previous", "last", "closed", "last closed", "first", "other"].contains(g[0]) { return ("chrome", ["action": "switch", "target": g[0]]) }
        if m("(?:open|check|show)(?: me)? (?:my )?(?:x|twitter) notifications|check (?:my )?notifications on (?:x|twitter)") != nil { return ("site", ["site": "x", "action": "notifications"]) }
        if m("(?:open|show|check)(?: me)? (?:my )?unread (?:emails?|mail)") != nil { return ("site", ["site": "gmail", "action": "unread"]) }

        if let g = m("(?:open|launch|start|load|visit|go to|go on|go onto|go over to|get on|get onto|get me on|hop on|hop onto|jump on|jump onto|head to|head over to|take me to|bring me to|put me on|switch to|go back to|go back on|back to|head back to|pull up|bring up|show me|show)(?: up)?(?: to)? (?:the |my )?(.+?)(?: app| website| real quick)?") {
            let t = ["cloud", "claud", "clawed", "clod"].contains(g[0]) ? "claude" : g[0]
            // On this Mac as an app of its own: that one, not the website
            if Mac.sites[t] != nil, let u = Mac.findApp(t, exact: true), Mac.isOwnApp(u) { return ("open_app", ["name": t]) }
            if s.hasSuffix(" app"), app(t) { return ("open_app", ["name": t]) }
            if Mac.sites[t] != nil { return ("chrome", ["action": "open", "target": t]) }
            if t.range(of: "^[a-z0-9-]+(\\.[a-z0-9-]+)*\\.(com|org|net|io|ai|co|dev|gov|edu|app|gg|tv|me|xyz)$", options: .regularExpression) != nil { return ("chrome", ["action": "open", "target": t]) }
            if app(t) { return ("open_app", ["name": t]) }
            if let n = Names.site(t) { return ("chrome", ["action": "open", "target": n]) }
        }
        if let g = m("(?:quit|close|exit) (.+)"), g[0] != "alice", app(g[0]) { return ("quit_app", ["name": g[0]]) }
        return Quick.match(s)
    }

    /// Not a name yet, only that there will be one.
    private static let vague: Set<String> = ["up", "for", "me", "this", "that", "it", "one", "something", "a", "some", "this song", "that song", "the song", "a song", "this video", "that video", "a video", "the video", "this one", "that one", "another one", "another", "songs", "some songs", "music", "some music", "the next one", "the second one", "the third one", "the last one", "the other one"]
    static func number(_ s: String) -> Double? {
        if let d = Double(s) { return d }
        let w = ["a": 1.0, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "twelve": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "sixty": 60, "ninety": 90]
        return w[s]
    }
}
