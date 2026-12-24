import AppKit

// Draws every Alice logo, icon, banner and template from one set of shapes, as SVG and PNG.
// Positions are in pixels from the top left.

typealias P = (Double, Double)
struct Ink { static let clay = 0xD97757, paper = 0xFAF9F5, white = 0xFFFFFF, black = 0x141413, dark = 0x262624, card = 0x30302E, lavender = 0xCBCADB, soft = 0x6B6A64, softDark = 0xA8A59B }

/// Records shapes once and writes them as SVG and as PNG, so both always match.
final class Art {
    enum Item { case fill(CGPath, Int, Double), stroke(CGPath, Int, Double) }
    let w: Double, h: Double
    private(set) var items: [Item] = []
    init(_ w: Double, _ h: Double) { self.w = w; self.h = h }

    func fill(_ p: CGPath, _ c: Int, _ a: Double = 1) { items.append(.fill(p, c, a)) }
    func stroke(_ p: CGPath, _ c: Int, _ width: Double) { items.append(.stroke(p, c, width)) }
    func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ c: Int, _ a: Double = 1) {
        let k = min(r, w / 2, h / 2); fill(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: k, cornerHeight: k, transform: nil), c, a)
    }
    func frame(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ c: Int, _ line: Double) { stroke(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil), c, line) }

    enum Face { case serif, serifBold, sans, sansBold }
    private static func font(_ f: Face, _ s: Double) -> CTFont { CTFontCreateWithName(["Charter-Roman", "Charter-Bold", "HelveticaNeue", "HelveticaNeue-Medium"][[Face.serif, .serifBold, .sans, .sansBold].firstIndex(of: f)!] as CFString, s, nil) }
    static func width(_ t: String, _ s: Double, _ f: Face) -> Double { CTLineGetTypographicBounds(line(t, s, f), nil, nil, nil) }
    private static func line(_ t: String, _ s: Double, _ f: Face) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.font: font(f, s)])) }
    /// Text as outlines, so no font is needed to view it. `x` is the left edge, or the middle when centered; `y` is the baseline.
    func text(_ t: String, _ x: Double, _ y: Double, _ s: Double, _ f: Face, _ c: Int, center: Bool = false) {
        let p = CGMutablePath(), l = Self.line(t, s, f), x0 = center ? x - Self.width(t, s, f) / 2 : x
        for run in CTLineGetGlyphRuns(l) as! [CTRun] {
            let n = CTRunGetGlyphCount(run), used = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            var g = [CGGlyph](repeating: 0, count: n), at = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(), &g); CTRunGetPositions(run, CFRange(), &at)
            for i in 0..<n { if let q = CTFontCreatePathForGlyph(used, g[i], nil) { p.addPath(q, transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: x0 + at[i].x, ty: y)) } }
        }
        fill(p, c)
    }
    /// Breaks text into lines that fit. Returns the baseline after the last line.
    @discardableResult
    func block(_ t: String, _ x: Double, _ y: Double, _ s: Double, _ f: Face, _ c: Int, fit: Double, gap: Double = 1.25, center: Bool = false) -> Double {
        var y = y
        for para in t.components(separatedBy: "\n") {
            var row = ""
            for word in para.split(separator: " ").map(String.init) {
                let next = row.isEmpty ? word : row + " " + word
                if Self.width(next, s, f) > fit, !row.isEmpty { text(row, x, y, s, f, c, center: center); y += s * gap; row = word } else { row = next }
            }
            text(row, x, y, s, f, c, center: center); y += s * gap
        }
        return y
    }

    private static func d(_ p: CGPath) -> String {
        var s = ""; func n(_ v: CGFloat) -> String { let t = String(format: "%.2f", v); return t.contains(".") ? t.replacingOccurrences(of: "\\.?0+$", with: "", options: .regularExpression) : t }
        p.applyWithBlock { e in
            let q = e.pointee.points; func a(_ i: Int) -> String { n(q[i].x) + " " + n(q[i].y) }
            switch e.pointee.type {
            case .moveToPoint: s += "M" + a(0)
            case .addLineToPoint: s += "L" + a(0)
            case .addQuadCurveToPoint: s += "Q" + a(0) + " " + a(1)
            case .addCurveToPoint: s += "C" + a(0) + " " + a(1) + " " + a(2)
            case .closeSubpath: s += "Z"
            @unknown default: break
            }
        }
        return s
    }
    func svg() -> String {
        func n(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.2f", v) }
        var s = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(n(w)) \(n(h))\" width=\"\(n(w))\" height=\"\(n(h))\" fill=\"none\">\n"
        for i in items {
            switch i {
            case .fill(let p, let c, let a): s += "<path d=\"\(Self.d(p))\" fill=\"#\(String(format: "%06X", c))\"\(a < 1 ? " fill-opacity=\"\(a)\"" : "")/>\n"
            case .stroke(let p, let c, let k): s += "<path d=\"\(Self.d(p))\" stroke=\"#\(String(format: "%06X", c))\" stroke-width=\"\(n(k))\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>\n"
            }
        }
        return s + "</svg>\n"
    }
    func png(_ scale: Double = 1) -> Data {
        let W = Int((w * scale).rounded()), H = Int((h * scale).rounded())
        let g = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.translateBy(x: 0, y: Double(H)); g.scaleBy(x: scale, y: -scale); g.setLineCap(.round); g.setLineJoin(.round)
        func color(_ c: Int, _ a: Double) -> CGColor { CGColor(srgbRed: Double(c >> 16 & 255) / 255, green: Double(c >> 8 & 255) / 255, blue: Double(c & 255) / 255, alpha: a) }
        for i in items {
            switch i {
            case .fill(let p, let c, let a): g.addPath(p); g.setFillColor(color(c, a)); g.fillPath()
            case .stroke(let p, let c, let k): g.addPath(p); g.setStrokeColor(color(c, 1)); g.setLineWidth(k); g.strokePath()
            }
        }
        return NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!
    }
}

// MARK: the shapes, on a square 100 wide

enum Shape {
    static func curve(_ parts: [[P]], _ x: Double, _ y: Double, _ s: Double, close: Bool = false) -> CGPath {
        let p = CGMutablePath(), k = s / 100; func at(_ q: P) -> CGPoint { CGPoint(x: x + q.0 * k, y: y + q.1 * k) }
        for a in parts { p.move(to: at(a[0])); for i in stride(from: 1, to: a.count, by: 3) { p.addCurve(to: at(a[i + 2]), control1: at(a[i]), control2: at(a[i + 1])) }; if close { p.closeSubpath() } }
        return p
    }
    static let blob: [[P]] = [[(47, 9), (65, 8), (78, 20), (86, 37), (93, 52), (94, 63), (84, 74), (74, 85), (61, 93), (47, 92), (29, 91), (15, 76), (12, 58), (8, 33), (22, 10), (47, 9)]]
    static let A: [[P]] = [[(2, 74), (20, 82), (38, 54), (50, 26), (56, 12), (64, 14), (64, 28), (64, 50), (65, 70), (74, 78), (82, 84), (91, 76), (97, 66)], [(32, 60), (46, 55), (62, 60), (78, 52)]]
    /// "Alice" in the same hand as the A. 244 wide, baseline at 80.
    static let word: [[P]] = [
        [(2, 74), (20, 82), (38, 54), (50, 26), (56, 12), (64, 14), (64, 28), (64, 50), (65, 70), (74, 78), (82, 84), (91, 74), (98, 62),
         (109, 43), (121, 27), (118, 14), (115, 5), (106, 12), (105, 32), (104, 54), (102, 80), (114, 81), (122, 81), (129, 70), (134, 58),
         (136, 53), (138, 50), (139, 48), (137, 60), (133, 81), (144, 81), (152, 81), (157, 72), (162, 64)],
        [(187, 54), (181, 45), (166, 49), (162, 64), (159, 79), (174, 86), (187, 78), (200, 70), (216, 66), (217, 56), (217, 46), (205, 47), (203, 62), (201, 76), (210, 82), (220, 80), (230, 78), (237, 71), (242, 63)],
        [(32, 60), (46, 55), (62, 60), (78, 52)]]
    static let dot: P = (142, 32)
}

extension Art {
    /// The mark. `s` is the size of the orange shape's square.
    func mark(_ x: Double, _ y: Double, _ s: Double, line: Int = Ink.white, shape: Int = Ink.clay) {
        fill(Shape.curve(Shape.blob, x, y, s, close: true), shape)
        stroke(Shape.curve(Shape.A, x - s * 0.025, y + s * 0.0, s * 1.05), line, s * 0.07)
    }
    /// The mark with the A kept inside the shape, for light or busy backgrounds.
    func badge(_ x: Double, _ y: Double, _ s: Double, line: Int = Ink.white, shape: Int = Ink.clay) {
        fill(Shape.curve(Shape.blob, x, y, s, close: true), shape)
        stroke(Shape.curve(Shape.A, x + s * 0.2, y + s * 0.205, s * 0.6), line, s * 0.058)
    }
    /// The handwritten name. `h` is the height of the capital, `y` its top.
    func word(_ x: Double, _ y: Double, _ h: Double, _ c: Int) {
        let s = h / 0.68, top = y - s * 0.13
        stroke(Shape.curve(Shape.word, x - s * 0.02, top, s), c, s * 0.068)
        let r = s * 0.044; fill(CGPath(ellipseIn: CGRect(x: x - s * 0.02 + Shape.dot.0 * s / 100 - r, y: top + Shape.dot.1 * s / 100 - r, width: r * 2, height: r * 2), transform: nil), c)
    }
    static func wordWidth(_ h: Double) -> Double { h / 0.68 * 2.42 }
}
