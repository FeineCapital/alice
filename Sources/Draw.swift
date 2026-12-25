import Foundation

/// Turns what Claude wants to draw into smooth lines the mouse can follow: one list of points per stroke.
enum Draw {
    static func num(_ v: Any?) -> CGFloat? { (v as? NSNumber).map { CGFloat($0.doubleValue) } }

    /// `map` turns a screenshot position into a screen position; `scale` does the same for a radius.
    static func strokes(_ list: [[String: Any]], scale: CGFloat, map: (CGFloat, CGFloat) -> CGPoint) throws -> [[CGPoint]] {
        guard !list.isEmpty, list.count <= 80 else { throw Failure("Give 1 to 80 strokes.") }
        return try list.map { s in
            if let e = s["ellipse"] as? [String: Any], let x = num(e["x"]), let y = num(e["y"]), let rx = num(e["rx"]) {
                let c = map(x, y), a = rx * scale, b = (num(e["ry"]) ?? rx) * scale
                guard a > 0, b > 0, a < 3000, b < 3000 else { throw Failure("That size won't work.") }
                let from = num(e["from"]) ?? 0, to = num(e["to"]) ?? 360, whole = abs(to - from) >= 359
                // A full turn runs a little past its start, so no gap is left
                let end: CGFloat = whole ? from + (to >= from ? 366 : -366) : to
                let around: CGFloat = abs(end - from) / 360 * CGFloat.pi * (a + b), n = max(12, Int(around / 5))
                return (0...n).map { i -> CGPoint in
                    let deg: CGFloat = from + (end - from) * CGFloat(i) / CGFloat(n), t: CGFloat = deg * CGFloat.pi / 180
                    return CGPoint(x: c.x + a * cos(t), y: c.y + b * sin(t))
                }
            }
            let p = (s["points"] as? [[Any]] ?? []).compactMap { q -> CGPoint? in guard q.count == 2, let x = num(q[0]), let y = num(q[1]) else { return nil }; return map(x, y) }
            guard !p.isEmpty, p.count <= 400 else { throw Failure("Each stroke needs points or an ellipse.") }
            return even(s["straight"] as? Bool == true ? p : curve(p))
        }
    }

    /// A smooth line through every point.
    static func curve(_ p: [CGPoint]) -> [CGPoint] {
        guard p.count > 2 else { return p }
        var out = [p[0]]
        for i in 0..<(p.count - 1) {
            let a = p[max(0, i - 1)], b = p[i], c = p[i + 1], d = p[min(p.count - 1, i + 2)], n = max(4, Int(hypot(c.x - b.x, c.y - b.y) / 5))
            for k in 1...n {
                let t = CGFloat(k) / CGFloat(n), t2 = t * t, t3 = t2 * t
                func f(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                    let k1: CGFloat = c - a, k2: CGFloat = 2 * a - 5 * b + 4 * c - d, k3: CGFloat = 3 * b - a - 3 * c + d
                    let sum: CGFloat = 2 * b + k1 * t + k2 * t2 + k3 * t3
                    return sum / 2
                }
                out.append(CGPoint(x: f(a.x, b.x, c.x, d.x), y: f(a.y, b.y, c.y, d.y)))
            }
        }
        return out
    }
    /// Steps of about 5 points, so the line stays smooth at any size.
    static func even(_ p: [CGPoint]) -> [CGPoint] {
        guard var last = p.first else { return [] }
        var out = [last]
        for q in p.dropFirst() {
            let d = hypot(q.x - last.x, q.y - last.y), n = Int((d / 5).rounded(.up))
            if n > 0 { for k in 1...n { let t = CGFloat(k) / CGFloat(n); out.append(CGPoint(x: last.x + (q.x - last.x) * t, y: last.y + (q.y - last.y) * t)) } }
            last = q
        }
        return out
    }
}
