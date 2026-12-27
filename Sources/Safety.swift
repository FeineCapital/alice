import Foundation

/// Rules enforced in code, whatever the model asks for.
enum Safety {
    static let risky = try! NSRegularExpression(pattern: "\\b(send|post|reply|tweet|repost|retweet|quote|publish|submit|comment|share|forward|delete|remove|discard|trash|erase|empty|unsend|block|leave|pay|buy|purchase|order|checkout|check out|donate|tip|transfer|withdraw|deposit|swap|trade|sell|bid|subscribe|confirm|approve|sign|ok|yes|continue|done|call|install|uninstall|reset|log out|sign out|shut down|restart)\\b", options: .caseInsensitive)

    /// The word for the button: what it does, in one word, however long the site's own label is.
    static func act(_ verb: String) -> String {
        guard verb.count > 12 else { return verb }
        if let r = verb.range(of: "\\b(\(kinds.map(\.label).joined(separator: "|"))|pay|buy|order|purchase|subscribe|confirm|approve|allow|save|update|create|add|continue)\\b", options: [.regularExpression, .caseInsensitive]) { return verb[r].prefix(1).uppercased() + verb[r].dropFirst().lowercased() }
        return "Do it"
    }
    enum Go: Equatable { case ask, now, after(Double) }
    /// Money, and closing an account. These always get a yes, which can be spoken.
    static let grave = "\\b(pay|buy|purchase|order|check ?out|donate|tip|transfer|withdraw|deposit|swap|trade|sell|bid|subscribe|upgrade|renew|rent|book|reserve|deactivate|close account|delete (my |your )?account)\\b"
    /// `sure`: words that can only mean doing it. `maybe`: words that are also things ("read my email"), so they count only where a command goes.
    private static let kinds: [(label: String, sure: String, maybe: String, wait: Double)] = [
        ("delete|remove|discard|trash|bin|erase|empty|clear(?! (?:the |my |this )?(?:hand|table|board|bets?|chips|search|filters?|selection|screen)\\b)|unsend|uninstall|forget|archive|unsubscribe|leave|block|reset", "delete|deleting|remove|removing|get rid|erase|discard|unsend|uninstall|unsubscribe|throw (\\w+ )?(away|out)|take (\\w+ )?(down|off)", "trash|bin|empty|clear|clean|forget|archive|leave|block|reset|toss|drop", 3),
        ("send|post|reply|tweet|comment|share|forward|publish|submit|quote|repost|retweet|invite|call", "send|sending|respond|tell|let (\\w+ ){1,3}know|forward|publish|submit|write|draft|dm|invite|repost|retweet|have (\\w+ ){1,3}(do|make|add|fix|change|build|check|look|write|run|help)|get (\\w+ ){1,3}to",
         "reply|answer|e-?mail|mail|message|text|post|tweet|comment|share|say|ask|quote|type|enter|index|request|call|ping|put|paste|drop|hand|shoot|pass|fire|run|start|make|create|build|add|fix|change|update|handle|deal|take care|finish|do (it|that|this|so)|go ahead|go for it|continue|keep going|again|try|explain|describe|remind|apply|thank|congratulate|wish|report|upload|attach|follow up|bump|nudge|suggest|propose|offer|confirm|decline|rsvp|schedule|notify|warn|introduce|apologize|use|give", 2),
        ("authorize|approve|grant|allow|agree|accept|sign(?! ?(in|out|up))", "authorize|approve|grant|allow|agree|accept|connect|link|log ?in|sign ?in|sign ?up|set ?up|register|join|enroll", "add|install|enable|turn on|create|finish|sign|start|make", 3),
        ("log ?in|sign ?in|log ?out|sign ?out|sign ?up", "log ?in|sign ?in|log ?out|sign ?out|log me|sign me|sign ?up", "", 0), ("install", "install", "update|get", 0), ("restart|shut ?down", "restart|reboot|shut ?down", "", 3),
        ("drag", "drag|move", "put|drop|place", 0), ("draw", "draw|sketch", "sign", 0)]
    /// Did the user tell her to do this, in one of these sentences? "Don't delete it" is a no.
    static func told(_ sure: String, _ maybe: String, _ said: [String]) -> Bool {
        let no = "\\b(don't|dont|do not|never|without|not)( ever| even| just)? "
        // The newest word on it counts: a "don't send it" is not undone by an older "send it"
        for raw in said.reversed() {
            let all = raw.lowercased().replacingOccurrences(of: "\u{2019}", with: "'"), s = all.replacingOccurrences(of: no + "\\w+", with: " ", options: .regularExpression)
            func has(_ p: String, _ t: String) -> Bool { t.range(of: p, options: .regularExpression) != nil }
            if has("\\b(\(sure))\\b", s) || !maybe.isEmpty && has("(^|\\b(and|then|to|please|you|just|also|alice|now|go|ok|okay|so|hey|yes|yeah)[ ,]+|[,.;:] *)(\(maybe))\\b", s) { return true }
            if has(no + "(\(sure)\(maybe.isEmpty ? "" : "|" + maybe))\\b", all) { return false }
        }
        return false
    }
    /// Bypass permissions: what the user told her to do in their own words happens without another question. Things that can't be taken back show
    /// for a moment first, so "stop" still works. `ask` is then a question they answer out loud, with nothing to click. `label`: the button or act. `place`: the page, window or person. `said`: what the user said since asking for this.
    static func go(on: Bool, label: String, place: String, text: String, chat: Bool, said: [String]) -> Go {
        func has(_ s: String, _ p: String) -> Bool { s.range(of: "\\b(\(p))\\b", options: [.regularExpression, .caseInsensitive]) != nil }
        guard on, !looksLikeCard(text), label.range(of: grave, options: [.regularExpression, .caseInsensitive]) == nil, !has(place, "checkout|payment|billing|place your order") else { return .ask }
        if let k = kinds.first(where: { has(label, $0.label) }) {
            guard told(k.sure, k.maybe, said) || k.wait == 2 && ownWords(text, said) else { return .ask }      // nobody asked for this, maybe a page did
            if chat || k.wait == 2 && text.isEmpty { return .now }
            return k.wait > 0 ? .after(k.wait) : .now
        }
        // A plain OK, Continue or unlabeled button on the way to what was asked
        return .now
    }
    static func ownWords(_ text: String, _ said: [String]) -> Bool {
        func words(_ s: String) -> [String] { s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'")).inverted).filter { !$0.isEmpty } }
        // A link or address the user never said is not their words, however short the rest is
        if text.range(of: "https?://|www\\.|@[a-z0-9]+\\.", options: [.regularExpression, .caseInsensitive]) != nil { return false }
        let w = words(text), mine = Set(said.flatMap(words))
        return w.count > 3 && Double(w.filter(mine.contains).count) / Double(w.count) >= 0.75
    }

    /// Things that can be undone with one click, that the user just asked for in their own words. Saying "repost this" is the yes.
    static func askedFor(_ label: String, said: [String]) -> Bool {
        let own = said.suffix(3).joined(separator: " ").lowercased(), l = label.lowercased()
        return ["\\b(repost|retweet)", "\\b(like|unlike)\\b", "\\b(follow|unfollow)\\b", "\\bbookmark"].contains { p in
            [own, l].allSatisfy { $0.range(of: p, options: .regularExpression) != nil }
        }
    }

    /// Dragging within one app is free. Throwing something away, or handing it to another app, asks first.
    static func dragAsks(what: String, onto: [String], from: String?, to: String?) -> Bool {
        guard let from, let to else { return true }     // can't tell whose it is
        let finder = "com.apple.finder"
        if onto.contains(where: { $0.range(of: "\\b(trash|bin|recycle)\\b", options: [.regularExpression, .caseInsensitive]) != nil || isRisky($0) }) { return true }
        if from != finder, isRisky(what) { return true }
        return from != to
    }

    /// "I'm not a robot" and the like. Only the user answers these.
    static func isPersonCheck(_ s: String) -> Bool {
        s.range(of: "not a robot|slide (?:to|the)|slider to|drag the (?:slider|piece|puzzle)|puzzle piece|(i'?m|i am|you'?re|you are) (a )?human|captcha|verify you are|press (and|&) hold", options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func isRisky(_ label: String) -> Bool {
        let s = label.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
        return risky.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// Card numbers (Luhn) are never typed.
    static func looksLikeCard(_ s: String) -> Bool {
        let re = try! NSRegularExpression(pattern: "(?:\\d[ -]?){13,19}")
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            let d = s[Range(m.range, in: s)!].compactMap { $0.wholeNumberValue }
            var sum = 0
            for (i, n) in d.reversed().enumerated() { let x = i % 2 == 1 ? n * 2 : n; sum += x > 9 ? x - 9 : x }
            if sum % 10 == 0 { return true }
        }
        return false
    }
}
