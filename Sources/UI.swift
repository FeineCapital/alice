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
    static let height: CGFloat = 39
    private let panel = KeyPanel(NSRect(x: 0, y: 0, width: 154, height: 39))
    private let back = ClickView(), mark = Mark(), word = NSTextField(labelWithString: ""), field = NSTextField()
    private var held: String?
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
        DispatchQueue.main.asyncAfter(deadline: .now() + (secs ?? 1.6 + Double(s.count) / 14), execute: w)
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
        case .working: place("Thinking", .working)
        case .paused: place("Paused", .paused)
        case .typing: break
        }
    }
    /// The word, then the dot, both centered on the pill's height.
    private func place(_ s: String, _ look: Mark.Look) {
        let h = Self.height, tw = (s as NSString).size(withAttributes: [.font: word.font!]).width.rounded(.up)
        let w = 20 + tw + 11 + 28 + 16, scr = NSScreen.current
        let r = NSRect(x: (scr.frame.midX - w / 2).rounded(), y: scr.underNotch - h, width: w, height: h)
        token += 1
        word.stringValue = s; word.isHidden = false; field.isHidden = true
        word.frame = NSRect(x: 18, y: 9.5, width: tw + 6, height: 20); mark.look = look; mark.frame = NSRect(x: w - 44, y: 5.5, width: 28, height: 28)
        back.radius = h / 2; back.onClick = { [weak self] in self?.onClick?() }
        back.setAccessibilityElement(true); back.setAccessibilityLabel("Alice: \(s). Opens settings.")
        panel.allowKey = false
        if panel.isKeyWindow { panel.orderOut(nil) }   // gives keyboard focus back to the app underneath
        if panel.isVisible {
            NSAnimationContext.runAnimationGroup { $0.duration = 0; panel.animator().alphaValue = 1 }
            panel.setFrame(r, display: true); panel.orderFrontRegardless()
        } else { panel.setFrame(r, display: false); panel.appear() }
        panel.invalidateShadow()
    }
    private func type() {
        let size = NSSize(width: 450, height: 44), scr = NSScreen.current
        token += 1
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
        if ok == nil { line(s, autoHide); return }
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
        }
        panel.contentView = v; panel.hasShadow = true
        panel.ignoresMouseEvents = ok == nil && need <= th
        place(w, h, s, autoHide)
    }

    /// An answer or a question: one line, just the words. Anything longer than the screen allows glides past.
    private func line(_ s: String, _ autoHide: Double?) {
        let one = s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        let room = min(900, NSScreen.current.frame.width - 160)
        var size: CGFloat = 16, tw: CGFloat = 0
        repeat { tw = (one as NSString).size(withAttributes: [.font: Style.sans(size, .medium)]).width.rounded(.up) + 4; size -= 1 } while tw > room && size >= 14
        size += 1
        let shown = min(tw, room), w = shown + 40, h = Pill.height
        let v = Slab(.panel, h / 2, NSRect(x: 0, y: 0, width: w, height: h)), clip = NSView(frame: NSRect(x: 20, y: 0, width: shown, height: h))
        clip.wantsLayer = true; clip.layer?.masksToBounds = true
        let t = NSTextField(labelWithString: one); t.font = Style.sans(size, .medium); t.textColor = Style.ink; t.lineBreakMode = .byClipping
        let th = t.intrinsicContentSize.height; t.frame = NSRect(x: 0, y: ((h - th) / 2).rounded(), width: tw + 4, height: th); clip.addSubview(t); v.addSubview(clip)
        panel.contentView = v; panel.hasShadow = true; panel.ignoresMouseEvents = true
        var stay = autoHide
        if tw > shown {
            let glide = Double(tw - shown + 8) / 80
            t.wantsLayer = true
            if !Style.still { NSAnimationContext.runAnimationGroup { $0.duration = 0.01 } completionHandler: { [weak t] in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { NSAnimationContext.runAnimationGroup { $0.duration = glide; $0.timingFunction = CAMediaTimingFunction(name: .linear); t?.animator().setFrameOrigin(NSPoint(x: shown - tw - 4, y: t?.frame.minY ?? 0)) } }
            } }
            stay = autoHide.map { max($0, glide + 4) }
        }
        place(w, h, s, stay)
    }

    private func place(_ w: CGFloat, _ h: CGFloat, _ s: String, _ autoHide: Double?) {
        let scr = NSScreen.current
        panel.setFrame(NSRect(x: (scr.frame.midX - w / 2).rounded(), y: scr.underNotch - Pill.height - 7 - h, width: w, height: h), display: true)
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
        hideWork?.cancel(); onOK = nil; onCancel = nil; text = ""
        token += 1
        guard panel.isVisible else { return }
        panel.ignoresMouseEvents = true
        let t = token
        panel.fade { [weak self] in if let s = self, s.token == t { s.panel.orderOut(nil); s.panel.contentView = nil } }
    }
    #if TESTCLI
    func paint(_ a: NSAppearance?) { panel.appearance = a }
    #endif
    private var token = 0
    func fail(_ s: String) { show(s, autoHide: min(20, 3.5 + Double(s.count) / 14)) }

    @objc private func okTap() { onOK?() }
    @objc private func cancelTap() { onCancel?() }
}
