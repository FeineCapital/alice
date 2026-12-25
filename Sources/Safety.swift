import Foundation

/// Rules enforced in code, whatever the model asks for.
enum Safety {
    static let risky = try! NSRegularExpression(pattern: "\\b(send|post|reply|tweet|repost|retweet|quote|publish|submit|comment|share|forward|delete|remove|discard|trash|erase|empty|unsend|block|leave|pay|buy|purchase|order|checkout|check out|donate|tip|transfer|withdraw|deposit|swap|trade|sell|bid|subscribe|confirm|approve|sign|ok|yes|continue|done|call|install|uninstall|reset|log out|sign out|shut down|restart)\\b", options: .caseInsensitive)

    /// Whether a chat message may go out without asking. Only when the user turned that on, and only when the words are the user's own,
    /// or nothing from outside (a page, an email, a chat) was read that could have put words in Alice's mouth.
    static func maySend(on: Bool, chat: Bool, text: String, said: [String], readOutside: Bool) -> Bool {
        guard on, chat, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !looksLikeCard(text) else { return false }
        return !readOutside || ownWords(text, said)
    }
    static func ownWords(_ text: String, _ said: [String]) -> Bool {
        func words(_ s: String) -> [String] { s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'")).inverted).filter { !$0.isEmpty } }
        // A link or address the user never said is not their words, however short the rest is
        if text.range(of: "https?://|www\\.|@[a-z0-9]+\\.", options: [.regularExpression, .caseInsensitive]) != nil { return false }
        let w = words(text), mine = Set(said.flatMap(words))
        return !w.isEmpty && Double(w.filter(mine.contains).count) / Double(w.count) >= 0.75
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
