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
        #if TESTCLI
        if ProcessInfo.processInfo.environment["SEEN"] == nil { level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) - 1) }      // tests stay out of the user's sight
        #endif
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
    func fade(_ secs: Double = 0.14, _ done: @escaping () -> Void) {
        guard !Style.still else { done(); return }
        NSAnimationContext.runAnimationGroup({ $0.duration = secs; animator().alphaValue = 0 }, completionHandler: done)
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
    /// The screen in use, and the y a little under its notch or menu bar. The pill, the countdown and messages all hang from here.
    static var current: NSScreen { screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? main ?? screens[0] }
    var underNotch: CGFloat { frame.maxY - (safeAreaInsets.top > 0 ? safeAreaInsets.top : frame.maxY - visibleFrame.maxY) - 11 }
}

/// A small pill under the notch: one word, then the dot. White bars follow the voice while listening, a line loops while thinking.
/// Short notices such as "Mic off" show here for a moment too.
@MainActor
final class Pill: NSObject, NSTextFieldDelegate {
    /// `name`: no conversation is going on, and her name starts one.
    enum Look { case listening, working, paused, typing, name }
    static let height: CGFloat = 42
    private let panel = KeyPanel(NSRect(x: 0, y: 0, width: 154, height: 39))
    private let back = ClickView(), mark = Mark(), word = NSTextField(labelWithString: ""), field = NSTextField()
    /// Space between the pill, the countdown and a message.
    static let gap: CGFloat = 8
    /// Alice works as fast as she can. What shows keeps one calm pace: each word types itself out and stays long enough to be read.
    static let calm = 1.8
    private struct Face: Equatable { let word: String, look: Mark.Look }
    /// What shows now, and since when.
    private var face: Face?, since = Date.distantPast, queued: DispatchWorkItem?
    private var note: Face?, noteSecs = 0.0, noteEnd: DispatchWorkItem?
    private var base: Look?, held: String?, token = 0
    /// What she is doing right now, in a word or two. `fresh`: a new request, so it shows at once.
    private var doing = Status.plain, fresh = false
    func now(_ s: String, start: Bool = false) {
        guard s != doing else { return }
        doing = s
        #if TESTCLI
        print("STATUS", s)
        #endif
        if base == .working { update(now: start) }
    }
    /// The word for what is about to start. Whatever shows next is then already right.
    func next(_ s: String) {
        drop(); doing = s; fresh = true
        #if TESTCLI
        print("STATUS", s)
        #endif
    }
    private func drop() { note = nil; noteEnd?.cancel(); noteEnd = nil }
    /// A notice first, then something the user has to do, then the state.
    private var wanted: Face? {
        if let note { return note }
        guard let base, base != .typing else { return nil }
        if let held { return Face(word: held, look: .full) }
        if base == .name { return Face(word: "Say \u{201C}Alice\u{201D}", look: .full) }
        if ears { return Face(word: "Listening", look: .listening) }
        if let mood, base != .paused { return Face(word: mood, look: .working) }
        return base == .working ? Face(word: doing, look: .working) : base == .paused ? Face(word: "Paused", look: .paused) : Face(word: "Listening", look: .listening)
    }
    /// They are talking, or stopped for a moment to think. Whatever she is doing by then goes on, and its word comes once they are done.
    private var ears = false
    func hears(_ on: Bool) {
        guard on != ears else { return }
        ears = on; update(now: on, calm: 0.3)
    }
    /// What she does while nothing happens on the Mac: Thinking, Replying. Nil is Listening again. It stays long enough to be read, but never keeps up an answer.
    private var mood: String?
    func feel(_ s: String?, now: Bool = false) {
        guard s != mood else { return }
        mood = s; update(now: now, calm: 0.5)
    }
    /// Changes that come quickly one after another become one, the newest.
    private func update(now: Bool, calm: Double = calm) {
        queued?.cancel(); queued = nil
        guard wanted != face else { return }
        let left = now || face == nil ? 0 : max(calm < 1 ? 0 : 0.2, calm - Date().timeIntervalSince(since))
        guard left > 0 else { apply(); return }
        let w = DispatchWorkItem { [weak self] in self?.queued = nil; self?.apply() }
        queued = w; DispatchQueue.main.asyncAfter(deadline: .now() + left, execute: w)
    }
    private func apply() {
        guard wanted != face else { return }
        face = wanted; since = Date()
        if let f = face { place(f) } else { leave() }
        guard face != nil, face == note, noteEnd == nil else { return }
        let w = DispatchWorkItem { [weak self] in self?.drop(); self?.update(now: true) }
        noteEnd = w; DispatchQueue.main.asyncAfter(deadline: .now() + noteSecs, execute: w)
    }
    var onSubmit: ((String) -> Void)?, onEsc: (() -> Void)?, onClick: (() -> Void)?
    /// The pill came or went.
    var onShow: ((Bool) -> Void)?
    var view: NSView { back }
    #if TESTCLI
    /// The letters on screen this instant, and the word they are becoming.
    var reads: String { panel.isVisible && !word.isHidden && face != nil ? word.stringValue : "-" }
    var saying: String { face?.word ?? "-" }
    /// Straight to the end, for pictures.
    func finish() { queued?.cancel(); queued = nil; apply(); while pace != nil { step() } }
    #endif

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

    /// `now`: she is waiting for the user, so it can't come late.
    func show(_ look: Look, now: Bool = false) {
        let was = base; base = look
        if look == .typing { drop(); type(); return }
        update(now: now || look == .paused || look == .working && (was != .working || fresh)); fresh = false
    }
    func hide() {
        base = nil; field.stringValue = ""; mark.level = 0
        if !field.isHidden { field.isHidden = true; token += 1; panel.orderOut(nil); onShow?(false) }
        update(now: false)
    }
    /// Really there to be seen, and on a screen that is still connected.
    var shown: Bool { panel.isVisible && panel.alphaValue > 0.5 && NSScreen.screens.contains { $0.frame.intersects(panel.frame) } }
    /// Draws itself again from scratch, for when the window got lost.
    func again() { queued?.cancel(); queued = nil; if let w = wanted { face = w; since = Date(); panel.orderOut(nil); place(w) } }
    /// Screens came, went or changed size.
    func stay() { if base == .typing { type() } else if face != nil { lay(max(width, room(word.stringValue))); panel.orderFrontRegardless() } }
    /// A few words, for a moment. Then whatever was there comes back.
    func say(_ s: String, off: Bool = false, secs: Double? = nil) {
        #if TESTCLI
        print("PILL", s)
        #endif
        guard base != .typing else { return }
        drop(); note = Face(word: s, look: off ? .off : .full); noteSecs = secs ?? 2.4 + Double(s.count) / 12
        update(now: off || base != .working)
    }
    /// Something the user has to do. Stays until it is done.
    func hold(_ s: String?) {
        #if TESTCLI
        print("HOLD", s ?? "-")
        #endif
        held = s; update(now: s != nil)
    }
    func hear(_ level: CGFloat) { mark.level = level }

    // The word, then the dot. A new word types itself out from its first letter while the pill eases to its size, always wide enough for the letters there are.
    private var width: CGFloat = 0, want: CGFloat = 0, letters: [Character] = [], typed = 0, credit = 0.0, pace: Timer?
    private func room(_ s: String) -> CGFloat { 20 + (s as NSString).size(withAttributes: [.font: word.font!]).width.rounded(.up) + 4 + 14 + 28 + 15 }
    private func step() {
        credit += max(28, Double(letters.count) / 0.42) / 60
        if Style.still { typed = letters.count } else if credit >= 1 { let n = Int(credit); credit -= Double(n); typed = min(letters.count, typed + n) }
        let s = String(letters.prefix(typed)); if word.stringValue != s { word.stringValue = s }
        width = Style.still || abs(want - width) < 0.6 ? want : width + (want - width) * 0.15
        lay(max(width, room(s)))
        if typed == letters.count, width == want { pace?.invalidate(); pace = nil }
    }
    private func lay(_ wide: CGFloat) {
        // Even widths, so the middle never moves
        let w = (wide / 2).rounded(.up) * 2, h = Self.height, scr = NSScreen.current
        panel.setFrame(NSRect(x: (scr.frame.midX - w / 2).rounded(), y: scr.underNotch - h, width: w, height: h), display: false)
        back.frame = NSRect(x: 0, y: 0, width: w, height: h)
        mark.frame = NSRect(x: w - 28 - 15, y: (h - 28) / 2, width: 28, height: 28)
        word.frame = NSRect(x: 20, y: ((h - 20) / 2).rounded(), width: max(0, mark.frame.minX - 20 - 6), height: 20)
        panel.displayIfNeeded(); panel.invalidateShadow()
    }
    private func leave() {
        token += 1; let t = token; pace?.invalidate(); pace = nil; onShow?(false)
        panel.fade(0.25) { [weak self] in if let s = self, s.token == t { s.mark.look = .off; s.panel.orderOut(nil) } }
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
    private func place(_ f: Face) {
        token += 1; onShow?(true)
        word.lineBreakMode = .byClipping; word.isHidden = false; field.isHidden = true; mark.look = f.look
        back.radius = Self.height / 2; back.onClick = { [weak self] in self?.onClick?() }
        back.setAccessibilityElement(true); back.setAccessibilityLabel("Alice: \(f.word). Opens settings.")
        panel.allowKey = false
        if panel.isKeyWindow { panel.orderOut(nil) }   // gives keyboard focus back to the app underneath
        want = room(f.word); letters = Array(f.word); typed = 0; credit = 1; word.stringValue = ""
        if panel.isVisible {
            NSAnimationContext.runAnimationGroup { $0.duration = 0; panel.animator().alphaValue = 1 }; panel.orderFrontRegardless()
        } else {
            // Only a fade, no slide
            width = want; lay(want); panel.alphaValue = Style.still ? 1 : 0; panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = Style.still ? 0 : 0.25; panel.animator().alphaValue = 1 }
        }
        step()
        guard pace == nil, typed < letters.count || width != want else { return }
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.step() } }
        RunLoop.main.add(t, forMode: .common); pace = t
    }
    private func type() {
        let size = NSSize(width: 450, height: 44), scr = NSScreen.current
        token += 1; onShow?(true); queued?.cancel(); queued = nil; pace?.invalidate(); pace = nil; face = nil
        back.frame = NSRect(origin: .zero, size: size)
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

    /// Room for the countdown above it.
    var room: CGFloat = 0 { didSet { if room != oldValue, panel.isVisible { panel.setFrameOrigin(NSPoint(x: panel.frame.minX, y: panel.frame.minY + oldValue - room)) } } }
    /// `voice`: no buttons, the answer is spoken.
    func show(_ s: String, ok: String? = nil, voice: Bool = false, autoHide: Double? = nil, onOK: (() -> Void)? = nil, onCancel: (() -> Void)? = nil) {
        hideWork?.cancel()
        text = s; self.onOK = onOK; self.onCancel = onCancel
        if ok == nil { type(s, more: false, stay: autoHide); return }
        quiet()
        let w: CGFloat = 340, pad: CGFloat = pad3, btn: CGFloat = ok == nil ? 0 : voice ? 30 : 42, inset: CGFloat = pad3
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
        if voice {
            let hint = NSTextField(labelWithString: "Say yes or no"); hint.font = Style.sans(13); hint.textColor = Style.soft; hint.frame = NSRect(x: pad - 2, y: 14, width: w - pad * 2, height: 17); v.addSubview(hint)
        } else if let ok {
            let yes = Chip(ok, self, #selector(okTap)), no = Chip("Cancel", self, #selector(cancelTap)); yes.filled = true
            yes.frame = NSRect(x: w - pad - yes.fit + Chip.inset, y: 13, width: yes.fit, height: Chip.height)
            no.frame = NSRect(x: yes.frame.minX - no.fit + 2, y: 13, width: no.fit, height: Chip.height)
            v.addSubview(yes); v.addSubview(no)
            // The answer can be spoken too
            let hint = NSTextField(labelWithString: "Or say yes or no"); hint.font = Style.sans(13); hint.textColor = Style.soft; hint.frame = NSRect(x: pad - 2, y: 21, width: max(0, no.frame.minX - pad - 4), height: 17); hint.lineBreakMode = .byClipping
            if hint.intrinsicContentSize.width <= hint.frame.width + 2 { v.addSubview(hint) }
        }
        panel.contentView = v; panel.hasShadow = true
        panel.ignoresMouseEvents = (ok == nil || voice) && need <= th
        place(w, h, s, autoHide)
    }

    // Answers, questions and notes are typed out as one message, in one font and size.
    private static let font = Style.sans(16, .medium), widest: CGFloat = 352, gap: CGFloat = 4, side: CGFloat = 24
    private static let tall = NSLayoutManager().defaultLineHeight(for: font).rounded(.up)
    private static func width(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
    private let slab = Slab(.panel, Pill.height / 2), words = Typed()
    private var target = "", rows: [String] = [], shown = 0, more = false, soft = false, stay: Double?
    private var pace: Timer?, credit: CGFloat = 0, size = NSSize.zero, pad: CGFloat = 0
    /// Words are on screen that nobody has finished yet, or that were only a note.
    private(set) var passing = false
    /// Her answer is typing itself out. Something short enough to be there at once doesn't count.
    var writing: Bool { !soft && target.count > 24 && (passing || pace != nil && shown < whole.count) }
    var onWrite: (() -> Void)?
    private var noted = Date.distantPast, wait: DispatchWorkItem?
    private var whole: String { rows.joined(separator: "\n") }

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
        let fresh = Lines.rows(more ? s : next, open: more, most: Self.widest, width: Self.width)
        if !(live && self.soft == soft && next.hasPrefix(target) && fresh.joined(separator: "\n").hasPrefix(had)) { shown = 0; credit = 0 }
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
        tick(); onWrite?()
        if !panel.isVisible || panel.alphaValue < 1 {
            if !panel.isVisible { panel.alphaValue = 0; panel.orderFrontRegardless() }
            NSAnimationContext.runAnimationGroup { $0.duration = Style.still ? 0 : 0.14; panel.animator().alphaValue = 1 }
        }
    }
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
        let wantPad = rows.count > 1 ? 18 : (Pill.height - Self.tall) / 2
        pad = ease(pad, wantPad)
        var y: CGFloat = 0, wide: CGFloat = 0, budget = shown, out: [(text: NSAttributedString, y: CGFloat)] = []
        for (i, r) in rows.enumerated() where budget > 0 || i == 0 {
            if i > 0 { y += Self.gap }
            let t = String(r.prefix(max(0, budget))); budget -= r.count + 1
            out.append((NSAttributedString(string: t, attributes: [.font: Self.font, .foregroundColor: Style.ink]), y))
            y += Self.tall; wide = max(wide, Self.width(t))
        }
        let need = NSSize(width: max(60, wide.rounded(.up) + Self.side * 2), height: y + wantPad * 2)
        size = NSSize(width: max(need.width, ease(size.width, need.width)), height: ease(size.height, need.height))
        let scr = NSScreen.current, top = scr.underNotch - Pill.height - Pill.gap - room, w = size.width.rounded(.up), h = size.height.rounded(.up)
        words.rows = out
        panel.setFrame(NSRect(x: (scr.frame.midX - w / 2).rounded(), y: top - h, width: w, height: h), display: false)
        slab.frame = NSRect(x: 0, y: 0, width: w, height: h)
        words.frame = NSRect(x: Self.side, y: h - pad.rounded() - y, width: w - Self.side, height: y)
        slab.needsDisplay = true; panel.displayIfNeeded(); panel.invalidateShadow()
        guard shown >= all.count, size == need, pad == wantPad else { return }
        pace?.invalidate(); pace = nil; onWrite?()
        guard !more, let t = stay else { return }
        let wi = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = wi; DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: wi)
    }
    private func quiet() { wait?.cancel(); wait = nil; noted = .distantPast; pace?.invalidate(); pace = nil; passing = false; target = ""; rows = []; shown = 0; size = .zero; pad = 0; onWrite?() }

    private func place(_ w: CGFloat, _ h: CGFloat, _ s: String, _ autoHide: Double?) {
        let scr = NSScreen.current
        panel.setFrame(NSRect(x: (scr.frame.midX - w / 2).rounded(), y: scr.underNotch - Pill.height - Pill.gap - room - h, width: w, height: h), display: true)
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
