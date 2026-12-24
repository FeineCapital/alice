import Foundation

/// Rules enforced in code, whatever the model asks for.
enum Safety {
    static let risky = try! NSRegularExpression(pattern: "\\b(send|post|reply|tweet|repost|retweet|quote|publish|submit|comment|share|forward|delete|remove|discard|trash|erase|empty|unsend|block|leave|pay|buy|purchase|order|checkout|check out|donate|tip|transfer|withdraw|deposit|swap|trade|sell|bid|subscribe|confirm|approve|sign|ok|yes|continue|done|call|install|uninstall|reset|log out|sign out|shut down|restart)\\b", options: .caseInsensitive)

    /// "I'm not a robot" and the like. Only the user answers these.
    static func isPersonCheck(_ s: String) -> Bool {
        s.range(of: "not a robot|(i'?m|i am|you'?re|you are) (a )?human|captcha|verify you are|press (and|&) hold", options: [.regularExpression, .caseInsensitive]) != nil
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
