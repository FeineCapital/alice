import AppKit

/// Timers, and a small countdown under the notch: only the numbers. It sits right under the pill when that is showing.
@MainActor
final class Timers {
    struct One: Equatable { let end: Date, label: String }
    private(set) var all: [One] = []
    /// Called when one runs out, with its label.
    var onEnd: ((String) -> Void)?
    /// The countdown came, went or moved, so what hangs below it has to follow.
    var onMove: (() -> Void)?
    private let panel = KeyPanel(NSRect(x: 0, y: 0, width: 80, height: Timers.height)), back = Slab(.panel, Timers.height / 2), digits = NSTextField(labelWithString: "")
    private var next: Timer?, glide: Timer?, y: CGFloat = 0, up = false, token = 0
    static let height: CGFloat = 34, gap = Pill.gap
    /// True while the pill is on screen.
    var under = false { didSet { if under != oldValue { move() } } }
    /// Room the countdown takes below the pill.
    var room: CGFloat { up ? Self.height + Self.gap : 0 }
    var view: NSView { back }
    var text: String { digits.stringValue }

    init() {
        panel.contentView = back; panel.hasShadow = true; panel.ignoresMouseEvents = true
        digits.font = .monospacedDigitSystemFont(ofSize: 16, weight: .medium); digits.textColor = Style.ink; digits.alignment = .center
        back.addSubview(digits); back.setAccessibilityElement(true); back.setAccessibilityRole(.staticText)
        #if !TESTCLI
        // Still counting after an update or a restart. One that ran out in the meantime is told, if that was only just now.
        for s in UserDefaults.standard.array(forKey: "timers") as? [[Any]] ?? [] {
            guard s.count == 2, let t = s[0] as? Double, let l = s[1] as? String else { continue }
            let o = One(end: Date(timeIntervalSince1970: t), label: l)
            if o.end > Date() { all.append(o) } else if o.end.timeIntervalSinceNow > -600 { DispatchQueue.main.async { self.onEnd?(l) } }
        }
        save(); DispatchQueue.main.async { self.tick() }
        #endif
    }
    private func save() {
        #if !TESTCLI
        if all.isEmpty { UserDefaults.standard.removeObject(forKey: "timers") } else { UserDefaults.standard.set(all.map { [$0.end.timeIntervalSince1970, $0.label] as [Any] }, forKey: "timers") }
        #endif
    }

    func start(_ secs: Double, _ label: String) {
        all.append(One(end: Date().addingTimeInterval(secs), label: label)); all.sort { $0.end < $1.end }
        save(); tick()
    }
    /// Stops the ones with this label, or all of them. Returns how many.
    @discardableResult func cancel(_ label: String = "") -> Int {
        let named = label.isEmpty ? [] : all.filter { $0.label.localizedCaseInsensitiveContains(label) }, gone = named.isEmpty ? all : named
        all.removeAll { gone.contains($0) }; save(); tick()
        return gone.count
    }
    /// 4:59, or 1:04:59 above an hour. It reads 0:01 for the whole last second.
    static func clock(_ left: Double) -> String {
        let s = max(0, Int(left.rounded(.up)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    private func tick() {
        next?.invalidate(); next = nil
        let now = Date(), over = all.filter { $0.end.timeIntervalSince(now) <= 0.02 }
        if !over.isEmpty { all.removeAll { over.contains($0) }; save(); for o in over { onEnd?(o.label) } }
        guard let first = all.first else {
            // The last one ends on 0:00 for a moment. Cancelled ones just go.
            if up { if !over.isEmpty { show("0:00", hot: true) }; hide(after: over.isEmpty ? 0 : 1.4) }
            return
        }
        // Soonest first. More than three would be a wall of numbers.
        show(all.prefix(3).map { Self.clock($0.end.timeIntervalSince(now)) }.joined(separator: "    "), hot: first.end.timeIntervalSince(now) <= 10)
        // Wakes only when a number changes
        let wait = all.prefix(3).map { o -> Double in let l = o.end.timeIntervalSince(now); return l - (l.rounded(.up) - 1) }.min() ?? 1
        let t = Timer(timeInterval: max(0.03, wait + 0.004), repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 0.02; RunLoop.main.add(t, forMode: .common); next = t
    }

    private func goal() -> CGFloat { NSScreen.current.underNotch - (under ? Pill.height + Self.gap : 0) - Self.height }
    private func lay() {
        let w = max(66, (digits.stringValue as NSString).size(withAttributes: [.font: digits.font!]).width.rounded(.up) + 34), h = Self.height
        panel.setFrame(NSRect(x: (NSScreen.current.frame.midX - w / 2).rounded(), y: y.rounded(), width: w, height: h), display: false)
        back.frame = NSRect(x: 0, y: 0, width: w, height: h); digits.frame = NSRect(x: 0, y: ((h - 20) / 2).rounded(), width: w, height: 20)
        panel.displayIfNeeded(); panel.invalidateShadow()
    }
    private func show(_ s: String, hot: Bool) {
        token += 1
        let wide = digits.stringValue.count != s.count
        digits.stringValue = s; digits.textColor = hot ? Style.clay : Style.ink; back.setAccessibilityValue(s); back.setAccessibilityLabel("Time left")
        if !up {
            up = true; glide?.invalidate(); glide = nil; y = goal(); lay(); panel.alphaValue = Style.still ? 1 : 0; panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = Style.still ? 0 : 0.3; panel.animator().alphaValue = 1 }
            onMove?(); return
        }
        if panel.alphaValue < 1 { NSAnimationContext.runAnimationGroup { $0.duration = 0; panel.animator().alphaValue = 1 } }
        // Another screen, or a different width
        if glide == nil, wide || abs(goal() - y) > 1 || abs(panel.frame.midX - NSScreen.current.frame.midX) > 1 { y = goal(); lay() } else { panel.displayIfNeeded() }
    }
    private func hide(after s: Double) {
        token += 1; let t = token
        DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in
            guard let self, t == self.token else { return }
            self.up = false; self.onMove?()
            self.panel.fade { [weak self] in if let s = self, s.token == t { s.panel.orderOut(nil) } }
        }
    }
    /// Makes room for the pill, or moves up when it's gone.
    private func move() {
        guard up else { return }
        glide?.invalidate(); glide = nil
        guard !Style.still else { y = goal(); lay(); return }
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated {
            guard let self else { return }
            let to = self.goal(); self.y += (to - self.y) * 0.15
            if abs(to - self.y) < 0.6 { self.glide?.invalidate(); self.glide = nil; self.y = to }
            self.lay()
        } }
        RunLoop.main.add(t, forMode: .common); glide = t
    }
    #if TESTCLI
    var frame: NSRect { panel.frame }
    var visible: Bool { panel.isVisible }
    func paint(_ a: NSAppearance?) { panel.appearance = a }
    #endif
}
