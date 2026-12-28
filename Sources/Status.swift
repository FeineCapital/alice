import AppKit

/// The word in the pill. One for each job, however many steps it takes: a word that jumps with every step looks like something is stuck.
enum Status {
    static let plain = "Working", thinking = "Thinking"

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
    /// For what she does by herself in one step, without Claude: Opening, Playing.
    static func word(_ tool: String, _ a: [String: Any]) -> String {
        let act = (a["action"] as? String ?? "").lowercased(), target = (a["target"] as? String ?? "").lowercased()
        switch tool {
        case "page_act", "app_act":
            return ["click": "Clicking", "type": "Typing", "key": "Typing", "scroll": "Scrolling", "select": "Choosing", "drag": "Dragging"][act] ?? plain
        case "mac": return Quick.word(a)
        case "press": return "Clicking"
        case "dictate": return "Writing"
        case "open_app", "memory": return "Opening"
        case "quit_app": return "Closing"
        case "volume": return "Adjusting"
        case "timer": return ["cancel": "Stopping the timer", "stop": "Stopping the timer", "left": "Checking"][act] ?? "Setting a timer"
        case "note": return "Taking a note"
        case "weather", "mac_info": return "Checking"
        case "remember": return "Remembering"
        case "forget": return "Forgetting"
        case "my_city": return "Saving"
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

    /// For a job Claude does, from what they asked: Reading or Looking when that is all it is, Thinking for a question or a chat, and Working for everything else.
    @MainActor static func job(_ said: String) -> String {
        let all = said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        let lead = "^(?:(?:hey|alice|ok|okay|alright|all right|yeah|well|um|uh|like|basically|i guess|i said|i meant|i mean|so|now|and|also|then|please|just|actually|quickly|go ahead and|go and|go|can you|could you|would you|will you|i want you to|i need you to|i'd like you to|i want to|i need to|help me(?: to)?|try to|try and|let's|you should|you can|for me)(?: *,? +))+"
        var read = false, look = false
        for p in all.replacingOccurrences(of: "[,.;!?]+ |,? \\b(?:and|then)\\b ", with: "\n", options: .regularExpression).components(separatedBy: "\n") {
            let s = p.trimmingCharacters(in: CharacterSet(charactersIn: " .,!?")).replacingOccurrences(of: lead, with: "", options: .regularExpression)
            func has(_ p: String) -> Bool { s.range(of: p, options: .regularExpression) != nil }
            if Eyes.wanted(p) != nil { look = true }
            else if has("^(?:read|summari[sz]e|skim|go over)\\b|\\bwhat (?:does|do|did) .*\\bsays?\\b|^what(?:'s| is) (?:on|in) (?:this|the|my) (?:page|article|email|message|post|site|website|calendar|schedule|inbox)\\b") { read = true }
            else if has("^(?:tell me|let me know|explain|find out|what|who|when|where|which|why|how|is|are|was|were|does|do (?:i|you|we|they)|did|am i|have (?:i|you)|you)\\b") { continue }
            else if Brain.isTask(s) { return plain }
        }
        return read ? "Reading" : look ? "Looking" : thinking
    }

    /// What can't be taken back is said by name: "Send" is Sending, "Delete service" is Deleting. Nil for any other button.
    static func pressing(_ button: String) -> String? {
        let b = Safety.act(button).lowercased(); guard !b.hasPrefix("add") else { return nil }
        return b.components(separatedBy: CharacterSet.letters.inverted).compactMap { ["send": "Sending", "post": "Posting", "publish": "Publishing", "reply": "Replying", "delete": "Deleting", "remove": "Removing", "pay": "Paying", "buy": "Buying", "order": "Ordering", "book": "Booking", "install": "Installing"][$0] }.first
    }
}
