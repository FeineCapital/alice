import Foundation

/// Puts Claude's reply back together while it is still arriving, and hands out the words as they come.
struct Reply {
    enum Heard: Equatable { case words(String), note(String), step, search }
    private var message: [String: Any] = [:], blocks: [Int: [String: Any]] = [:], json: [Int: String] = [:]
    /// The words since the last step.
    private var said = ""
    private(set) var done = false, problem: String?
    /// What the API writes in place of a note that got cut off.
    private static let cut = "This part of the response was interrupted before it finished."

    mutating func take(_ e: [String: Any]) -> Heard? {
        let i = (e["index"] as? NSNumber)?.intValue ?? 0
        switch e["type"] as? String {
        case "message_start": message = e["message"] as? [String: Any] ?? [:]
        case "content_block_start":
            guard let b = e["content_block"] as? [String: Any] else { return nil }
            blocks[i] = b
            if ["tool_use", "server_tool_use"].contains(b["type"] as? String ?? "") { json[i] = ""; said = ""; return b["type"] as? String == "server_tool_use" ? .search : .step }
            if b["type"] as? String == "text", let t = b["text"] as? String, !t.isEmpty { said += t; return .words(said) }
        case "content_block_delta":
            guard let d = e["delta"] as? [String: Any], var b = blocks[i] else { return nil }
            func add(_ k: String) -> String { let t = d[k] as? String ?? ""; b[k] = (b[k] as? String ?? "") + t; return t }
            var out: Heard?
            switch d["type"] as? String {
            case "text_delta": let t = add("text"); said += t; if !t.isEmpty { out = .words(said) }
            case "thinking_delta": let t = add("thinking"), all = b["thinking"] as? String ?? ""; if !t.isEmpty, all != Self.cut { out = .note(all) }
            case "signature_delta": _ = add("signature")
            case "input_json_delta": json[i, default: ""] += d["partial_json"] as? String ?? ""
            case "citations_delta": if let c = d["citation"] { b["citations"] = (b["citations"] as? [Any] ?? []) + [c] }
            default: break
            }
            blocks[i] = b
            return out
        case "content_block_stop":
            if let j = json[i], !j.isEmpty {
                if let v = try? JSONSerialization.jsonObject(with: Data(j.utf8)) as? [String: Any] { blocks[i]?["input"] = v } else { problem = "cut" }
            }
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
    /// A note is a sentence or two. The bubble has room for the first.
    static func short(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > 110, let r = t.range(of: "[.!?] ", options: .regularExpression) else { return t }
        return String(t[..<r.lowerBound]) + "."
    }
}

/// Lines for the bubble: evenly filled, so no word is left alone, and settled before they are typed, so nothing jumps.
enum Lines {
    struct Row: Equatable { let text: String, part: Int }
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
        return out.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .map { $0.replacingOccurrences(of: "^[-*\u{2022}] +", with: "", options: .regularExpression) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
    /// `open`: more is coming. Only the start of an unfinished part is given out, the words that sit on its first line whatever follows.
    static func rows(_ s: String, open: Bool, most: CGFloat, width: (String, Int) -> CGFloat) -> [Row] {
        let ended = s.last.map { $0.isNewline } ?? true
        let parts = tidy(s).components(separatedBy: "\n").filter { !$0.isEmpty }
        var out: [Row] = []
        for (n, p) in parts.enumerated() {
            var words = p.split(separator: " ").map(String.init)
            if open, !ended, n == parts.count - 1 {
                if let c = s.last, !c.isWhitespace, !".!?,:;".contains(c) { words = Array(words.dropLast()) }
                let first = start(words, most, n, width)
                if !first.isEmpty { out.append(Row(text: first.joined(separator: " "), part: n)) }
            } else { out += even(words, most, n, width).map { Row(text: $0, part: n) } }
        }
        return out
    }
    private static func start(_ w: [String], _ most: CGFloat, _ n: Int, _ width: (String, Int) -> CGFloat) -> [String] {
        var k = min(1, w.count); while k < w.count, width(w[0...k].joined(separator: " "), n) <= most * 0.36 { k += 1 }
        return Array(w.prefix(k))
    }
    private static func fill(_ w: [String], _ room: CGFloat, _ n: Int, _ width: (String, Int) -> CGFloat) -> [String] {
        var out: [String] = [], line = ""
        for x in w { let next = line.isEmpty ? x : line + " " + x; if line.isEmpty || width(next, n) <= room { line = next } else { out.append(line); line = x } }
        return line.isEmpty ? out : out + [line]
    }
    /// The narrowest block that needs no extra line.
    private static func even(_ w: [String], _ most: CGFloat, _ n: Int, _ width: (String, Int) -> CGFloat) -> [String] {
        let full = fill(w, most, n, width)
        guard full.count > 1 else { return full }
        var room = max(width(w.joined(separator: " "), n) / CGFloat(full.count), width(start(w, most, n, width).joined(separator: " "), n))
        while room < most { let t = fill(w, room, n, width); if t.count == full.count { return t }; room += most / 60 }
        return full
    }
}
