import AppKit
import QuartzCore

/// Claude's look: warm paper, near-black ink, one clay accent, serif for what is said, hairlines instead of effects.
/// Colors follow the Mac's light or dark setting.
enum Style {
    private static func hex(_ h: Int, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
    private static func pair(_ light: NSColor, _ dark: NSColor) -> NSColor { NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light } }
    static let paper = pair(hex(0xFAF9F5), hex(0x262624)), card = pair(hex(0xFFFFFF), hex(0x30302E)), well = pair(hex(0xF0EEE6), hex(0x1F1E1D))
    static let ink = pair(hex(0x141413), hex(0xFAF9F5)), soft = pair(hex(0x6B6A64), hex(0xA8A59B)), line = pair(hex(0x1F1E1D, 0.13), hex(0xDEDCD1, 0.14))
    static let hover = pair(hex(0xF5F4ED), hex(0x3A3A37)), off = pair(hex(0xC9C7BD), hex(0x5A5954)), clay = hex(0xD97757), white = hex(0xFFFFFF)

    static func sans(_ s: CGFloat, _ w: NSFont.Weight = .regular) -> NSFont { .systemFont(ofSize: s, weight: w) }
    static func serif(_ s: CGFloat, _ w: NSFont.Weight = .regular) -> NSFont { let f = sans(s, w); return f.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: s) } ?? f }

    static func round(_ r: NSRect, _ radius: CGFloat) -> NSBezierPath { let k = min(radius, r.height / 2, r.width / 2); return NSBezierPath(roundedRect: r, xRadius: k, yRadius: k) }
    static func box(_ r: NSRect, _ radius: CGFloat, _ fill: NSColor, border: Bool = true) {
        fill.setFill(); round(r, radius).fill()
        if border { let p = round(r.insetBy(dx: 0.5, dy: 0.5), radius - 0.5); p.lineWidth = 1; line.setStroke(); p.stroke() }
    }
    static func shadow(_ r: NSRect, _ radius: CGFloat, blur: CGFloat, drop: CGFloat, _ a: CGFloat, _ body: NSColor = Style.white) {
        NSGraphicsContext.saveGraphicsState()
        let s = NSShadow(); s.shadowColor = .black.withAlphaComponent(a); s.shadowBlurRadius = blur; s.shadowOffset = NSSize(width: 0, height: -drop); s.set()
        body.setFill(); round(r, radius).fill(); NSGraphicsContext.restoreGraphicsState()
    }
    static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // The mark, on a 100 by 100 square measured from the top left: an uneven clay shape and a handwritten A.
    static func blob(_ r: NSRect) -> CGPath {
        path(r) { p, at in
            p.move(to: at(47, 9))
            p.addCurve(to: at(86, 37), control1: at(65, 8), control2: at(78, 20))
            p.addCurve(to: at(84, 74), control1: at(93, 52), control2: at(94, 63))
            p.addCurve(to: at(47, 92), control1: at(74, 85), control2: at(61, 93))
            p.addCurve(to: at(12, 58), control1: at(29, 91), control2: at(15, 76))
            p.addCurve(to: at(47, 9), control1: at(8, 33), control2: at(22, 10))
            p.closeSubpath()
        }
    }
    static func stroke(_ r: NSRect) -> CGPath {    // a cursive A: the letter, then its bar
        path(r) { p, at in
            p.move(to: at(2, 74))
            p.addCurve(to: at(50, 26), control1: at(20, 82), control2: at(38, 54))
            p.addCurve(to: at(64, 28), control1: at(56, 12), control2: at(64, 14))
            p.addCurve(to: at(74, 78), control1: at(64, 50), control2: at(65, 70))
            p.addCurve(to: at(97, 66), control1: at(82, 84), control2: at(91, 76))
            p.move(to: at(32, 60))
            p.addCurve(to: at(78, 52), control1: at(46, 55), control2: at(62, 60))
        }
    }
    private static func path(_ r: NSRect, _ make: (CGMutablePath, (CGFloat, CGFloat) -> CGPoint) -> Void) -> CGPath {
        let p = CGMutablePath(); make(p) { CGPoint(x: r.minX + $0 / 100 * r.width, y: r.maxY - $1 / 100 * r.height) }; return p
    }
}

/// A flat surface with a hairline edge.
class Slab: NSView {
    enum Kind { case none, card, panel, well, paper }
    var kind = Kind.none { didSet { needsDisplay = true } }
    var radius: CGFloat = 12 { didSet { needsDisplay = true } }
    convenience init(_ k: Kind, _ radius: CGFloat, _ r: NSRect = .zero) { self.init(frame: r); kind = k; self.radius = radius }
    override func draw(_ r: NSRect) {
        switch kind {
        case .none: break
        case .card: Style.box(bounds, radius, Style.card)
        case .panel: Style.box(bounds, radius, Style.paper)
        case .well: Style.box(bounds, radius, Style.well)
        case .paper: Style.paper.setFill(); bounds.fill()
        }
    }
}

/// Alice's mark. It breathes while listening, writes its line while working, and rests when paused.
/// The motion runs in the window server only while it is on screen.
final class Mark: NSView {
    enum Look { case full, listening, working, paused, off }
    var look = Look.full { didSet { if look != oldValue { needsDisplay = true; move() } } }
    private let pen = CAShapeLayer()
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; pen.fillColor = nil; pen.lineCap = .round; pen.lineJoin = .round; pen.isHidden = true; layer?.addSublayer(pen) }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }

    private var square: NSRect { let s = min(bounds.width, bounds.height); return NSRect(x: bounds.midX - s / 2, y: bounds.midY - s / 2, width: s, height: s) }
    private var wide: NSRect { square }

    override func draw(_ r: NSRect) {
        func fill(_ c: NSColor) { c.setFill(); let p = NSBezierPath(cgPath: Style.blob(square)); p.fill() }
        func write(_ box: NSRect, _ c: NSColor, _ w: CGFloat) { let p = NSBezierPath(cgPath: Style.stroke(box)); p.lineWidth = w; p.lineCapStyle = .round; p.lineJoinStyle = .round; c.setStroke(); p.stroke() }
        switch look {
        case .listening: fill(Style.clay)
        case .paused: fill(Style.off)
        case .full, .off:
            fill(look == .full ? Style.clay : Style.off)
            // A white A. On dark it runs past the shape; on light it stays inside, where it can be seen.
            let s = square, dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            if dark { write(NSRect(x: s.minX - s.width * 0.025, y: s.minY - s.width * 0.05, width: s.width * 1.05, height: s.width * 1.05), Style.white, s.width * 0.07) }
            else { write(NSRect(x: s.minX + s.width * 0.2, y: s.minY + s.width * 0.195, width: s.width * 0.6, height: s.width * 0.6), Style.white, s.width * 0.062) }
        case .working:
            #if TESTCLI
            write(wide, Style.clay, 2.2)
            #else
            if Style.still { write(wide, Style.clay, 2.2) }
            #endif
        }
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); move() }
    override func layout() { super.layout(); if look == .working || look == .listening { move() } }

    private func move() {
        #if !TESTCLI
        layer?.removeAnimation(forKey: "breathe"); pen.removeAllAnimations(); pen.isHidden = true
        guard window != nil, !Style.still, bounds.width > 0 else { return }
        if look == .listening {
            func at(_ s: CGFloat) -> CATransform3D { CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(bounds.midX, bounds.midY, 0), s, s, 1), -bounds.midX, -bounds.midY, 0) }
            let a = CABasicAnimation(keyPath: "sublayerTransform"); _ = a
            let b = CABasicAnimation(keyPath: "transform"); b.fromValue = at(0.86); b.toValue = at(1.04)
            b.duration = 1.1; b.autoreverses = true; b.repeatCount = .infinity; b.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); b.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            layer?.add(b, forKey: "breathe")
        } else if look == .working {
            pen.isHidden = false; pen.frame = bounds; pen.path = Style.stroke(wide); pen.lineWidth = 2.2; pen.strokeColor = Style.clay.cgColor
            func key(_ k: String, _ v: [CGFloat]) -> CAKeyframeAnimation { let a = CAKeyframeAnimation(keyPath: k); a.values = v; a.keyTimes = [0, 0.5, 0.62, 1]; a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 3); return a }
            let g = CAAnimationGroup(); g.animations = [key("strokeEnd", [0.02, 1, 1, 1]), key("strokeStart", [0, 0, 0, 0.98])]
            g.duration = 1.7; g.repeatCount = .infinity; g.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)
            pen.add(g, forKey: "write")
        }
        #endif
    }
}

/// Shared by controls that slide or fade: `amount` is animated by AppKit and then rests.
class Sliding: NSButton {
    @objc dynamic var amount: CGFloat = 0 { didSet { needsDisplay = true } }
    override class func defaultAnimation(forKey k: NSAnimatablePropertyKey) -> Any? { k == "amount" ? CABasicAnimation() : super.defaultAnimation(forKey: k) }
    private var goal: CGFloat = 0
    func slide(to v: CGFloat, _ secs: Double = 0.18) {
        guard v != goal else { return }
        goal = v
        guard window?.isVisible == true, !Style.still else { amount = v; return }
        NSAnimationContext.runAnimationGroup { $0.duration = secs; $0.timingFunction = CAMediaTimingFunction(name: .easeOut); animator().amount = v }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// An on/off switch, drawn 3 points inside its frame so the focus ring fits.
final class Toggle: Sliding {
    static let inset: CGFloat = 3, size = NSSize(width: 42, height: 28)
    override init(frame: NSRect) { super.init(frame: frame); setButtonType(.pushOnPushOff); isBordered = false; title = ""; setAccessibilityRole(.checkBox) }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ on: Bool) { state = on ? .on : .off; slide(to: on ? 1 : 0) }
    override func draw(_ r: NSRect) {
        let b = bounds.insetBy(dx: Self.inset, dy: Self.inset), d = b.height - 4
        let from = Style.off.usingColorSpace(.sRGB)!, to = Style.clay
        Style.box(b, 11, from.blended(withFraction: amount, of: to) ?? to, border: false)
        let k = NSRect(x: b.minX + 2 + (b.width - d - 4) * amount, y: b.minY + 2, width: d, height: d)
        Style.shadow(k, d / 2, blur: 2, drop: 1, 0.2)
        Style.white.setFill(); NSBezierPath(ovalIn: k).fill()
    }
    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: Self.inset, dy: Self.inset) }
    override func drawFocusRingMask() { Style.round(focusRingMaskBounds, 11).fill() }
}

/// A button: ink when it is the main choice, otherwise a hairline outline.
final class Chip: Sliding {
    static let inset: CGFloat = 3, height: CGFloat = 34
    var filled = false { didSet { needsDisplay = true } }
    var name = "" { didSet { title = name; needsDisplay = true } }
    init(_ t: String, _ target: AnyObject?, _ sel: Selector) {
        super.init(frame: .zero)
        isBordered = false; self.target = target; action = sel; name = t; title = t
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func mouseEntered(with e: NSEvent) { slide(to: 1, 0.12) }
    override func mouseExited(with e: NSEvent) { slide(to: 0, 0.2) }
    static let font = Style.sans(12.5, .medium)
    var fit: CGFloat { max(66, (name as NSString).size(withAttributes: [.font: Self.font]).width.rounded(.up) + 26) + Self.inset * 2 }
    override func draw(_ r: NSRect) {
        let b = bounds.insetBy(dx: Self.inset, dy: Self.inset), a = max(amount, isHighlighted ? 1 : 0)
        func mix(_ x: NSColor, _ y: NSColor, _ f: CGFloat) -> NSColor { let u = x.usingColorSpace(.sRGB)!, v = y.usingColorSpace(.sRGB)!; return u.blended(withFraction: f, of: v) ?? u }
        Style.box(b, 8, filled ? mix(Style.ink, Style.soft, a * 0.35) : mix(Style.card, Style.hover, a), border: !filled)
        Self.center(name, in: b, filled ? Style.paper : Style.ink)
    }
    static func center(_ t: String, in b: NSRect, _ c: NSColor) {
        let l = NSAttributedString(string: t, attributes: [.foregroundColor: c, .font: font]), s = l.size()
        l.draw(at: NSPoint(x: (b.midX - s.width / 2).rounded(), y: b.midY - s.height / 2))
    }
    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: Self.inset, dy: Self.inset) }
    override func drawFocusRingMask() { Style.round(focusRingMaskBounds, 8).fill() }
}

/// A quiet text button for the footer.
final class TextLink: NSButton {
    init(_ t: String, _ target: AnyObject?, _ sel: Selector) { super.init(frame: .zero); isBordered = false; self.target = target; action = sel; title = t; font = Style.sans(12); contentTintColor = Style.soft; sizeToFit() }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

/// Equal choices in one groove, with a tile that slides to the chosen one.
final class Segments: NSView {
    private final class Part: NSButton {
        var chosen = false { didSet { needsDisplay = true; setAccessibilityValue(chosen ? 1 : 0) } }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func draw(_ r: NSRect) { Chip.center(title, in: bounds, chosen || isHighlighted ? Style.ink : Style.soft) }
        override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: 2, dy: 2) }
        override func drawFocusRingMask() { Style.round(focusRingMaskBounds, 6).fill() }
    }
    private final class Tile: Sliding {
        var each: CGFloat = 0
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func draw(_ r: NSRect) {
            Style.box(bounds, 8, Style.well)
            let b = NSRect(x: each * amount + 2, y: 2, width: each - 4, height: bounds.height - 4)
            Style.shadow(b, 6, blur: 2, drop: 1, 0.08, Style.card); Style.box(b, 6, Style.card)
        }
    }
    static let height: CGFloat = 28
    private var parts: [Part] = [], tile = Tile()
    var onPick: ((Int) -> Void)?
    var chosen = -1 { didSet { for p in parts { p.chosen = p.tag == chosen }; tile.slide(to: CGFloat(chosen)) } }
    init(_ names: [String], each w: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: w * CGFloat(names.count), height: Self.height))
        tile.each = w; tile.frame = bounds; tile.isBordered = false; tile.title = ""; tile.refusesFirstResponder = true; tile.setAccessibilityElement(false); addSubview(tile)
        for (i, n) in names.enumerated() {
            let p = Part(frame: NSRect(x: w * CGFloat(i), y: 0, width: w, height: Self.height))
            p.isBordered = false; p.title = n; p.tag = i; p.target = self; p.action = #selector(tap(_:)); p.setAccessibilityRole(.radioButton)
            parts.append(p); addSubview(p)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func tap(_ p: Part) { onPick?(p.tag) }
}
