import Foundation

/// Puts Claude's reply back together while it is still arriving, and hands out the words as they come.
struct Reply {
    enum Heard: Equatable { case words(String), step(String) }
    private var message: [String: Any] = [:], blocks: [Int: [String: Any]] = [:], json: [Int: String] = [:]
    /// The words since the last step.
    private var said = ""
    private(set) var done = false, problem: String?
    /// Blocks that have arrived completely, and where a backup model took over.
    private var closed: Set<Int> = [], handedOver = -1
    /// The step that was just written completely, so it can start while the rest is still coming.
    private(set) var fresh: [String: Any]?

    mutating func take(_ e: [String: Any]) -> Heard? {
        let i = (e["index"] as? NSNumber)?.intValue ?? 0; fresh = nil
        switch e["type"] as? String {
        case "message_start": message = e["message"] as? [String: Any] ?? [:]
        case "content_block_start":
            guard let b = e["content_block"] as? [String: Any] else { return nil }
            blocks[i] = b; if b["type"] as? String == "fallback" { handedOver = i }
            if ["tool_use", "server_tool_use"].contains(b["type"] as? String ?? "") { json[i] = ""; said = ""; return .step(b["name"] as? String ?? "") }
            if b["type"] as? String == "text", let t = b["text"] as? String, !t.isEmpty { said += t; return .words(said) }
        case "content_block_delta":
            guard let d = e["delta"] as? [String: Any], var b = blocks[i] else { return nil }
            func add(_ k: String) -> String { let t = d[k] as? String ?? ""; b[k] = (b[k] as? String ?? "") + t; return t }
            var out: Heard?
            switch d["type"] as? String {
            case "text_delta": let t = add("text"); said += t; if !t.isEmpty { out = .words(said) }
            case "thinking_delta": _ = add("thinking")
            case "signature_delta": _ = add("signature")
            case "input_json_delta": json[i, default: ""] += d["partial_json"] as? String ?? ""
            case "citations_delta": if let c = d["citation"] { b["citations"] = (b["citations"] as? [Any] ?? []) + [c] }
            default: break
            }
            blocks[i] = b
            return out
        case "content_block_stop":
            if let j = json[i], !j.isEmpty {
                if let v = try? JSONSerialization.jsonObject(with: Data(j.utf8)) as? [String: Any] { blocks[i]?["input"] = v } else { problem = "cut"; return nil }
            }
            closed.insert(i); if blocks[i]?["type"] as? String == "tool_use" { fresh = blocks[i] }
        case "message_delta":
            for (k, v) in e["delta"] as? [String: Any] ?? [:] { message[k] = v }
            var u = message["usage"] as? [String: Any] ?? [:]     // these counts are running totals
            for (k, v) in e["usage"] as? [String: Any] ?? [:] where !(v is NSNull) { u[k] = v }
            message["usage"] = u
        case "message_stop": done = true
        case "error": problem = (e["error"] as? [String: Any])?["type"] as? String ?? "error"
        default: break
        }
        return nil
    }

    var whole: [String: Any] {
        var m = message; m["content"] = Self.kept(blocks.keys.sorted().compactMap { blocks[$0] }); return m
    }
    var tookOver: Bool { handedOver >= 0 }
    private func place(_ id: String) -> Int? { closed.first { blocks[$0]?["type"] as? String == "tool_use" && blocks[$0]?["id"] as? String == id } }
    /// Another step comes after this one.
    func after(_ id: String) -> Bool { place(id).map { p in blocks.contains { $0.key > p && $0.value["type"] as? String == "tool_use" } } ?? false }
    /// Still part of this answer. What came before a backup model took over isn't.
    func has(_ id: String) -> Bool { place(id).map { $0 > handedOver } ?? false }
    /// Everything up to and including one step, for when the rest never came.
    func upTo(_ id: String) -> [[String: Any]] {
        guard let end = place(id) else { return [] }
        return Self.kept(closed.filter { $0 <= end }.sorted().compactMap { blocks[$0] })
    }
    /// When a backup model took over partway, only some of what came before it may be sent back.
    static func kept(_ all: [[String: Any]]) -> [[String: Any]] {
        guard let last = all.lastIndex(where: { $0["type"] as? String == "fallback" }) else { return all }
        let answered = Set(all.compactMap { $0["tool_use_id"] as? String })
        return all.enumerated().filter { i, b in
            guard i < last else { return true }
            switch b["type"] as? String {
            case "tool_use", "thinking", "redacted_thinking", "connector_text": return false
            case "server_tool_use": return answered.contains(b["id"] as? String ?? "")
            default: return true
            }
        }.map(\.element)
    }

    /// True while it could still turn out to be a bare "ok", which isn't shown.
    static func maybeOK(_ s: String) -> Bool { let t = s.lowercased().trimmingCharacters(in: .whitespacesAndNewlines); return ["ok.", "okay."].contains { $0.hasPrefix(t) } }
    private static let trouble = try! NSRegularExpression(pattern: "\\?|\\b(?:but|except|however|instead|only|still|unless|until|needs?|not|no|none|nothing|unable|failed|missing|wrong|error|skipped|\\w+n['\u{2019}]t|cannot)\\b", options: .caseInsensitive)
    private static let done = try! NSRegularExpression(pattern: "^(?:(?:ok|okay|alright|great|just|i|i['\u{2019}]ve|i have|it['\u{2019}]s|your|the|and)[,.!]? )*(?:(?:all )?(?:done|set)|got it|on it|\\w{3,}ed|sent|put|made|wrote|drew|took|began|gone|opening|playing|sending|\\w+ (?:is|are|was|were|has been|have been) (?:now )?(?:done|set|sent|open|up|out|gone|on|off|playing|\\w{3,}ed))\\b", options: .caseInsensitive)
    private static let question = try! NSRegularExpression(pattern: "\\b(?:what|what['\u{2019}]s|who|who['\u{2019}]s|when|where|which|why|how|tell me|let me know|read|is there|are there|did|does|do i|is it|check|find out|look at|summari[sz]e|compare|explain|count)\\b", options: .caseInsensitive)
    static func asks(_ s: String) -> Bool { s.contains("?") || question.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    /// Nothing but "I did it". The pill showed that already, so it isn't said again. Problems, questions and answers always are.
    static func onlyDone(_ s: String, asked: String) -> Bool {
        func has(_ r: NSRegularExpression, _ t: String) -> Bool { r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return has(done, t) && !has(trouble, t) && !has(question, asked)
    }
}

/// One message for the bubble: evenly filled lines, so no word is left alone, and settled before they are typed, so nothing jumps.
enum Lines {
    /// Whatever comes in, one plain message comes out. Separate lines are joined into it as sentences.
    static func tidy(_ s: String) -> String {
        var out = "", last: Character = " "
        for c in s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "") {
            switch c {     // proper quotes, decided by what comes before, so they never change later
            case "\"": out.append(last.isWhitespace || "([".contains(last) ? "\u{201C}" : "\u{201D}")
            case "'": out.append(last.isWhitespace || "([".contains(last) ? "\u{2018}" : "\u{2019}")
            default: out.append(c)
            }
            last = c
        }
        let parts = out.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "^[-*\u{2022}] +", with: "", options: .regularExpression) }.filter { !$0.isEmpty }
        return parts.dropFirst().reduce(parts.first ?? "") { all, p in
            let end = all.last(where: { !"\u{201D}\u{2019})".contains($0) }) ?? "."
            return all + (".!?:,;\u{2026}".contains(end) ? " " : ". ") + p
        }
    }
    /// `open`: more is coming. Only the words that sit on the first line whatever follows are given out.
    static func rows(_ s: String, open: Bool, most: CGFloat, width: (String) -> CGFloat) -> [String] {
        var words = tidy(s).split(separator: " ").map(String.init)
        guard open else { return even(words, most, width) }
        if let c = s.last, !c.isWhitespace, !".!?,:;".contains(c) { words = Array(words.dropLast()) }
        let first = start(words, most, width)
        return first.isEmpty ? [] : [first.joined(separator: " ")]
    }
    private static func start(_ w: [String], _ most: CGFloat, _ width: (String) -> CGFloat) -> [String] {
        var k = min(1, w.count); while k < w.count, width(w[0...k].joined(separator: " ")) <= most * 0.36 { k += 1 }
        return Array(w.prefix(k))
    }
    private static func fill(_ w: [String], _ room: CGFloat, _ width: (String) -> CGFloat) -> [String] {
        var out: [String] = [], line = ""
        for x in w { let next = line.isEmpty ? x : line + " " + x; if line.isEmpty || width(next) <= room { line = next } else { out.append(line); line = x } }
        return line.isEmpty ? out : out + [line]
    }
    /// The narrowest block that needs no extra line.
    private static func even(_ w: [String], _ most: CGFloat, _ width: (String) -> CGFloat) -> [String] {
        let full = fill(w, most, width)
        guard full.count > 1 else { return full }
        var room = max(width(w.joined(separator: " ")) / CGFloat(full.count), width(start(w, most, width).joined(separator: " ")))
        while room < most { let t = fill(w, room, width); if t.count == full.count { return t }; room += most / 60 }
        return full
    }
}
