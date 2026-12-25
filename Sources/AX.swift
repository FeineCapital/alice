import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ScreenCaptureKit

/// Reads and drives native apps through Accessibility. Used off the main thread.
final class AX {
    struct Target { let el: AXUIElement?; let label: String; let role: String }
    private var refs: [AXUIElement] = []
    private var labels: [String] = []
    private(set) var app: NSRunningApplication?
    private(set) var shotScale: CGFloat = 1, shotOrigin = CGPoint.zero
    static let needAccess = Failure("I need Accessibility access. Turn on Alice in System Settings, Privacy & Security, Accessibility.")

    /// The macOS pop-up appears once per installed signature, never again after that. Later failures only show in the bubble.
    static func trusted(prompt: Bool) -> Bool {
        if AXIsProcessTrusted() { return true }
        if prompt, firstAsk("accessibility") { _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }
        return false
    }
    private static let askLock = NSLock()
    private static func firstAsk(_ what: String) -> Bool {
        #if TESTCLI
        return false
        #else
        askLock.lock(); defer { askLock.unlock() }
        let key = "asked2." + what
        if UserDefaults.standard.bool(forKey: key) { return false }
        UserDefaults.standard.set(true, forKey: key)
        return true
        #endif
    }
    private static func requireTrust() throws { if !trusted(prompt: false) { _ = trusted(prompt: true); throw needAccess } }

    private static func get(_ e: AXUIElement, _ a: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
    }
    private static func str(_ e: AXUIElement, _ a: String) -> String { (get(e, a) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    static func frame(_ e: AXUIElement) -> CGRect? {
        guard let p = get(e, kAXPositionAttribute), let s = get(e, kAXSizeAttribute) else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &pt); AXValueGetValue(s as! AXValue, .cgSize, &sz)
        return CGRect(origin: pt, size: sz)
    }
    private static func label(_ e: AXUIElement) -> String {
        for a in [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute, kAXIdentifierAttribute] { let s = str(e, a); if !s.isEmpty { return String(s.prefix(100)) } }
        // Buttons and cards often hold their words a few levels down
        var words: [String] = []
        func dig(_ e: AXUIElement, _ depth: Int) {
            guard depth < 5, words.count < 4 else { return }
            for c in (get(e, kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(6) {
                if let s = [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute].lazy.map({ str(c, $0) }).first(where: { !$0.isEmpty }) { if !words.contains(s) { words.append(s) } } else { dig(c, depth + 1) }
            }
        }
        dig(e, 0)
        return String(words.joined(separator: " ").prefix(100))
    }

    // MARK: Chrome profiles, from Chrome's own Profiles menu

    struct Profile { let name: String; let active: Bool; let item: AXUIElement }
    private static func chrome() -> AXUIElement? {
        guard let a = NSRunningApplication.runningApplications(withBundleIdentifier: Mac.chromeID).first else { return nil }
        let r = AXUIElementCreateApplication(a.processIdentifier); AXUIElementSetMessagingTimeout(r, 1); return r
    }
    static func profiles() -> [Profile] {
        guard let r = chrome(), let bar = get(r, kAXMenuBarAttribute) else { return [] }
        for m in get(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            let items = (get(m, kAXChildrenAttribute) as? [AXUIElement] ?? []).flatMap { get($0, kAXChildrenAttribute) as? [AXUIElement] ?? [] }.filter { str($0, kAXIdentifierAttribute) == "switchToProfileFromMenu:" }
            if !items.isEmpty { return items.map { Profile(name: str($0, kAXTitleAttribute), active: !str($0, "AXMenuItemMarkChar").isEmpty, item: $0) } }
        }
        return []
    }
    /// True once Chrome shows a real window, not just "Who's using Chrome?".
    static func chromeHasWindow() -> Bool {
        guard let r = chrome() else { return false }
        return (get(r, kAXWindowsAttribute) as? [AXUIElement] ?? []).contains { let t = str($0, kAXTitleAttribute); return !t.isEmpty && !t.hasPrefix("Who") && t != "Google Chrome" }
    }
    static func press(_ p: Profile) { AXUIElementPerformAction(p.item, kAXPressAction as CFString) }
    /// "chase", "feine network" and "the hex one" all find their profile. Names look like "Chase (Feine)".
    static func pick(_ said: String, _ names: [String]) -> Int? {
        let want = said.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        func score(_ n: String) -> Double {
            let parts = n.lowercased().split(whereSeparator: { "()".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if n.lowercased() == want || parts.joined(separator: " ") == want { return 3 }
            if parts.count == 1, parts[0] == want { return 2.9 }
            if parts.first == want { return 2.5 }
            if parts.contains(want) { return 2 }
            return max(Names.alike(want, parts.joined(separator: " ")), parts.map { Names.alike(want, $0) }.max() ?? 0)
        }
        return names.indices.map { ($0, score(names[$0])) }.max { $0.1 < $1.1 }.flatMap { $0.1 >= 0.6 ? $0.0 : nil }
    }

    /// `again`: stay with the app read last, even when another one is in front.
    func read(_ name: String?, again: Bool = false) throws -> String {
        try Self.requireTrust()
        let me = ProcessInfo.processInfo.processIdentifier
        if let name {
            guard let u = Mac.findApp(name), let a = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.path == u.path }) else { throw Failure("\(name) isn't running. Open it first.") }
            app = a
        } else if !again || app?.isTerminated != false { app = NSWorkspace.shared.frontmostApplication }
        guard let app, app.processIdentifier != me else { throw Failure("No app in front.") }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 1)
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)   // Electron apps such as Discord
        if app.bundleIdentifier == Mac.chromeID { AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
        var win = Self.get(root, kAXFocusedWindowAttribute) ?? Self.get(root, kAXMainWindowAttribute)
        if win == nil { win = (Self.get(root, kAXWindowsAttribute) as? [AXUIElement])?.first }
        guard let w = win else { throw Failure("\(app.localizedName ?? "The app") has no open window.") }
        refs = []; labels = []
        var out = ["\(app.localizedName ?? "") window: \(Self.str(w as! AXUIElement, kAXTitleAttribute))"]
        let end = Date().addingTimeInterval(3)
        let acts: Set<String> = ["AXButton", "AXTextField", "AXTextArea", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXLink", "AXComboBox", "AXSlider", "AXRow", "AXCell", "AXTab", "AXDisclosureTriangle", "AXSearchField", "AXMenuItem"]
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth < 45, refs.count < 220, out.count < 420, Date() < end else { return }
            let role = Self.str(e, kAXRoleAttribute), sub = Self.str(e, kAXSubroleAttribute)
            if acts.contains(role) {
                let l = Self.label(e)
                var v = ""
                if role == "AXTextField" || role == "AXTextArea" || role == "AXComboBox" || role == "AXSearchField" { v = sub == "AXSecureTextField" ? " (password, off limits)" : " = \"\(Self.str(e, kAXValueAttribute).prefix(200))\"" }
                else if let n = Self.get(e, kAXValueAttribute) as? NSNumber, role != "AXButton" { v = " = \(n)" }
                refs.append(e); labels.append(l)
                out.append("[\(refs.count)] \(role.dropFirst(2)) \(l)\(v)")
                if role != "AXRow" && role != "AXCell" { return }
            } else if role == "AXStaticText" || role == "AXHeading" {
                let t = Self.str(e, kAXValueAttribute), s = t.isEmpty ? Self.label(e) : t
                if !s.isEmpty { out.append(String(s.prefix(300))) }
            }
            let kids = Self.get(e, "AXVisibleChildren") as? [AXUIElement] ?? Self.get(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
            for k in kids { walk(k, depth + 1) }
        }
        walk(w as! AXUIElement, 0)
        return out.joined(separator: "\n")
    }

    func target(_ ref: Int?) throws -> Target {
        try Self.requireTrust()
        if let ref {
            guard ref >= 1, ref <= refs.count else { throw Failure("No control [\(ref)]. Call app_read again.") }
            return Target(el: refs[ref - 1], label: labels[ref - 1], role: Self.str(refs[ref - 1], kAXRoleAttribute))
        }
        guard let app, let e = Self.get(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute) else { return Target(el: nil, label: "", role: "") }
        let el = e as! AXUIElement
        return Target(el: el, label: Self.label(el), role: Self.str(el, kAXRoleAttribute))
    }

    /// Text waiting in the focused field, shown before Return is pressed.
    func pendingText() -> String { (try? target(nil)).flatMap { $0.el }.map { Self.str($0, kAXValueAttribute) } ?? "" }
    func windowTitle() -> String {
        guard let app, let w = Self.get(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedWindowAttribute) else { return app?.localizedName ?? "" }
        let t = Self.str(w as! AXUIElement, kAXTitleAttribute), n = app.localizedName ?? ""
        return t.isEmpty || t == n ? n : "\(t) (\(n))"
    }
    static func isSearch(_ t: Target) -> Bool {
        ["AXSearchField", "AXComboBox"].contains(t.role) || (t.el.map { str($0, kAXSubroleAttribute) == "AXSearchField" } ?? false)
            || t.label.range(of: "search|find|quick switcher|address", options: [.regularExpression, .caseInsensitive]) != nil
    }

    func click(_ t: Target) throws {
        guard let el = t.el else { throw Failure("Nothing to click.") }
        if AXUIElementPerformAction(el, kAXPressAction as CFString) == .success { return }
        guard let f = Self.frame(el), f.width > 0 else { throw Failure("That control can't be clicked.") }
        front(); Self.mouseClick(CGPoint(x: f.midX, y: f.midY))
    }

    func type(_ s: String, into t: Target) throws {
        guard let el = t.el else { throw Failure("No text field is focused.") }
        if Self.str(el, kAXSubroleAttribute) == "AXSecureTextField" || IsSecureEventInputEnabled() { throw Failure("I never type passwords. Please enter it yourself.") }
        if Safety.looksLikeCard(s) { throw Failure("I never type card numbers. Please enter it yourself.") }
        AXUIElementSetAttributeValue(el, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        if AXUIElementSetAttributeValue(el, kAXValueAttribute as CFString, s as CFString) == .success, Self.str(el, kAXValueAttribute) == s.trimmingCharacters(in: .whitespacesAndNewlines) { return }
        front(); usleep(80_000)
        try Self.key("cmd+a")
        Self.keys(s)
    }

    static func keys(_ s: String) {
        // A line break typed as a key could send a message, so it becomes a space.
        let flat = Array(s.replacingOccurrences(of: "\n", with: " ").utf16)
        for i in stride(from: 0, to: flat.count, by: 20) {
            let part = Array(flat[i..<min(i + 20, flat.count)])
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                e?.flags = []
                e?.keyboardSetUnicodeString(stringLength: part.count, unicodeString: part)
                e?.post(tap: .cgSessionEventTap)
            }
            usleep(6000)
        }
    }

    /// Points at a running app without reading its window.
    func use(_ name: String) throws {
        try Self.requireTrust()
        guard let u = Mac.findApp(name), let a = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.path == u.path }) else { throw Failure("\(name) isn't running.") }
        app = a
        let r = AXUIElementCreateApplication(a.processIdentifier)
        AXUIElementSetMessagingTimeout(r, 1)
        AXUIElementSetAttributeValue(r, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)   // makes Chrome describe its pages
    }
    var isFront: Bool { app != nil && NSWorkspace.shared.frontmostApplication?.processIdentifier == app?.processIdentifier }

    func front() { app?.activate(options: []); usleep(60_000) }

    static let keys: [String: Int] = ["return": kVK_Return, "enter": kVK_Return, "escape": kVK_Escape, "tab": kVK_Tab, "up": kVK_UpArrow, "down": kVK_DownArrow, "left": kVK_LeftArrow, "right": kVK_RightArrow,
                                      "pageup": kVK_PageUp, "pagedown": kVK_PageDown, "f": kVK_ANSI_F, "k": kVK_ANSI_K, "n": kVK_ANSI_N, "t": kVK_ANSI_T, "l": kVK_ANSI_L, "a": kVK_ANSI_A]
    static func key(_ k: String) throws {
        try requireTrust()
        let cmd = k.hasPrefix("cmd+"), n = cmd ? String(k.dropFirst(4)) : k
        guard let code = keys[n], !cmd || n.count == 1 else { throw Failure("Key \(k) isn't allowed.") }
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down)
            e?.flags = cmd ? .maskCommand : []
            e?.post(tap: .cgSessionEventTap)
        }
    }

    static func mouseClick(_ p: CGPoint) {
        let was = CGEvent(source: nil)?.location
        for t in [CGEventType.leftMouseDown, .leftMouseUp] { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cgSessionEventTap); usleep(20_000) }
        if let was { CGWarpMouseCursorPosition(was) }
    }

    /// Events that keep a bump of the real mouse from bending a line. The keyboard still works, so Escape can stop it.
    private static func steady() -> CGEventSource? {
        let s = CGEventSource(stateID: .combinedSessionState)
        s?.setLocalEventsFilterDuringSuppressionState(.permitLocalKeyboardEvents, state: .eventSuppressionStateSuppressionInterval)
        s?.setLocalEventsFilterDuringSuppressionState(.permitLocalKeyboardEvents, state: .eventSuppressionStateRemoteMouseDrag)
        s?.localEventsSuppressionInterval = 0.12
        return s
    }

    /// Press, move and let go, at a pace apps can follow. If stopped partway, it goes back and lets go where it started.
    static func mouseDrag(_ a: CGPoint, _ b: CGPoint, stopped: () -> Bool = { false }) -> Bool {
        let was = CGEvent(source: nil)?.location
        let src = steady(); CGAssociateMouseAndMouseCursorPosition(0); defer { CGAssociateMouseAndMouseCursorPosition(1) }
        func send(_ t: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
        send(.mouseMoved, a); usleep(60_000)
        send(.leftMouseDown, a); usleep(180_000)      // some things only lift after a short hold
        let steps = max(18, min(60, Int(hypot(b.x - a.x, b.y - a.y) / 14)))
        var ok = true
        for i in 1...steps {
            if stopped() { ok = false; break }
            let t = Double(i) / Double(steps), e = t * t * (3 - 2 * t)
            send(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * e)); usleep(14_000)
        }
        let end = ok ? b : a
        for _ in 0..<3 { send(.leftMouseDragged, end); usleep(60_000) }      // lets the target notice before the drop
        send(.leftMouseUp, end); usleep(120_000)
        if let was { CGWarpMouseCursorPosition(was) }
        return ok
    }

    /// Draws every stroke in one go. The pen lifts between strokes, and the cursor only goes back at the very end.
    static func mouseDraw(_ strokes: [[CGPoint]], stopped: () -> Bool = { false }) -> Bool {
        let was = CGEvent(source: nil)?.location
        defer { if let was { CGWarpMouseCursorPosition(was) } }
        let src = steady(); CGAssociateMouseAndMouseCursorPosition(0); defer { CGAssociateMouseAndMouseCursorPosition(1) }
        func send(_ t: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
        for s in strokes {
            guard let a = s.first, let b = s.last else { continue }
            if stopped() { return false }
            send(.mouseMoved, a); usleep(35_000)
            send(.leftMouseDown, a); usleep(25_000)
            for p in s.dropFirst() {
                if stopped() { send(.leftMouseUp, p); return false }
                send(.leftMouseDragged, p); usleep(8_000)
            }
            usleep(20_000); send(.leftMouseUp, b); usleep(35_000)
        }
        return true
    }
    /// True for things that do something when pressed, which a drawing must never touch.
    static func isControl(at p: CGPoint) -> Bool {
        var e: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &e) == .success, let e else { return false }
        return ["AXButton", "AXLink", "AXMenuItem", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXTextField", "AXTextArea", "AXComboBox", "AXTab", "AXMenuBarItem", "AXDockItem", "AXDisclosureTriangle"].contains(str(e, kAXRoleAttribute))
    }

    /// What is under a screen point: its label, and the app it belongs to.
    static func under(_ p: CGPoint) -> (label: String, app: NSRunningApplication?) {
        var e: AXUIElement?, pid: pid_t = 0
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &e) == .success, let e else { return ("", nil) }
        AXUIElementGetPid(e, &pid)
        return (label(e), NSRunningApplication(processIdentifier: pid))
    }
    /// The middle of a control from the last app_read.
    func center(_ ref: Int?) throws -> CGPoint {
        guard let el = try target(ref).el, let f = Self.frame(el), f.width > 0 else { throw Failure("That control isn't on screen. Call app_read again.") }
        return CGPoint(x: f.midX, y: f.midY)
    }

    /// What is under a screen point, so its label can be checked.
    static func label(at p: CGPoint) -> String {
        var e: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &e) == .success, let e else { return "" }
        return label(e)
    }

    static var canSee: Bool {
        #if TESTCLI
        if ProcessInfo.processInfo.environment["BLIND"] != nil { return false }
        #endif
        return CGPreflightScreenCaptureAccess()
    }
    /// The first time, macOS has to be asked before Alice shows up in the list.
    static func askToSee() {
        #if TESTCLI
        print("SETTINGS opened")
        #else
        if firstAsk("screen") { CGRequestScreenCaptureAccess() }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        #endif
    }

    /// Opens Photo Booth, waits until the camera shows something, and takes a picture of that window only.
    func camera(_ id: String = "com.apple.PhotoBooth") async throws -> String {
        guard Self.canSee else { throw Failure(Eyes.blind) }
        guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { throw Failure("Photo Booth isn't on this Mac.") }
        let cold = NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty, conf = NSWorkspace.OpenConfiguration(); conf.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: u, configuration: conf)
        let end = Date().addingTimeInterval(7); var seen: Date?, last: CGImage?
        while Date() < end {
            try Task.checkCancellation()
            if let c = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
               let w = c.windows.filter({ $0.owningApplication?.bundleIdentifier == id && $0.frame.width > 200 && $0.frame.height > 150 }).max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) {
                let cfg = SCStreamConfiguration(), k = min(2, 1000 / max(w.frame.width, w.frame.height)); cfg.width = Int(w.frame.width * k); cfg.height = Int(w.frame.height * k); cfg.showsCursor = false
                if let i = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: cfg) {
                    last = i; if seen == nil { seen = Date() }
                    // The camera needs a moment to wake up; until then the window is one flat color
                    if Self.lively(i), Date().timeIntervalSince(seen!) > (cold ? 0.9 : 0.05) { break }
                }
            }
            try await Task.sleep(nanoseconds: 120_000_000)
        }
        guard let i = last, let j = NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.7]) else { throw Failure("Photo Booth didn't show a picture.") }
        return j.base64EncodedString()
    }
    /// True when the middle of a picture has real light and dark in it.
    static func lively(_ i: CGImage) -> Bool {
        let n = 24; var px = [UInt8](repeating: 0, count: n * n)
        guard let g = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return true }
        g.draw(i, in: CGRect(x: -n / 3, y: -n / 3, width: n * 5 / 3, height: n * 5 / 3))
        let v = px.map(Double.init), mean = v.reduce(0, +) / Double(v.count), spread = (v.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(v.count)).squareRoot()
        return mean > 14 && spread > 9
    }

    func screenshot() async throws -> String {
        guard Self.canSee else { throw Failure(Eyes.blind) }
        let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let d = c.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? c.displays.first else { throw Failure("No display.") }
        let mine = c.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let cfg = SCStreamConfiguration()
        let s = min(1, 1400 / CGFloat(max(d.width, d.height)))
        cfg.width = Int(CGFloat(d.width) * s); cfg.height = Int(CGFloat(d.height) * s); cfg.showsCursor = false
        let img = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: d, excludingApplications: mine, exceptingWindows: []), configuration: cfg)
        shotScale = s; shotOrigin = d.frame.origin
        guard let j = NSBitmapImageRep(cgImage: img).representation(using: .jpeg, properties: [.compressionFactor: 0.6]) else { throw Failure("Screenshot failed.") }
        return j.base64EncodedString()
    }
    /// Waits until the screen stops changing, for a second at most, so the next look isn't of something half open.
    func settle() async {
        let end = Date().addingTimeInterval(1)
        try? await Task.sleep(nanoseconds: 180_000_000)
        guard CGPreflightScreenCaptureAccess(), let c = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let d = c.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? c.displays.first else { try? await Task.sleep(nanoseconds: 200_000_000); return }
        let mine = c.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let f = SCContentFilter(display: d, excludingApplications: mine, exceptingWindows: []), cfg = SCStreamConfiguration()
        cfg.width = 240; cfg.height = max(1, 240 * d.height / max(1, d.width)); cfg.showsCursor = false
        var last: [UInt8]?
        while Date() < end, !Task.isCancelled {
            guard let i = try? await SCScreenshotManager.captureImage(contentFilter: f, configuration: cfg), let raw = i.dataProvider?.data as Data? else { return }
            let now = [UInt8](raw)
            if let l = last, l.count == now.count {
                var off = 0
                for k in stride(from: 0, to: now.count, by: 4) where abs(Int(now[k]) - Int(l[k])) > 16 { off += 1 }
                if off * 1000 < now.count / 4 { return }      // under 0.1% changed, such as a blinking cursor
            }
            last = now; try? await Task.sleep(nanoseconds: 70_000_000)
        }
    }
    func point(_ x: Int, _ y: Int) -> CGPoint { CGPoint(x: shotOrigin.x + CGFloat(x) / shotScale, y: shotOrigin.y + CGFloat(y) / shotScale) }
}
