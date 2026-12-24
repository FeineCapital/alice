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

/// A small paper pill under the camera. White bars follow the voice while listening, a line loops while thinking, and it rests in grey when paused.
@MainActor
final class Pill: NSObject, NSTextFieldDelegate {
    enum Look { case listening, working, paused, typing }
    private let panel = KeyPanel(NSRect(x: 0, y: 0, width: 64, height: 26))
    private let back = ClickView(), mark = Mark(), well = Slab(.well, 8), field = NSTextField()
    var onSubmit: ((String) -> Void)?, onEsc: (() -> Void)?, onClick: (() -> Void)?
    var view: NSView { back }

    override init() {
        super.init()
        panel.contentView = back
        back.setAccessibilityElement(true); back.setAccessibilityRole(.button); back.setAccessibilityLabel("Alice settings")
        panel.hasShadow = true
        back.kind = .panel
        back.addSubview(well); back.addSubview(mark)
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.textColor = Style.ink; field.font = Style.sans(14)
        field.cell?.usesSingleLineMode = true; field.cell?.isScrollable = true
        field.delegate = self
        back.addSubview(field)
    }

    func show(_ look: Look) {
        let typing = look == .typing
        let size = typing ? NSSize(width: 420, height: 44) : NSSize(width: 64, height: 26)
        let scr = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
        let top = scr.safeAreaInsets.top > 0 ? scr.safeAreaInsets.top : scr.frame.maxY - scr.visibleFrame.maxY
        panel.setFrame(NSRect(x: scr.frame.midX - size.width / 2, y: scr.frame.maxY - top - size.height - 4,
                              width: size.width, height: size.height), display: false)
        back.radius = typing ? 14 : size.height / 2
        mark.look = typing ? .full : look == .working ? .working : look == .paused ? .paused : .listening
        mark.frame = typing ? NSRect(x: 14, y: 12, width: 20, height: 20) : NSRect(x: 22, y: 3, width: 20, height: 20)
        field.isHidden = !typing; well.isHidden = !typing
        panel.allowKey = typing
        back.onClick = typing ? nil : { [weak self] in self?.onClick?() }
        back.setAccessibilityElement(!typing)
        if typing {
            field.stringValue = ""
            well.frame = .zero
            field.frame = NSRect(x: 44, y: 13, width: size.width - 60, height: 19)
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(field)
            (field.currentEditor() as? NSTextView)?.insertionPointColor = Style.clay
        } else {
            if panel.isKeyWindow { panel.orderOut(nil) }   // gives keyboard focus back to the app underneath
            if panel.isVisible { panel.orderFrontRegardless() } else { panel.appear() }
        }
        panel.invalidateShadow()
    }

    func hide() { panel.orderOut(nil); field.stringValue = ""; mark.level = 0 }
    func hear(_ level: CGFloat) { mark.level = level }

    func control(_ c: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) { onEsc?(); return true }
        guard sel == #selector(NSResponder.insertNewline(_:)) else { return false }
        let t = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { onSubmit?(t) }
        return true
    }
}

/// Top left bubble. Only for questions, confirmations and failures.
@MainActor
final class Bubble: NSObject {
    private let panel = KeyPanel(NSRect(x: 0, y: 0, width: 360, height: 80)), pad3: CGFloat = 16, mark = Mark()
    private var onOK: (() -> Void)?, onCancel: (() -> Void)?
    private var hideWork: DispatchWorkItem?
    private(set) var text = ""
    var view: NSView? { panel.contentView }

    func show(_ s: String, ok: String? = nil, autoHide: Double? = nil, onOK: (() -> Void)? = nil, onCancel: (() -> Void)? = nil) {
        hideWork?.cancel()
        text = s; self.onOK = onOK; self.onCancel = onCancel
        let w: CGFloat = 360, pad: CGFloat = pad3, btn: CGFloat = ok == nil ? 0 : 42, inset: CGFloat = 46
        let font = Style.serif(14.5), para = NSMutableParagraphStyle(); para.lineSpacing = 3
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
        mark.look = .full; mark.frame = NSRect(x: 16, y: h - pad - 19, width: 18, height: 18); v.addSubview(mark)
        if let ok {
            let yes = Chip(ok, self, #selector(okTap)), no = Chip("Cancel", self, #selector(cancelTap)); yes.filled = true
            yes.frame = NSRect(x: w - pad - yes.fit + Chip.inset, y: 13, width: yes.fit, height: Chip.height)
            no.frame = NSRect(x: yes.frame.minX - no.fit + 2, y: 13, width: no.fit, height: Chip.height)
            v.addSubview(yes); v.addSubview(no)
        }
        panel.contentView = v; panel.hasShadow = true
        panel.ignoresMouseEvents = ok == nil && need <= th
        let scr = NSScreen.main ?? NSScreen.screens[0]
        panel.setFrame(NSRect(x: scr.visibleFrame.minX + 12, y: scr.visibleFrame.maxY - h - 8, width: w, height: h), display: true)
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
    func fail(_ s: String) { show(s, autoHide: min(25, 5 + Double(s.count) / 14)) }

    @objc private func okTap() { onOK?() }
    @objc private func cancelTap() { onCancel?() }
}
