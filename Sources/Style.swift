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

    /// The logo for the menu bar. With the microphone off it turns gray, with a line through it, and follows the menu bar's color.
    static func menuIcon(off: Bool) -> NSImage {
        let i = NSImage(size: NSSize(width: 21, height: 18), flipped: false) { r in
            guard let g = NSGraphicsContext.current?.cgContext else { return false }
            let box = NSRect(x: 1.5, y: 0, width: 18, height: 18)
            g.setLineCap(.round); g.setLineJoin(.round)
            g.addPath(blob(box)); g.setFillColor(off ? CGColor(gray: 0, alpha: 0.55) : clay.cgColor); g.fillPath()
            // A touch heavier than the logo, so the A still reads this small. Off, it's cut out of the dot.
            if off { g.setBlendMode(.clear) }
            g.addPath(stroke(box)); g.setStrokeColor(white.cgColor); g.setLineWidth(1.7); g.strokePath()
            if off {
                g.move(to: CGPoint(x: 3, y: 1)); g.addLine(to: CGPoint(x: 18.5, y: 17)); g.setLineWidth(3.6); g.strokePath()
                g.setBlendMode(.normal); g.move(to: CGPoint(x: 3, y: 1)); g.addLine(to: CGPoint(x: 18.5, y: 17)); g.setStrokeColor(CGColor(gray: 0, alpha: 1)); g.setLineWidth(1.5); g.strokePath()
            }
            return true
        }
        i.isTemplate = off; i.accessibilityDescription = off ? "Alice, microphone off" : "Alice"
        return i
    }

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
    enum Kind { case none, card, panel, well, paper, ground }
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
        case .ground: Style.well.setFill(); bounds.fill()
        }
    }
}

/// Alice's mark. While listening, white bars on the dot jump with the voice, like a voice note.
/// While thinking, a handwritten line loops across it. The motion runs in the window server only while it is on screen.
final class Mark: NSView {
    enum Look { case full, listening, working, paused, off }
    var look = Look.full { didSet { if look != oldValue { needsDisplay = true; move() } } }
    /// How loud the voice is, 0 to 1.
    var level: CGFloat = 0
    private var link: CADisplayLink?, voice: CGFloat = 0, clock: CGFloat = 0, last: CFTimeInterval = 0
    private let dot = CALayer(), edge = CAShapeLayer(), pen = CAShapeLayer()

    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true
        pen.fillColor = nil; pen.lineCap = .round; pen.lineJoin = .round; pen.strokeColor = Style.white.cgColor
        dot.mask = edge; dot.isHidden = true; dot.addSublayer(pen); layer?.addSublayer(dot)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }

    private var square: NSRect { let s = min(bounds.width, bounds.height); return NSRect(x: bounds.midX - s / 2, y: bounds.midY - s / 2, width: s, height: s) }
    private var step: CGFloat { square.width * 0.4 }        // from one loop to the next
    private var weight: CGFloat { max(1.4, square.width * 0.075) }

    /// Five volume bars. `shake` gives each bar its own height, so they never move as one.
    private func bars(_ level: CGFloat, _ shake: [CGFloat]) -> CGPath {
        let p = CGMutablePath(), s = square.width, shape: [CGFloat] = [0.5, 0.8, 1, 0.72, 0.45]
        for i in 0..<5 {
            let x = square.midX + s * 0.01 + CGFloat(i - 2) * s * 0.13, h = s * (0.03 + 0.25 * min(1.1, max(0, level)) * shape[i] * shake[i])
            p.move(to: CGPoint(x: x, y: square.midY - h)); p.addLine(to: CGPoint(x: x, y: square.midY + h))
        }
        return p
    }
    private static let even: [CGFloat] = [1, 1, 1, 1, 1]
    /// Handwritten loops, a little slanted, one step wider than the dot on each side so they can flow without a seam.
    private func loops(_ level: CGFloat) -> CGPath {
        let p = CGMutablePath(), k = step / (2 * .pi), size = square.width * (0.135 + 0.115 * min(1, max(0, level))), n = 5
        for i in 0...(n * 36) {
            let t = CGFloat(i) / 36 * 2 * .pi, y = size * cos(t)
            let q = CGPoint(x: square.minX - step + k * t - size * 0.85 * sin(t) + y * 0.35, y: square.midY + y)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        return p
    }
    override func draw(_ r: NSRect) {
        func fill(_ c: NSColor) { c.setFill(); NSBezierPath(cgPath: Style.blob(square)).fill() }
        func write(_ path: CGPath, _ w: CGFloat) { let p = NSBezierPath(cgPath: path); p.lineWidth = w; p.lineCapStyle = .round; p.lineJoinStyle = .round; Style.white.setStroke(); p.stroke() }
        func inside(_ path: CGPath) { NSGraphicsContext.saveGraphicsState(); NSBezierPath(cgPath: Style.blob(square)).addClip(); write(path, weight); NSGraphicsContext.restoreGraphicsState() }
        #if TESTCLI
        let still = true
        #else
        let still = Style.still
        #endif
        switch look {
        case .listening: fill(Style.clay); if still { inside(bars(max(0.12, level), Self.even)) }
        case .working:
            fill(Style.clay)
            if still { inside(loops(0.55)) }
        case .paused: fill(Style.off); inside(loops(0.55))
        case .full, .off:
            fill(look == .full ? Style.clay : Style.off)
            // A white A. On dark it runs past the shape; on light it stays inside, where it can be seen.
            let s = square, dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            if dark { write(Style.stroke(NSRect(x: s.minX - s.width * 0.025, y: s.minY - s.width * 0.05, width: s.width * 1.05, height: s.width * 1.05)), s.width * 0.07) }
            else { write(Style.stroke(NSRect(x: s.minX + s.width * 0.2, y: s.minY + s.width * 0.195, width: s.width * 0.6, height: s.width * 0.6)), s.width * 0.062) }
        }
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); move() }
    override func layout() { super.layout(); if look == .working || look == .listening { move() } }

    /// Every frame the bars ease toward the voice while two slow waves travel through them, so they rise and fall like water.
    @objc private func flow(_ l: CADisplayLink) {
        let dt = CGFloat(min(0.05, max(0.001, l.timestamp - last))); last = l.timestamp
        voice += (level - voice) * (1 - exp(-dt * (level > voice ? 14 : 4.5)))      // quick to rise, slow to settle
        clock += dt * (1 + voice * 1.1)
        let wave = (0..<5).map { i -> CGFloat in
            let x = CGFloat(i), a = 0.5 + 0.5 * sin(clock * 5.2 - x * 0.95), b = 0.5 + 0.5 * sin(clock * 3.1 + x * 1.35)
            return 0.3 + 0.48 * a + 0.32 * b
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        pen.path = bars(0.16 + 0.9 * voice, wave)
        CATransaction.commit()
    }

    private func move() {
        #if !TESTCLI
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        pen.removeAllAnimations(); dot.isHidden = true
        link?.invalidate(); link = nil
        guard window != nil, !Style.still, bounds.width > 0, look == .listening || look == .working else { return }
        dot.isHidden = false; dot.frame = bounds; edge.frame = bounds; edge.path = Style.blob(square); pen.lineWidth = weight
        dot.contentsScale = window?.backingScaleFactor ?? 2; pen.contentsScale = dot.contentsScale
        pen.position = .zero
        if look == .listening {
            pen.path = bars(0.16, Self.even); last = CACurrentMediaTime()
            let l = displayLink(target: self, selector: #selector(flow(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60); l.add(to: .main, forMode: .common); link = l
        } else {
            pen.path = loops(0.55)
            let a = CABasicAnimation(keyPath: "position.x"); a.fromValue = 0; a.toValue = -step; a.duration = 1.0
            a.repeatCount = .infinity; a.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            pen.add(a, forKey: "flow")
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
    /// The main thing to press on a page.
    var big = false { didSet { needsDisplay = true } }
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
        Style.box(b, big ? 10 : 8, filled ? mix(Style.ink, Style.soft, a * 0.35) : mix(Style.card, Style.hover, a), border: !filled)
        Self.center(name, in: b, filled ? Style.paper : Style.ink, big ? Style.sans(14, .medium) : Self.font)
    }
    static func center(_ t: String, in b: NSRect, _ c: NSColor, _ font: NSFont = font) {
        let l = NSAttributedString(string: t, attributes: [.foregroundColor: c, .font: font]), s = l.size()
        l.draw(at: NSPoint(x: (b.midX - s.width / 2).rounded(), y: b.midY - s.height / 2))
    }
    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: Self.inset, dy: Self.inset) }
    override func drawFocusRingMask() { Style.round(focusRingMaskBounds, big ? 10 : 8).fill() }
}

/// A quiet text button, for the welcome screens.
final class TextLink: NSButton {
    init(_ t: String, _ target: AnyObject?, _ sel: Selector) { super.init(frame: .zero); isBordered = false; self.target = target; action = sel; title = t; font = Style.sans(12); contentTintColor = Style.soft; sizeToFit() }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

/// A quiet line in the sidebar: a small picture and a word or two.
final class SideLink: Sliding {
    static let height: CGFloat = 34
    private let symbol: String
    init(_ t: String, _ symbol: String, _ target: AnyObject?, _ sel: Selector) {
        self.symbol = symbol; super.init(frame: .zero)
        isBordered = false; self.target = target; action = sel; title = t
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func mouseEntered(with e: NSEvent) { slide(to: 1, 0.12) }
    override func mouseExited(with e: NSEvent) { slide(to: 0, 0.2) }
    override func draw(_ r: NSRect) {
        let a = max(amount, isHighlighted ? 1 : 0), from = Style.soft.usingColorSpace(.sRGB)!, c = from.blended(withFraction: a, of: Style.ink.usingColorSpace(.sRGB)!) ?? from
        if a > 0 { Style.card.withAlphaComponent(a).setFill(); Style.round(bounds, 8).fill() }
        if let i = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 13.5, weight: .regular).applying(.init(paletteColors: [c]))) {
            i.draw(in: NSRect(x: 20 - i.size.width / 2, y: bounds.midY - i.size.height / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let l = NSAttributedString(string: title, attributes: [.foregroundColor: c, .font: Style.sans(13.5)]); l.draw(at: NSPoint(x: 38, y: bounds.midY - l.size().height / 2))
    }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { Style.round(bounds, 8).fill() }
}

private func slimKnob(_ r: NSRect) { Style.off.setFill(); Style.round(r, 2).fill() }      // out here, because a scroller has a Style of its own
/// A thin, quiet scroll bar, the same whatever the Mac is set to.
final class SlimScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { self == SlimScroller.self }
    override class func scrollerWidth(for c: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat { 12 }
    override func drawKnobSlot(in r: NSRect, highlight: Bool) {}
    override func drawKnob() { let k = rect(for: .knob); slimKnob(NSRect(x: bounds.maxX - 8, y: k.minY + 3, width: 4, height: max(12, k.height - 6))) }
}
extension NSScrollView {
    /// Clear, with the thin bar only while it is of use.
    func slim() { drawsBackground = false; borderType = .noBorder; verticalScroller = SlimScroller(); hasVerticalScroller = true; autohidesScrollers = true; scrollerStyle = .overlay }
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
