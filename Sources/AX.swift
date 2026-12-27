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
    func read(_ name: String?, again: Bool = false, within: Double = 3) throws -> String {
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
        let end = Date().addingTimeInterval(within)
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
        #if TESTCLI
        if let p = Pretend.screen { return Target(el: nil, label: "", role: p.typing ? kAXTextFieldRole : "") }
        #endif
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
        Watch.screen.mark()
        guard let el = t.el else { throw Failure("Nothing to click.") }
        if AXUIElementPerformAction(el, kAXPressAction as CFString) == .success { return }
        guard let f = Self.frame(el), f.width > 0 else { throw Failure("That control can't be clicked.") }
        front(); Self.mouseClick(CGPoint(x: f.midX, y: f.midY))
    }

    func type(_ s: String, into t: Target) throws {
        Watch.screen.mark()
        #if TESTCLI
        if let p = Pretend.screen { p.act(["do": "type", "text": s]); return }
        #endif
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

    // MARK: typing along

    static func words(_ s: String) -> String { s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ") }
    private static func isBox(_ e: AXUIElement) -> Bool {
        let r = str(e, kAXRoleAttribute)
        return ["AXTextArea", "AXTextField", "AXComboBox"].contains(r) && str(e, kAXSubroleAttribute) != "AXSecureTextField" && !isSearch(Target(el: e, label: label(e), role: r))
    }
    private static func focused(_ root: AXUIElement) -> AXUIElement? { get(root, kAXFocusedUIElementAttribute).map { $0 as! AXUIElement } }
    static var inFront: NSRunningApplication? {
        #if TESTCLI
        if let id = ProcessInfo.processInfo.environment["BACK"] { return NSRunningApplication.runningApplications(withBundleIdentifier: id).first }
        #endif
        return NSWorkspace.shared.frontmostApplication
    }
    /// The text box to write in: the one with the cursor, otherwise the lowest wide one, which is where chats have it. The app has to be in front.
    func box(in name: String?, browser: String) throws -> AXUIElement {
        try Self.requireTrust()
        guard let a = Self.inFront, a.processIdentifier != ProcessInfo.processInfo.processIdentifier else { throw Failure("No app in front.") }
        if let name, let u = Mac.findApp(name, exact: true), Mac.isOwnApp(u) || u.path.hasPrefix("/System/"), a.bundleURL?.path != u.path { throw Failure("\(name) isn't in front yet.") }
        if let name, Mac.findApp(name, exact: true) == nil, a.bundleIdentifier != browser { throw Failure("\(name) isn't in front yet.") }     // a website
        app = a
        let root = AXUIElementCreateApplication(a.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 1)
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        if let f = Self.focused(root), Self.isBox(f) { return f }
        guard let w = Self.get(root, kAXFocusedWindowAttribute) ?? Self.get(root, kAXMainWindowAttribute) else { throw Failure("No open window.") }
        var all: [(AXUIElement, CGRect)] = [], seen = 0; let end = Date().addingTimeInterval(1.2)
        func walk(_ e: AXUIElement, _ depth: Int) {
            seen += 1; guard depth < 45, seen < 3000, Date() < end else { return }
            if Self.isBox(e) { if let f = Self.frame(e), f.width > 180 { all.append((e, f)) }; return }
            for k in Self.get(e, "AXVisibleChildren") as? [AXUIElement] ?? Self.get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(k, depth + 1) }
        }
        walk(w as! AXUIElement, 0)
        guard let (e, f) = all.max(by: { $0.1.maxY < $1.1.maxY }) else { throw Failure("No text box here.") }
        AXUIElementSetAttributeValue(e, kAXFocusedAttribute as CFString, kCFBooleanTrue); usleep(60_000)
        if let g = Self.focused(root), Self.isBox(g) { return g }
        Self.mouseClick(CGPoint(x: f.midX, y: f.midY)); usleep(80_000)
        guard let g = Self.focused(root), Self.isBox(g) else { throw Failure("The text box didn't take the cursor.") }
        return g
    }
    /// Puts the cursor at the end. Returns the text that is there.
    func endOf(_ e: AXUIElement) -> String {
        let t = Self.str(e, kAXValueAttribute); var r = CFRange(location: (t as NSString).length, length: 0)
        if !t.isEmpty, let v = AXValueCreate(.cfRange, &r) { AXUIElementSetAttributeValue(e, kAXSelectedTextRangeAttribute as CFString, v) }
        return t == Self.str(e, kAXPlaceholderValueAttribute) ? "" : t
    }
    func hasCursor(_ e: AXUIElement, _ pid: pid_t) -> Bool {
        guard !IsSecureEventInputEnabled(), let f = Self.focused(AXUIElementCreateApplication(pid)) else { return false }
        return CFEqual(f, e) || Self.isBox(f) && Self.frame(f)?.intersects(Self.frame(e) ?? .null) == true
    }
    private static func press(_ code: Int, _ pid: pid_t, _ text: [UInt16]? = nil) {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down); e?.flags = []
            if let text { e?.keyboardSetUnicodeString(stringLength: text.count, unicodeString: text) }
            e?.postToPid(pid)     // straight to that app, so it can't land anywhere else
        }
    }
    static func write(_ s: String, to pid: pid_t) { press(0, pid, Array(s.replacingOccurrences(of: "\n", with: " ").utf16)) }
    static func erase(_ n: Int, in pid: pid_t) { for _ in 0..<n { press(kVK_Delete, pid) } }
    static func enter(_ pid: pid_t) { press(kVK_Return, pid) }

    /// Points at a running app without reading its window.
    func use(_ name: String) throws {
        try Self.requireTrust()
        guard let u = Mac.findApp(name), let a = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.path == u.path }) else { throw Failure("\(name) isn't running.") }
        app = a
        let r = AXUIElementCreateApplication(a.processIdentifier)
        AXUIElementSetMessagingTimeout(r, 1)
        AXUIElementSetAttributeValue(r, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)   // makes Chrome describe its pages
    }
    /// What gets typed next belongs to the app that was just clicked, not to the one read before it.
    func follow(_ a: NSRunningApplication?) {
        guard let a, a != app, a != .current else { return }
        app = a; refs = []; labels = []
    }
    var isFront: Bool { app != nil && NSWorkspace.shared.frontmostApplication?.processIdentifier == app?.processIdentifier }

    /// The front app's window.
    private static func focus(_ a: NSRunningApplication?) -> AXUIElement? {
        guard let a, a != .current else { return nil }
        let r = AXUIElementCreateApplication(a.processIdentifier); AXUIElementSetMessagingTimeout(r, 1)
        return (get(r, kAXFocusedWindowAttribute) ?? get(r, kAXMainWindowAttribute)).map { $0 as! AXUIElement }
    }
    static func window(_ a: NSRunningApplication?, _ f: (AXUIElement) -> Bool) throws {
        try requireTrust()
        guard let w = focus(a) else { throw Failure("There's no window in front.") }
        guard f(w) else { throw Failure("That window won't do it.") }
    }
    static func pressPart(_ w: AXUIElement, _ part: String) -> Bool { get(w, part).map { AXUIElementPerformAction($0 as! AXUIElement, kAXPressAction as CFString) == .success } ?? false }
    static func frontTitle() -> String? {
        focus(NSWorkspace.shared.frontmostApplication).map { str($0, kAXTitleAttribute) }.flatMap { $0.isEmpty ? nil : $0 }
    }
    static func windowFrame(_ a: NSRunningApplication?) -> CGRect? { focus(a).flatMap(frame) }

    func front() { app?.activate(options: []); usleep(60_000) }

    static let keys: [String: Int] = ["return": kVK_Return, "enter": kVK_Return, "escape": kVK_Escape, "tab": kVK_Tab, "up": kVK_UpArrow, "down": kVK_DownArrow, "left": kVK_LeftArrow, "right": kVK_RightArrow,
                                      "pageup": kVK_PageUp, "pagedown": kVK_PageDown, "f": kVK_ANSI_F, "k": kVK_ANSI_K, "n": kVK_ANSI_N, "t": kVK_ANSI_T, "l": kVK_ANSI_L, "a": kVK_ANSI_A]
    static func key(_ k: String) throws {
        Watch.screen.mark()
        #if TESTCLI
        if let p = Pretend.screen { p.act(["do": "key", "text": k]); return }
        #endif
        try requireTrust()
        let cmd = k.hasPrefix("cmd+"), n = cmd ? String(k.dropFirst(4)) : k
        guard let code = keys[n], !cmd || n.count == 1 else { throw Failure("Key \(k) isn't allowed.") }
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down)
            e?.flags = cmd ? .maskCommand : []
            e?.post(tap: .cgSessionEventTap)
        }
    }

    enum Press: String { case click, double, triple, right, hover }
    /// Where the user's own pointer was before she rested it on something else.
    private static var home: (from: CGPoint, at: CGPoint)?
    private static var pointer: CGPoint? { CGEvent(source: nil)?.location }

    static func mouseClick(_ p: CGPoint) { mouse(p, .click) }
    static func mouse(_ p: CGPoint, _ how: Press) {
        Watch.screen.mark()
        #if TESTCLI
        if let s = Pretend.screen { s.act(["do": how.rawValue, "x": p.x, "y": p.y]); return }
        #endif
        let was = home?.from ?? pointer; home = nil
        if how == .hover {      // the pointer stays there, or the menu it opened would close again
            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cgSessionEventTap)
            if let was { home = (was, p) }
            return
        }
        for e in presses(p, how) { e.post(tap: .cgSessionEventTap); usleep(20_000) }
        if let was { CGWarpMouseCursorPosition(was) }
    }
    /// Down and up, once or more. The count is what makes a double click one instead of two single ones.
    static func presses(_ p: CGPoint, _ how: Press) -> [CGEvent] {
        let right = how == .right, times = how == .double ? 2 : how == .triple ? 3 : 1
        return (1...times).flatMap { n in
            [right ? CGEventType.rightMouseDown : .leftMouseDown, right ? .rightMouseUp : .leftMouseUp].compactMap { t in
                let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: right ? .right : .left)
                e?.setIntegerValueField(.mouseEventClickState, value: Int64(n)); return e
            }
        }
    }
    /// Turns the wheel over a spot, in small even steps. Down and right are positive.
    static func wheel(_ p: CGPoint, right dx: CGFloat, down dy: CGFloat) {
        Watch.screen.mark()
        #if TESTCLI
        if let s = Pretend.screen { s.act(["do": "scroll", "x": p.x, "y": p.y, "dx": dx, "dy": dy]); return }
        #endif
        let was = home?.from ?? pointer; home = nil
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cgSessionEventTap); usleep(30_000)
        for e in turns(p, right: dx, down: dy) { e.post(tap: .cgSessionEventTap); usleep(10_000) }
        usleep(40_000)
        if let was { CGWarpMouseCursorPosition(was) }
    }
    static func turns(_ p: CGPoint, right dx: CGFloat, down dy: CGFloat) -> [CGEvent] {
        let n = max(1, Int((max(abs(dx), abs(dy)) / 60).rounded(.up)))
        return (0..<n).compactMap { _ in
            let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32((-dy / CGFloat(n)).rounded()), wheel2: Int32((-dx / CGFloat(n)).rounded()), wheel3: 0)
            e?.location = p; return e
        }
    }
    /// Gives the pointer back, unless the user has moved it since.
    static func goHome() {
        if let h = home, let now = pointer, hypot(now.x - h.at.x, now.y - h.at.y) < 4 { CGWarpMouseCursorPosition(h.from) }
        home = nil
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
        Watch.screen.mark()
        #if TESTCLI
        if let s = Pretend.screen { s.act(["do": "drag", "x": a.x, "y": a.y, "x2": b.x, "y2": b.y]); return true }
        #endif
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
        Watch.screen.mark()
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
        #if TESTCLI
        if let s = Pretend.screen { return (s.label(p), NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first) }
        #endif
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
        #if TESTCLI
        if let s = Pretend.screen { return s.label(p) }
        #endif
        var e: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &e) == .success, let e else { return "" }
        return label(e)
    }

    static var canSee: Bool {
        #if TESTCLI
        if ProcessInfo.processInfo.environment["BLIND"] != nil { return false }
        if Pretend.screen != nil { return true }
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

    static let booth = "com.apple.PhotoBooth"
    /// Opens Photo Booth, waits until the camera has adjusted to the light, and takes a picture of that window only.
    func camera(_ id: String = booth) async throws -> String {
        guard Self.canSee else { throw Failure(Eyes.blind) }
        guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { throw Failure("Photo Booth isn't on this Mac.") }
        let on = Self.cameraOn(id), conf = NSWorkspace.OpenConfiguration(); conf.activates = true
        #if TESTCLI
        conf.activates = false
        #endif
        _ = try await NSWorkspace.shared.openApplication(at: u, configuration: conf)
        guard let i = try await lit(id, on: on), let j = NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.7]) else { throw Failure("Photo Booth didn't show a picture.") }
        return j.base64EncodedString()
    }
    /// In front and open for a while, so its camera has been running. Hidden or in the background it may have been off.
    private static func cameraOn(_ id: String) -> Bool {
        guard let a = NSWorkspace.shared.frontmostApplication, a.bundleIdentifier == id else { return false }
        return a.launchDate.map { Date().timeIntervalSince($0) > 6 } ?? false
    }
    /// Watches the window until the picture stops getting brighter or darker, eight seconds at most.
    private func lit(_ id: String, on: Bool) async throws -> CGImage? {
        let began = Date(); var last: CGImage?, light = Light(on: on)
        while Date().timeIntervalSince(began) < 8 {
            try Task.checkCancellation()
            if let c = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
               let w = c.windows.filter({ $0.owningApplication?.bundleIdentifier == id && $0.frame.width > 200 && $0.frame.height > 150 }).max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) {
                let cfg = SCStreamConfiguration(), k = min(2, 1000 / max(w.frame.width, w.frame.height)); cfg.width = Int(w.frame.width * k); cfg.height = Int(w.frame.height * k); cfg.showsCursor = false
                if let i = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: cfg) {
                    last = i; if light.ready(Self.look(i), at: Date().timeIntervalSince(began)) { break }
                }
            }
            try await Task.sleep(nanoseconds: 80_000_000)
        }
        Log.action("camera ready after \(String(format: "%.1f", Date().timeIntervalSince(began)))s, light \(light.story)")
        return last
    }
    /// How bright the middle of a picture is, 0 to 255, and how much light and dark there is in it.
    static func look(_ i: CGImage) -> (light: Double, spread: Double) {
        let n = 24; var px = [UInt8](repeating: 0, count: n * n)
        guard let g = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return (128, 128) }
        g.draw(i, in: CGRect(x: -n / 3, y: -n / 3, width: n * 5 / 3, height: n * 5 / 3))
        let v = px.map(Double.init), mean = v.reduce(0, +) / Double(v.count)
        return (mean, (v.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(v.count)).squareRoot())
    }
    /// A camera starts dark and needs a second or two to adjust. Its picture counts once the light has stopped changing.
    struct Light {
        let on: Bool        // it was already running
        private var seen: [(at: Double, light: Double)] = []
        init(on: Bool) { self.on = on }
        mutating func ready(_ p: (light: Double, spread: Double), at t: Double) -> Bool {
            // Until the camera wakes up, the window is one flat color
            guard p.light > 14, p.spread > 9 else { seen = []; return false }
            seen.append((t, p.light))
            let age = t - seen[0].at, over = on ? 0.3 : 0.7
            guard age >= (on ? 0.3 : 1.2) else { return false }
            if age > 4 { return true }      // someone moving about, or a light that flickers
            if p.light < 50, age < (on ? 1.2 : 2.8) { return false }     // dark: give it longer, it may be a dark room
            let l = seen.filter { t - $0.at <= over + 0.1 }.map(\.light)
            return l.count > 1 && l.max()! - l.min()! <= max(4, p.light * 0.05)
        }
        /// Only numbers, for the log: how the light changed.
        var story: String { seen.isEmpty ? "none" : stride(from: 0, to: seen.count, by: max(1, seen.count / 5)).map { "\(Int(seen[$0].light))" }.joined(separator: " ") + " > \(Int(seen.last!.light))" }
    }

    /// The longest side of a picture. Anything bigger makes every look slower, and zoom shows the rest.
    static var widest: CGFloat = 1920
    private(set) var shotSize = CGSize.zero

    /// `live`: part of a job, so keep watching from here on.
    func screenshot(live: Bool = false) async throws -> String {
        guard Self.canSee else { throw Failure(Eyes.blind) }
        // The same goes for a picture of the whole screen with a camera that has just opened
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.booth, !Self.cameraOn(Self.booth) { _ = try await lit(Self.booth, on: false) }
        if live { await watch() }
        if let i = Watch.screen.picture() {
            #if TESTCLI
            let b = Pretend.screen.map { CGRect(origin: .zero, size: $0.size) } ?? CGDisplayBounds(CGMainDisplayID())
            #else
            let b = CGDisplayBounds(CGMainDisplayID())
            #endif
            shotScale = CGFloat(i.width) / b.width; shotOrigin = b.origin; shotSize = CGSize(width: i.width, height: i.height)
            return try Self.jpeg(i)
        }
        return try await shoot(nil)
    }
    /// Turns the live view on, unless it is on already.
    func watch() async {
        guard Self.canSee, !Watch.screen.on else { return }
        #if TESTCLI
        if let p = Pretend.screen { await p.watched(CGSize(width: (p.size.width * min(1, Self.widest / p.size.width)).rounded(), height: (p.size.height * min(1, Self.widest / p.size.width)).rounded())); return }
        #endif
        // Alice's own windows have to stay out of it, also ones that open later, so she has to be in the list
        guard let (f, d, mine) = try? await Self.view(), mine else { return }
        let s = min(1, Self.widest / CGFloat(max(d.width, d.height)))
        await Watch.screen.start(f, CGSize(width: Int(CGFloat(d.width) * s), height: Int(CGFloat(d.height) * s)), CGDisplayBounds(d.displayID))
    }
    /// The main screen without Alice's own windows.
    private static func view() async throws -> (SCContentFilter, SCDisplay, Bool) {
        let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let d = c.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? c.displays.first else { throw Failure("No display.") }
        func own(_ c: SCShareableContent) -> [SCRunningApplication] { c.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier } }
        var mine = own(c)
        // With none of her windows showing she isn't in that list
        if mine.isEmpty, let all = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) { mine = own(all) }
        return (SCContentFilter(display: d, excludingApplications: mine, exceptingWindows: []), d, !mine.isEmpty)
    }
    private static func jpeg(_ i: CGImage) throws -> String {
        guard let j = NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.6]) else { throw Failure("Screenshot failed.") }
        return j.base64EncodedString()
    }
    /// One part of the last screenshot in full detail. The corners count in that screenshot's pixels.
    func zoom(_ a: CGPoint, _ b: CGPoint) async throws -> String {
        guard Self.canSee else { throw Failure(Eyes.blind) }
        guard shotSize.width > 0 else { throw Failure("Take a screenshot first.") }
        return try await shoot(Self.part(a, b, of: shotSize))
    }
    /// Never smaller than a button with some room around it, and never outside the picture.
    static func part(_ a: CGPoint, _ b: CGPoint, of size: CGSize) -> CGRect {
        let w = min(size.width, max(120, abs(b.x - a.x))), h = min(size.height, max(80, abs(b.y - a.y)))
        return CGRect(x: min(max(0, (a.x + b.x - w) / 2), size.width - w), y: min(max(0, (a.y + b.y - h) / 2), size.height - h), width: w, height: h)
    }
    /// The whole screen, small enough to go along with every task. Nil when she may not look, or when what is open is nobody's business.
    func peek() async -> String? {
        #if TESTCLI
        guard Pretend.screen != nil else { return nil }      // tests never photograph the user's screen
        #endif
        guard Self.canSee, !Self.closed, NSWorkspace.shared.frontmostApplication?.bundleIdentifier != Self.booth else { return nil }
        return try? await shoot(nil, wide: 1280)
    }
    /// Password managers.
    static var closed: Bool {
        let b = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() ?? ""
        return ["com.apple.passwords", "com.apple.keychainaccess"].contains(b) || ["1password", "bitwarden", "lastpass", "dashlane", "keepass", "enpass", "nordpass", "protonpass", "proton.pass"].contains(where: b.contains)
    }
    private func shoot(_ part: CGRect?, wide: CGFloat = AX.widest) async throws -> String {
        #if TESTCLI
        if let p = Pretend.screen {
            if part == nil { shotScale = min(1, wide / p.size.width); shotOrigin = .zero; shotSize = CGSize(width: (p.size.width * shotScale).rounded(), height: (p.size.height * shotScale).rounded()) }
            return try Self.jpeg(p.picture(part.map { $0.applying(.init(scaleX: 1 / shotScale, y: 1 / shotScale)) }, shotSize))
        }
        #endif
        let (f, d, _) = try await Self.view(), cfg = SCStreamConfiguration()
        cfg.showsCursor = false
        if let part {
            let r = part.applying(.init(scaleX: 1 / shotScale, y: 1 / shotScale)), out = Self.detail(r.size, CGFloat(f.pointPixelScale))
            cfg.sourceRect = r; cfg.width = Int(out.width); cfg.height = Int(out.height); cfg.captureResolution = .best
        } else {
            let s = min(1, wide / CGFloat(max(d.width, d.height)))
            cfg.width = Int(CGFloat(d.width) * s); cfg.height = Int(CGFloat(d.height) * s)
            shotScale = s; shotOrigin = d.frame.origin; shotSize = CGSize(width: cfg.width, height: cfg.height)
        }
        return try Self.jpeg(await SCScreenshotManager.captureImage(contentFilter: f, configuration: cfg))
    }
    /// Every pixel the screen has there, up to 1400 along the longer side.
    static func detail(_ s: CGSize, _ density: CGFloat) -> CGSize {
        let k = min(density, 1400 / max(s.width, s.height)); return CGSize(width: (s.width * k).rounded(), height: (s.height * k).rounded())
    }
    /// Waits until the screen stops changing, for a second at most, so the next look isn't of something half open.
    func settle(between: Bool = false) async {
        if await Watch.screen.settle(between: between) { return }
        if between { try? await Task.sleep(nanoseconds: 100_000_000); return }
        #if TESTCLI
        if Pretend.screen != nil { try? await Task.sleep(nanoseconds: 180_000_000); return }
        #endif
        let end = Date().addingTimeInterval(1)
        try? await Task.sleep(nanoseconds: 180_000_000)
        guard CGPreflightScreenCaptureAccess(), let (f, d, _) = try? await Self.view() else { try? await Task.sleep(nanoseconds: 200_000_000); return }
        let cfg = SCStreamConfiguration()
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
