import AppKit

final class KeyPanel: NSPanel {
    var allowKey = false
    override var canBecomeKey: Bool { allowKey }
    init(_ r: NSRect) {
        super.init(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; hidesOnDeactivate = false
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none; isReleasedWhenClosed = false
    }
}

extension NSPanel {
    /// Fades in while settling down a few points.
    func appear() {
        guard !Style.still else { alphaValue = 1; orderFrontRegardless(); return }
        let end = frame
        setFrameOrigin(NSPoint(x: end.minX, y: end.minY + 6)); alphaValue = 0; orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.22; $0.timingFunction = CAMediaTimingFunction(name: .easeOut); animator().alphaValue = 1; animator().setFrame(end, display: true) }
    }
    func fade(_ done: @escaping () -> Void) {
        guard !Style.still else { done(); return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.14; animator().alphaValue = 0 }, completionHandler: done)
    }
}

/// Opens the settings when clicked, without taking focus first.
final class ClickView: Slab {
    var onClick: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func rightMouseDown(with event: NSEvent) { onClick?() }
    override func resetCursorRects() { if onClick != nil { addCursorRect(bounds, cursor: .pointingHand) } }
    override func accessibilityPerformPress() -> Bool { onClick?(); return onClick != nil }
}

/// The notch itself as a button. Black on black, so nothing shows, and it costs nothing while waiting.
@MainActor
final class Notch {
    private let panel = KeyPanel(.zero), view = ClickView()
    init(_ click: @escaping () -> Void) {
        view.onClick = click; view.wantsLayer = true; view.layer?.backgroundColor = NSColor.black.cgColor
        view.setAccessibilityElement(true); view.setAccessibilityRole(.button); view.setAccessibilityLabel("Alice settings")
        panel.contentView = view; place()
    }
    func place() {
        guard let s = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }), let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea, r.minX > l.maxX else { panel.orderOut(nil); return }
        // A little inside the notch, so no edge can show
        panel.setFrame(NSRect(x: l.maxX + 3, y: s.frame.maxY - s.safeAreaInsets.top + 3, width: r.minX - l.maxX - 6, height: s.safeAreaInsets.top - 3), display: true)
        panel.orderFrontRegardless()
    }
}

extension NSScreen {
    /// The screen in use, and the y just under its notch or menu bar.
    static var current: NSScreen { screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? main ?? screens[0] }
    var underNotch: CGFloat { frame.maxY - (safeAreaInsets.top > 0 ? safeAreaInsets.top : frame.maxY - visibleFrame.maxY) - 5 }
}

/// A small pill under the notch: one word, then the dot. White bars follow the voice while listening, a line loops while thinking.
/// Short notices such as "Mic off" show here for a moment too.
@MainActor
final class Pill: NSObject, NSTextFieldDelegate {
    enum Look { case listening, working, paused, typing }
    static let height: CGFloat = 42
    private let panel = KeyPanel(NSRect(x: 0, y: 0, width: 154, height: 39))
    private let back = ClickView(), mark = Mark(), word = NSTextField(labelWithString: ""), field = NSTextField()
    private var held: String?
    /// What she is doing right now, in a word or two.
    private var doing = Status.plain, changed = Date.distantPast, later: DispatchWorkItem?
    /// Each word stays long enough to be read.
    func now(_ s: String, start: Bool = false) {
        later?.cancel(); later = nil
        let left = start ? 0 : 1.3 - Date().timeIntervalSince(changed)
        guard left <= 0 else { let w = DispatchWorkItem { [weak self] in self?.now(s, start: true) }; later = w; DispatchQueue.main.asyncAfter(deadline: .now() + left, execute: w); return }
        guard s != doing || start else { return }
        doing = s; changed = Date()
        #if TESTCLI
        print("STATUS", s)
        #endif
        if notice == nil, base == .working { draw(.working) }
    }
    private var base: Look?, notice: DispatchWorkItem?, token = 0
    var onSubmit: ((String) -> Void)?, onEsc: (() -> Void)?, onClick: (() -> Void)?
    var view: NSView { back }

    override init() {
        super.init()
        panel.contentView = back; panel.hasShadow = true
        back.setAccessibilityRole(.button); back.kind = .panel
        word.font = Style.sans(16, .medium); word.textColor = Style.ink; word.setAccessibilityElement(false)
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.textColor = Style.ink; field.font = Style.sans(15)
        field.cell?.usesSingleLineMode = true; field.cell?.isScrollable = true
        field.delegate = self
        for v in [word, mark, field] { back.addSubview(v) }
    }

    func show(_ look: Look) {
        base = look
        if look == .typing { notice?.cancel(); notice = nil; type(); return }
        if notice == nil { draw(look) }     // a notice finishes first, then this shows
    }
    func hide() {
        base = nil; field.stringValue = ""; mark.level = 0
        if notice == nil { token += 1; mark.look = .off; panel.orderOut(nil) }
    }
    /// A few words, for a moment. Then whatever was there comes back.
    func say(_ s: String, off: Bool = false, secs: Double? = nil) {
        #if TESTCLI
        print("PILL", s)
        #endif
        guard base != .typing else { return }
        notice?.cancel()
        place(s, off ? .off : .full)
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.notice = nil
            if let b = self.base { self.draw(b); return }
            self.token += 1; let t = self.token
            self.panel.fade { [weak self] in if let s = self, s.token == t { s.panel.orderOut(nil) } }
        }
        notice = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (secs ?? 2.2 + Double(s.count) / 12), execute: w)
    }
    /// Something the user has to do. Stays until it is done.
    func hold(_ s: String?) {
        #if TESTCLI
        print("HOLD", s ?? "-")
        #endif
        held = s
        if notice == nil, let b = base { draw(b) }
    }
    func hear(_ level: CGFloat) { mark.level = level }

    private func draw(_ look: Look) {
        if let held { place(held, .full); return }
        switch look {
        case .listening: place("Listening", .listening)
        case .working: place(doing, .working)
        case .paused: place("Paused", .paused)
        case .typing: break
        }
    }
    /// The word, then the dot. When the word changes, the pill eases to its new width and the word fades over.
    private var width: CGFloat = 0, glide: Timer?
    private func lay(_ w: CGFloat) {
        let h = Self.height, scr = NSScreen.current
        width = w
        panel.setFrame(NSRect(x: (scr.frame.midX - w / 2).rounded(), y: scr.underNotch - h, width: w.rounded(), height: h), display: false)
        back.frame = NSRect(x: 0, y: 0, width: w.rounded(), height: h)
        mark.frame = NSRect(x: w.rounded() - 28 - 15, y: (h - 28) / 2, width: 28, height: 28)
        word.frame = NSRect(x: 20, y: ((h - 20) / 2).rounded(), width: max(0, mark.frame.minX - 20 - 6), height: 20)
        panel.displayIfNeeded(); panel.invalidateShadow()
    }
    #if TESTCLI
    /// What is wrong with how it looks right now, if anything.
    var trouble: String? {
        let tw = (word.stringValue as NSString).size(withAttributes: [.font: word.font!]).width
        if !panel.isVisible { return nil }
        if word.frame.width < tw { return "\"\(word.stringValue)\" is cut off: \(word.frame.width) for \(tw)" }
        if abs(panel.frame.width - back.frame.width) > 1 { return "pill \(panel.frame.width), inside \(back.frame.width)" }
        if mark.frame.maxX > panel.frame.width - 8 || mark.frame.minX < word.frame.minX + tw { return "dot in the wrong place" }
        return nil
    }
    #endif
    private func place(_ s: String, _ look: Mark.Look) {
        let tw = (s as NSString).size(withAttributes: [.font: word.font!]).width.rounded(.up) + 4, want = 20 + tw + 14 + 28 + 15
        let calm = panel.isVisible && panel.alphaValue == 1 && !panel.allowKey && field.isHidden && !Style.still && width > 0
        token += 1; glide?.invalidate(); glide = nil
        if calm, word.stringValue != s { word.wantsLayer = true; let t = CATransition(); t.type = .fade; t.duration = 0.28; word.layer?.add(t, forKey: "word") }
        word.lineBreakMode = .byClipping; word.stringValue = s; word.isHidden = false; field.isHidden = true; mark.look = look
        back.radius = Self.height / 2; back.onClick = { [weak self] in self?.onClick?() }
        back.setAccessibilityElement(true); back.setAccessibilityLabel("Alice: \(s). Opens settings.")
        panel.allowKey = false
        if panel.isKeyWindow { panel.orderOut(nil) }   // gives keyboard focus back to the app underneath
        guard panel.isVisible else {
            // Only a fade. A slide would keep pulling the pill back to this word's width if the next word comes quickly.
            lay(want); panel.alphaValue = Style.still ? 1 : 0; panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = Style.still ? 0 : 0.2; panel.animator().alphaValue = 1 }
            return
        }
        NSAnimationContext.runAnimationGroup { $0.duration = 0; panel.animator().alphaValue = 1 }
        panel.orderFrontRegardless()
        guard calm, abs(want - width) > 1 else { lay(want); return }
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated {
            guard let self else { return }
            let next = self.width + (want - self.width) * 0.2
            if abs(want - next) < 0.6 { self.glide?.invalidate(); self.glide = nil; self.lay(want) } else { self.lay(next) }
        } }
        RunLoop.main.add(t, forMode: .common); glide = t
    }
    private func type() {
        let size = NSSize(width: 450, height: 44), scr = NSScreen.current
        token += 1
        glide?.invalidate(); glide = nil; width = 0; back.frame = NSRect(origin: .zero, size: size)
        panel.setFrame(NSRect(x: scr.frame.midX - size.width / 2, y: scr.underNotch - size.height, width: size.width, height: size.height), display: false)
        panel.alphaValue = 1; word.isHidden = true; field.isHidden = false; field.stringValue = ""
        back.radius = 14; back.onClick = nil; back.setAccessibilityElement(false)
        mark.look = .full; mark.frame = NSRect(x: 14, y: 11, width: 22, height: 22)
        field.frame = NSRect(x: 46, y: 12, width: size.width - 62, height: 20)
        panel.allowKey = true
        panel.makeKeyAndOrderFront(nil); panel.makeFirstResponder(field)
        (field.currentEditor() as? NSTextView)?.insertionPointColor = Style.clay
        panel.invalidateShadow()
    }

    func control(_ c: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) { onEsc?(); return true }
        guard sel == #selector(NSResponder.insertNewline(_:)) else { return false }
        let t = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { onSubmit?(t) }
        return true
    }
}

/// Rows of text, each drawn exactly where it belongs.
private final class Typed: NSView {
    var rows: [(text: NSAttributedString, y: CGFloat)] = [] { didSet { needsDisplay = true; setAccessibilityValue(rows.map(\.text.string).joined(separator: "\n")) } }
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); setAccessibilityElement(true); setAccessibilityRole(.staticText) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ r: NSRect) { for x in rows { x.text.draw(at: NSPoint(x: 0, y: x.y)) } }
}

/// Under the pill. Only for answers, questions, confirmations and longer problems.
@MainActor
final class Bubble: NSObject {
    private let panel = KeyPanel(NSRect(x: 0, y: 0, width: 360, height: 80)), pad3: CGFloat = 16
    private var onOK: (() -> Void)?, onCancel: (() -> Void)?
    private var hideWork: DispatchWorkItem?
    private(set) var text = ""
    var view: NSView? { panel.contentView }

    func show(_ s: String, ok: String? = nil, autoHide: Double? = nil, onOK: (() -> Void)? = nil, onCancel: (() -> Void)? = nil) {
        hideWork?.cancel()
        text = s; self.onOK = onOK; self.onCancel = onCancel
        if ok == nil { type(s, more: false, stay: autoHide); return }
        quiet()
        let w: CGFloat = 340, pad: CGFloat = pad3, btn: CGFloat = ok == nil ? 0 : 42, inset: CGFloat = pad3
        let font = Style.sans(16, .medium), para = NSMutableParagraphStyle(); para.lineSpacing = 3
        let need = (s as NSString).boundingRect(with: NSSize(width: w - inset - pad, height: 1e5), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                attributes: [.font: font, .paragraphStyle: para]).height.rounded(.up) + 4
        let th = min(need, 420), h = th + pad * 2 + btn
        let v = Slab(.panel, 16, NSRect(x: 0, y: 0, width: w, height: h))
        let sv = NSScrollView(frame: NSRect(x: inset, y: pad + btn, width: w - inset - pad, height: th))
        sv.drawsBackground = false; sv.hasVerticalScroller = need > th
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: w - inset - pad, height: need))
        tv.textStorage?.setAttributedString(NSAttributedString(string: s, attributes: [.font: font, .paragraphStyle: para, .foregroundColor: Style.ink])); tv.drawsBackground = false
        tv.isEditable = false; tv.isSelectable = false; tv.textContainerInset = .zero; tv.textContainer?.lineFragmentPadding = 0
        sv.documentView = tv; v.addSubview(sv)
        if let ok {
            let yes = Chip(ok, self, #selector(okTap)), no = Chip("Cancel", self, #selector(cancelTap)); yes.filled = true
            yes.frame = NSRect(x: w - pad - yes.fit + Chip.inset, y: 13, width: yes.fit, height: Chip.height)
            no.frame = NSRect(x: yes.frame.minX - no.fit + 2, y: 13, width: no.fit, height: Chip.height)
            v.addSubview(yes); v.addSubview(no)
            // The answer can be spoken too
            let hint = NSTextField(labelWithString: "Or say yes or no"); hint.font = Style.sans(13); hint.textColor = Style.soft; hint.frame = NSRect(x: pad - 2, y: 21, width: max(0, no.frame.minX - pad - 4), height: 17); hint.lineBreakMode = .byClipping
            if hint.intrinsicContentSize.width <= hint.frame.width + 2 { v.addSubview(hint) }
        }
        panel.contentView = v; panel.hasShadow = true
        panel.ignoresMouseEvents = ok == nil && need <= th
        place(w, h, s, autoHide)
    }

    // Answers, questions and notes are typed out: the main point first, then any detail, smaller and softer, a little apart.
    private static let fonts = [Style.sans(16, .medium), Style.sans(15)], widest: CGFloat = 352, gap: CGFloat = 4, apart: CGFloat = 10, side: CGFloat = 24
    private static let tall = fonts.map { NSLayoutManager().defaultLineHeight(for: $0).rounded(.up) }
    private static func width(_ s: String, _ part: Int) -> CGFloat { (s as NSString).size(withAttributes: [.font: fonts[min(part, 1)]]).width }
    private let slab = Slab(.panel, Pill.height / 2), words = Typed()
    private var target = "", rows: [Lines.Row] = [], shown = 0, more = false, soft = false, stay: Double?
    private var pace: Timer?, credit: CGFloat = 0, size = NSSize.zero, pad: CGFloat = 0
    /// Words are on screen that nobody has finished yet, or that were only a note.
    private(set) var passing = false
    private var noted = Date.distantPast, wait: DispatchWorkItem?
    private var whole: String { rows.map(\.text).joined(separator: "\n") }

    /// Types `s`. When it carries on from what is already there, the typing just keeps going. `more`: the rest is still being written.
    func type(_ s: String, more: Bool = true, soft: Bool = false, stay: Double? = nil) {
        let next = Lines.tidy(s)
        guard !next.isEmpty else { return }
        // A note that just appeared gets read before the next thing replaces it
        wait?.cancel(); wait = nil
        let since = Date().timeIntervalSince(noted)
        if panel.isVisible, self.soft, passing, since < 1.6, !(soft && next.hasPrefix(target)), !Style.still {
            let w = DispatchWorkItem { [weak self] in self?.noted = .distantPast; self?.type(s, more: more, soft: soft, stay: stay) }
            wait = w; DispatchQueue.main.asyncAfter(deadline: .now() + 1.6 - since, execute: w); return
        }
        if soft, !(self.soft && next.hasPrefix(target)) { noted = Date() }
        hideWork?.cancel()
        let live = panel.isVisible && panel.contentView === slab && (pace != nil || passing), had = String(whole.prefix(shown))
        let fresh = Lines.rows(more ? s : next, open: more, most: Self.widest) { Self.width($0, $1) }
        if !(live && self.soft == soft && next.hasPrefix(target) && fresh.map(\.text).joined(separator: "\n").hasPrefix(had)) { shown = 0; credit = 0 }
        if !live { size = .zero; pad = 0 }
        target = next; text = next; self.more = more; self.soft = soft; self.stay = stay; passing = more || soft; rows = fresh
        #if TESTCLI
        if !more { print(soft ? "NOTE" : "BUBBLE", next) }
        #endif
        guard !rows.isEmpty else { return }
        if panel.contentView !== slab { slab.addSubview(words); panel.contentView = slab }
        panel.hasShadow = true; panel.ignoresMouseEvents = true; token += 1
        if Style.still { shown = whole.count }
        if pace == nil {
            let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            RunLoop.main.add(t, forMode: .common); pace = t
        }
        tick()
        if !panel.isVisible || panel.alphaValue < 1 {
            if !panel.isVisible { panel.alphaValue = 0; panel.orderFrontRegardless() }
            NSAnimationContext.runAnimationGroup { $0.duration = Style.still ? 0 : 0.14; panel.animator().alphaValue = 1 }
        }
    }
    /// What was just said was a step on the way, not the answer.
    func soften() {
        guard passing, panel.contentView === slab, !target.isEmpty else { return }
        let done = target, was = shown
        if !soft { noted = Date() }
        soft = true; more = false; stay = nil; rows = Lines.rows(done, open: false, most: Self.widest) { Self.width($0, $1) }; shown = min(was, whole.count)
        if pace == nil {
            let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            RunLoop.main.add(t, forMode: .common); pace = t
        }
        tick()
    }
    /// The task ended without an answer, so a leftover note goes away.
    func settle() {
        guard passing else { return }
        let left = 1.6 - Date().timeIntervalSince(noted)
        if left > 0, soft { let w = DispatchWorkItem { [weak self] in if self?.passing == true { self?.hide() } }; wait?.cancel(); wait = w; DispatchQueue.main.asyncAfter(deadline: .now() + left, execute: w) } else { hide() }
    }

    private func tick() {
        let all = whole, left = all.count - shown
        if left > 0 {
            // Quicker when there is a lot to catch up on, so typing never holds anyone up
            credit += max(40, CGFloat(left) * 1.4) / 60
            let n = min(left, Int(credit)); credit -= CGFloat(n); shown += n
        }
        #if TESTCLI
        if left > 0, ProcessInfo.processInfo.environment["TRACE"] != nil { print(String(format: "TYPED %.2f", Date().timeIntervalSince(TestCLI.began)), soft ? "(note)" : "", String(all.prefix(shown)).replacingOccurrences(of: "\n", with: " / ")) }
        #endif
        func ease(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a == 0 || Style.still || abs(b - a) < 0.6 ? b : a + (b - a) * 0.34 }
        // One line sits in a pill. More than one gets more air around it.
        let wantPad = rows.count > 1 ? 18 : (Pill.height - Self.tall[0]) / 2
        pad = ease(pad, wantPad)
        var y: CGFloat = 0, wide: CGFloat = 0, budget = shown, out: [(text: NSAttributedString, y: CGFloat)] = []
        for (i, r) in rows.enumerated() where budget > 0 || i == 0 {
            if i > 0 { y += rows[i - 1].part == r.part ? Self.gap : Self.apart }
            let t = String(r.text.prefix(max(0, budget))), k = min(r.part, 1); budget -= r.text.count + 1
            out.append((NSAttributedString(string: t, attributes: [.font: Self.fonts[k], .foregroundColor: soft || k == 1 ? Style.soft : Style.ink]), y))
            y += Self.tall[k]; wide = max(wide, Self.width(t, k))
        }
        let need = NSSize(width: max(60, wide.rounded(.up) + Self.side * 2), height: y + wantPad * 2)
        size = NSSize(width: max(need.width, ease(size.width, need.width)), height: ease(size.height, need.height))
        let scr = NSScreen.current, top = scr.underNotch - Pill.height - 10, w = size.width.rounded(.up), h = size.height.rounded(.up)
        words.rows = out
        panel.setFrame(NSRect(x: (scr.frame.midX - w / 2).rounded(), y: top - h, width: w, height: h), display: false)
        slab.frame = NSRect(x: 0, y: 0, width: w, height: h)
        words.frame = NSRect(x: Self.side, y: h - pad.rounded() - y, width: w - Self.side, height: y)
        slab.needsDisplay = true; panel.displayIfNeeded(); panel.invalidateShadow()
        guard shown >= all.count, size == need, pad == wantPad else { return }
        pace?.invalidate(); pace = nil
        guard !more, let t = stay else { return }
        let wi = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = wi; DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: wi)
    }
    private func quiet() { wait?.cancel(); wait = nil; noted = .distantPast; pace?.invalidate(); pace = nil; passing = false; target = ""; rows = []; shown = 0; size = .zero; pad = 0 }

    private func place(_ w: CGFloat, _ h: CGFloat, _ s: String, _ autoHide: Double?) {
        let scr = NSScreen.current
        panel.setFrame(NSRect(x: (scr.frame.midX - w / 2).rounded(), y: scr.underNotch - Pill.height - 10 - h, width: w, height: h), display: true)
        let fresh = !panel.isVisible
        token += 1
        if fresh { panel.appear() } else { panel.alphaValue = 1; panel.orderFrontRegardless() }
        panel.invalidateShadow()
        #if TESTCLI
        print("BUBBLE", s)
        #endif
        if let t = autoHide {
            let wi = DispatchWorkItem { [weak self] in self?.hide() }
            hideWork = wi
            DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: wi)
        }
    }

    func hide() {
        hideWork?.cancel(); onOK = nil; onCancel = nil; text = ""; quiet()
        token += 1
        guard panel.isVisible else { return }
        panel.ignoresMouseEvents = true
        let t = token
        panel.fade { [weak self] in if let s = self, s.token == t { s.panel.orderOut(nil); s.panel.contentView = nil } }
    }
    #if TESTCLI
    func paint(_ a: NSAppearance?) { panel.appearance = a }
    /// Everything typed at once, for pictures and tests.
    func finish() { if let w = wait { wait = nil; noted = .distantPast; w.perform(); w.cancel() }; while pace != nil { tick() } }
    var state: (shown: String, lines: Int, soft: Bool, height: CGFloat) { (String(whole.prefix(shown)), rows.count, soft, size.height) }
    #endif
    private var token = 0
    func fail(_ s: String) { show(s, autoHide: min(24, 5 + Double(s.count) / 11)) }

    @objc private func okTap() { onOK?() }
    @objc private func cancelTap() { onCancel?() }
}
