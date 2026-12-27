import AppKit

/// Types what the user is saying while they are still saying it, at one even pace.
/// The recognizer may change its mind about the last words, so those are put right with the delete key, the way a person would.
@MainActor final class Typist {
    /// Press Return when they are done, because they asked for a message and not only for typing.
    private(set) var send: Bool
    let app: String?
    /// Everything they said for this, in case Claude has to take over.
    private(set) var said: [Int: String] = [:]
    private var before: [String] = [], now: [String] = [], final = false
    private(set) var over = false, spokeAt = Date()
    private(set) var have: [Character] = []
    private var want: [Character] = [], credit = 0.0
    var text: String { String(want) }
    var sentence: String { said.sorted { $0.key < $1.key }.map(\.value).joined(separator: " ") }
    var isEven: Bool { have == want }
    /// They went on after a pause.
    var goesOn: Bool { !before.isEmpty }

    init(send: Bool, app: String?) { self.send = send; self.app = app }

    /// Ways to say that it can go out now.
    private static let go: [[String]] = {
        let ways = ["send it", "send that", "send this", "send the message", "hit send", "press send", "click send", "hit enter", "press enter", "hit return", "press return"]
        var all: [String] = ["and send", "and then send"]
        for w in ways { all.append(w); for b in ["and", "then", "and then", "okay", "now"] { all.append(b + " " + w) } }
        return all.map { $0.components(separatedBy: " ") }
    }()
    /// How many of the last words are such a phrase, or may still become one.
    static func going(_ w: [String]) -> (words: Int, whole: Bool) {
        let p = w.map { Live.key($0) }
        for n in stride(from: min(5, p.count), to: 0, by: -1) {
            let end = Array(p.suffix(n))
            if go.contains(end) { return (n, true) }
            if go.contains(where: { $0.count > n && Array($0.prefix(n)) == end }) { return (n, false) }
        }
        return (0, false)
    }

    func hear(_ words: [String], id: Int, all: String, settled: Bool, final: Bool) {
        said[id] = all
        if words != now { spokeAt = Date() }
        now = words; over = final; self.final = final
        let g = Self.going(words)
        // The newest word often still changes, and "and send it" isn't part of the message
        var w = words
        if g.whole && (settled || final) { w.removeLast(g.words); if final { send = true } } else if !final { w.removeLast(max(g.words, settled ? 0 : min(1, w.count))) }
        want = Array(Self.tidy(before + w, whole: final))
        if final { before += w; now = [] }
    }
    /// Nothing more comes, and nothing is sent.
    func finish() { send = false; over = true; final = true; closed = true }
    private(set) var closed = false
    /// They are talking again, so it isn't over yet.
    func again() { over = false; spokeAt = Date() }

    static func tidy(_ w: [String], whole: Bool) -> String {
        let quick: Set<String> = ["um", "uh", "uhm", "umm", "uhh"]
        var t = w.filter { !quick.contains($0.lowercased()) }.map { $0 == "i" || $0.hasPrefix("i'") || $0.hasPrefix("i\u{2019}") ? "I" + $0.dropFirst() : $0 }.joined(separator: " ")
        if let f = t.first { t = f.uppercased() + t.dropFirst() }
        if whole, w.count > 2, let l = t.last, l.isLetter || l.isNumber,
           t.range(of: "^(?:(?:hey|hi|okay|so|and|also|claude|well)[, ]+)*(?:what|who|when|where|why|how|which|can|could|do|does|did|is|are|will|would|should|have|has)\\b", options: [.regularExpression, .caseInsensitive]) != nil { t += "?" }
        return t
    }

    /// The next keys: how many to delete, then what to type. Called sixty times a second. The more is waiting, the faster it goes, without jumps.
    func step() -> (back: Int, add: String) {
        guard have != want else { credit = 0; return (0, "") }
        let same = zip(have, want).prefix { $0 == $1 }.count, wrong = have.count - same, left = wrong + want.count - same
        credit += max(final ? 45 : 22, min(200, Double(left) * 4.5)) / 60
        let n = Int(credit); guard n > 0 else { return (0, "") }
        credit -= Double(n)
        if wrong > 0 { let k = min(wrong, n + 1); have.removeLast(k); return (k, "") }
        let add = want[have.count..<min(want.count, have.count + n)]
        have += add; return (0, String(add))
    }
}
