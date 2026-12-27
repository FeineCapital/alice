import AppKit
import Carbon.HIToolbox

/// Everyday things on the Mac that need no thinking: windows, tabs, scrolling, keys, folders, settings, sums. All of it runs right here.
/// Nothing in this file sends, deletes or buys anything.
enum Quick {
    private static func m(_ p: String, _ s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: "^(?:\(p))$"), let r = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<max(1, r.numberOfRanges)).map { i in Range(r.range(at: i), in: s).map { String(s[$0]) } ?? "" }
    }
    private static func mac(_ action: String, _ more: [String: Any] = [:]) -> Fast.Call { ("mac", ["action": action].merging(more) { a, _ in a }) }

    // MARK: what was said

    static let folders: [String: FileManager.SearchPathDirectory] = ["downloads": .downloadsDirectory, "documents": .documentDirectory, "desktop": .desktopDirectory, "pictures": .picturesDirectory, "movies": .moviesDirectory, "music": .musicDirectory, "applications": .applicationDirectory]
    static let panes = ["wifi": "wifi-settings-extension", "wi-fi": "wifi-settings-extension", "bluetooth": "BluetoothSettings", "sound": "Sound-Settings.extension", "display": "Displays-Settings.extension", "displays": "Displays-Settings.extension", "battery": "Battery-Settings.extension",
                        "notification": "Notifications-Settings.extension", "notifications": "Notifications-Settings.extension", "keyboard": "Keyboard-Settings.extension", "wallpaper": "Wallpaper-Settings.extension", "network": "Network-Settings.extension", "software update": "Software-Update-Settings.extension",
                        "appearance": "Appearance-Settings.extension", "focus": "Focus-Settings.extension", "accessibility": "Accessibility-Settings.extension", "mouse": "Mouse-Settings.extension", "trackpad": "Trackpad-Settings.extension", "screen time": "Screen-Time-Settings.extension", "printer": "Print-Scan-Settings.extension",
                        "siri": "Siri-Settings.extension", "dock": "Desktop-Settings.extension", "control center": "ControlCenter-Settings.extension", "lock screen": "Lock-Screen-Settings.extension", "login items": "LoginItems-Settings.extension", "sharing": "Sharing-Settings.extension", "privacy": "settings.PrivacySecurity.extension"]
    static func match(_ s: String) -> Fast.Call? {
        let win = "(?: (?:this|the|my|that))?(?: (?:window|app|page|screen))?"
        if m("minimi[sz]e(?: it)?\(win)", s) != nil { return mac("minimize") }
        if m("hide (?:it|this|(?:this|the) (?:window|app))", s) != nil { return mac("hide") }
        if m("close (?:this|the|my) window", s) != nil { return mac("close window") }
        if m("(?:open |make )?(?:a )?new window", s) != nil { return mac("new window") }
        if m("(?:make |put )?(?:this|the|my) (?:window|app) (?:go )?(?:in |into )?full ?screen|maximi[sz]e(?: this| the| my)?(?: window)?|make (?:this|the|my) window bigger", s) != nil { return mac("full screen") }
        if m("(?:exit|leave|get out of|close|stop) full ?screen", s) != nil { return mac("escape") }
        if m("(?:quit|close|exit) (?:this|the) app", s) != nil { return mac("quit") }
        if m("(?:show|go to)(?: me)? (?:the |my )?desktop", s) != nil { return mac("desktop") }
        if m("(?:show|see)(?: me)? all (?:of )?(?:my |the )?(?:open )?windows|(?:open )?mission control", s) != nil { return mac("all windows") }
        if m("(?:go to (?:the )?|switch to (?:the )?)?next tab", s) != nil { return mac("next tab") }
        if m("(?:go to (?:the )?|switch to (?:the )?)?(?:previous|last) tab|go back a tab", s) != nil { return mac("previous tab") }
        if m("(?:re-?open|bring back|open)(?: the| my| that)? (?:last|closed|last closed) tab(?: again)?|re-?open (?:that|the) tab|undo close tab", s) != nil { return mac("reopen tab") }
        if m("(?:take|grab|get) (?:a |me a )?(?:screenshot|screen shot|picture of (?:my|the) screen)(?: of (?:this|my screen|the screen))?|screenshot(?: this)?", s) != nil { return mac("screenshot") }
        if m("lock (?:my |the |this )?(?:mac|screen|computer|laptop)", s) != nil { return mac("lock") }
        if m("(?:turn |make )?(?:it |(?:the |my )?(?:brightness|screen) )?(?:up the brightness|brighter|brightness up)|turn (?:the |my )?brightness up|turn up (?:the |my )?brightness|(?:the )?brightness up|(?:raise|increase) (?:the |my )?(?:screen )?brightness", s) != nil { return mac("brighter") }
        if m("(?:turn |make )?(?:it |(?:the |my )?(?:brightness|screen) )?(?:darker|dimmer|brightness down)|turn (?:the |my )?brightness down|turn down (?:the |my )?brightness|(?:the )?brightness down|dim (?:the |my )?(?:screen|display)|(?:lower|decrease|reduce) (?:the |my )?(?:screen )?brightness", s) != nil { return mac("dimmer") }
        if let g = m("scroll(?: back)? (down|up)(?: (a (?:little|bit|little bit|tiny bit)|more|a lot|some more|all the way|on (?:this|the) page))?(?: (?:more|please))?|(?:keep|continue) (scrolling)(?: down)?|scroll (more)", s) {
            if g[1] == "all the way" { return mac(g[0] == "up" ? "top" : "bottom") }
            return mac("scroll", ["dir": g[0] == "up" ? "up" : "down", "by": g[1].contains("little") || g[1].contains("bit") ? 260 : g[1] == "a lot" ? 1600 : 640])
        }
        if m("(?:scroll|go|jump|take me)(?: all the way)?(?: back)?(?: up)? to (?:the )?(?:very )?top(?: of (?:the |this )?page)?|(?:scroll|go) all the way up", s) != nil { return mac("top") }
        if m("(?:scroll|go|jump|take me)(?: all the way)?(?: down)? to (?:the )?(?:very )?(?:bottom|end)(?: of (?:the |this )?page)?|(?:scroll|go) all the way down", s) != nil { return mac("bottom") }
        if m("zoom in(?: a (?:bit|little))?(?: on (?:this|the page))?|make (?:the )?(?:text|page|it|this) bigger", s) != nil { return mac("zoom in") }
        if m("zoom out(?: a (?:bit|little))?|make (?:the )?(?:text|page|it|this) smaller", s) != nil { return mac("zoom out") }
        if m("copy(?: (?:this|it|that text|the text))?", s) != nil { return mac("copy") }
        if m("paste(?: (?:it|that|this|it in|it here|here|that here))?", s) != nil { return mac("paste") }
        if m("undo(?: (?:it|that|this|what i did))?", s) != nil { return mac("undo") }
        if m("redo(?: (?:it|that|this))?", s) != nil { return mac("redo") }
        if m("select (?:all|everything|all of (?:it|this))", s) != nil { return mac("select all") }
        if m("save(?: (?:this|it|the file|this file|my work))?", s) != nil { return mac("save") }
        if let g = m("(?:press|hit|tap)(?: the)? (escape|esc|space|space ?bar|tab|up arrow|down arrow|left arrow|right arrow|page up|page down)(?: key| button)?", s) { return mac(["esc": "escape", "spacebar": "space", "space bar": "space"][g[0]] ?? g[0]) }
        if let g = m("(?:turn on|switch to|enable|use|go to|turn off|disable) (dark|light|night) mode|(?:make it|go) (dark|light)", s) {
            let light = (g[0] + g[1]).contains("light"), off = s.hasPrefix("turn off") || s.hasPrefix("disable"); return mac(light != off ? "light mode" : "dark mode")
        }
        if let g = m("(?:open|show|pull up|go to|bring up)(?: me)?(?: up)?(?: my| the)? (downloads|documents|desktop|pictures|movies|music|applications)(?: folder)?", s), g[0] != "music" && g[0] != "desktop" || s.hasSuffix("folder") { return mac("folder", ["name": g[0]]) }
        if let g = m("(?:open|show|pull up|go to|bring up)(?: me)?(?: up)?(?: my| the)? (.+?) (?:settings|preferences)", s), panes[g[0]] != nil { return mac("settings", ["name": g[0]]) }
        if let g = m("(?:get |give me |show me |find )?directions to (.+)", s), g[0].range(of: "^(?:my|his|her|their|your|our)\\b|^(?:the )?(?:house|home|work|place|office|apartment|there|it|that)\\b", options: .regularExpression) == nil {
            return ("chrome", ["action": "open", "target": "https://www.google.com/maps/dir/?api=1&destination=" + (g[0].addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")])
        }
        if m("(?:open|show|check)(?: me)?(?: up)? (?:my )?(?:texts|text messages|imessages?)", s) != nil { return ("open_app", ["name": "messages"]) }
        if let g = m("(?:click|press|tap|hit)(?: on)?(?: the)? (.+)", s), !loose(g[0]) { return ("press", ["name": g[0]]) }
        if let t = sum(s) { return ("math", ["is": t]) }
        if let t = until(s) { return ("math", ["is": t]) }
        if let g = m("(?:what time is it|what's the time|what is the time|time)(?: right now)? in (.+)", s), let t = clock(g[0]) { return ("math", ["is": t]) }
        return nil
    }
    /// Pointing at something rather than naming it, or a key that sends. Those need eyes or a yes.
    private static func loose(_ n: String) -> Bool {
        n.range(of: "^(?:it|that|this|there|here|him|her|them|one|enter|return|delete|backspace|play|pause|(?:the )?(?:first|second|third|fourth|fifth|last|next|other|top|bottom|left|right|big|small|red|blue|green)\\b.*|.*\\b(?:one|ones|and|then|with|where|which|that|who|or|until|by|times?|next to|in the|is|are|was|were|has|have|had|for|so|too|very)\\b.*|(?:water|bait|dance|charges|play)\\b.*)$", options: .regularExpression) != nil || n.split(separator: " ").count > 6
    }

    // MARK: sums, days and clocks

    static func show(_ d: Double) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = abs(d) < 1 ? 4 : 2; f.locale = Locale(identifier: "en_US"); return f.string(from: NSNumber(value: d)) ?? "\(d)"
    }
    static func sum(_ s: String) -> String? {
        var t = s.replacingOccurrences(of: "^(?:what's|what is|whats|how much is|how much's|calculate|and|so) +", with: "", options: .regularExpression)
        for (a, b) in [("percent of", "%"), ("% of", "%"), ("multiplied by", "*"), ("times", "*"), ("divided by", "/"), ("plus", "+"), ("minus", "-"), ("\u{00D7}", "*"), ("\u{00F7}", "/")] { t = t.replacingOccurrences(of: " ?\(NSRegularExpression.escapedPattern(for: a)) ?", with: " \(b) ", options: .regularExpression) }
        t = t.replacingOccurrences(of: "(\\d) ?x ?(\\d)", with: "$1 * $2", options: .regularExpression).replacingOccurrences(of: "(\\d),(\\d{3})\\b", with: "$1$2", options: .regularExpression).replacingOccurrences(of: "$", with: "")
        let p = t.split(separator: " ").map(String.init); guard p.count >= 3, p.count % 2 == 1, p.count < 12 else { return nil }
        var n: [Double] = [], o: [String] = []
        for (i, w) in p.enumerated() { if i % 2 == 0 { guard let d = Fast.number(w), !["a", "an"].contains(w) else { return nil }; n.append(d) } else { guard ["+", "-", "*", "/", "%"].contains(w) else { return nil }; o.append(w) } }
        var i = 0
        while i < o.count { if ["*", "/", "%"].contains(o[i]) { if o[i] == "/", n[i + 1] == 0 { return "You can't divide by zero." }; n[i] = o[i] == "*" ? n[i] * n[i + 1] : o[i] == "/" ? n[i] / n[i + 1] : n[i] / 100 * n[i + 1]; n.remove(at: i + 1); o.remove(at: i) } else { i += 1 } }
        var r = n[0]; for (k, x) in o.enumerated() { r += x == "+" ? n[k + 1] : -n[k + 1] }
        return s.contains("$") || s.contains("dollar") ? "$" + show(r) : show(r)
    }
    static func until(_ s: String, now: Date = Date()) -> String? {
        guard let g = m("how (?:many days|long)(?: is it)?(?: left)? (?:until|till|to|before) (.+)", s) else { return nil }
        let c = Calendar.current, fixed = ["christmas": (12, 25), "christmas eve": (12, 24), "new year": (1, 1), "new year's": (1, 1), "new years": (1, 1), "halloween": (10, 31), "valentine's day": (2, 14), "valentines day": (2, 14), "the fourth of july": (7, 4)]
        var day: Date?
        if let f = fixed[g[0]] { day = c.date(from: DateComponents(year: c.component(.year, from: now), month: f.0, day: f.1)) }
        else {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
            let t = g[0].replacingOccurrences(of: "(\\d)(?:st|nd|rd|th)\\b", with: "$1", options: .regularExpression).replacingOccurrences(of: "^the ", with: "", options: .regularExpression)
            for p in ["MMMM d", "MMM d", "d MMMM", "'of' MMMM d"] { f.dateFormat = p; if let d = f.date(from: t) { let x = c.dateComponents([.month, .day], from: d); day = c.date(from: DateComponents(year: c.component(.year, from: now), month: x.month, day: x.day)); break } }
        }
        guard var d = day else { return nil }
        let today = c.startOfDay(for: now); if d < today { d = c.date(byAdding: .year, value: 1, to: d)! }
        let n = c.dateComponents([.day], from: today, to: d).day ?? 0, f = DateFormatter(); f.dateFormat = "EEEE, MMMM d"
        return n == 0 ? "That's today." : "\(n) day\(n == 1 ? "" : "s"). It's \(f.string(from: d))."
    }
    private static let near = ["miami": "America/New_York", "boston": "America/New_York", "atlanta": "America/New_York", "washington": "America/New_York", "philadelphia": "America/New_York", "florida": "America/New_York", "orlando": "America/New_York", "dallas": "America/Chicago", "houston": "America/Chicago", "austin": "America/Chicago", "texas": "America/Chicago", "nashville": "America/Chicago",
                               "san francisco": "America/Los_Angeles", "seattle": "America/Los_Angeles", "las vegas": "America/Los_Angeles", "california": "America/Los_Angeles", "la": "America/Los_Angeles", "san diego": "America/Los_Angeles", "new york city": "America/New_York", "nyc": "America/New_York", "hawaii": "Pacific/Honolulu", "beijing": "Asia/Shanghai", "mumbai": "Asia/Kolkata", "delhi": "Asia/Kolkata", "india": "Asia/Kolkata",
                               "japan": "Asia/Tokyo", "korea": "Asia/Seoul", "china": "Asia/Shanghai", "england": "Europe/London", "uk": "Europe/London", "france": "Europe/Paris", "germany": "Europe/Berlin", "munich": "Europe/Berlin", "italy": "Europe/Rome", "spain": "Europe/Madrid", "barcelona": "Europe/Madrid"]
    static func clock(_ city: String) -> String? {
        let c = city.replacingOccurrences(of: "^the ", with: "", options: .regularExpression)
        guard let id = near[c] ?? TimeZone.knownTimeZoneIdentifiers.first(where: { $0.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ").lowercased() } == c }), let z = TimeZone(identifier: id) else { return nil }
        let f = DateFormatter(); f.timeZone = z; f.dateFormat = "h:mm a, EEEE"; return "It's \(f.string(from: Date()))."
    }

    // MARK: pressing what they name

    /// The one control that has this name, from the list a page or an app gives. Nil when none or several could be meant.
    static func pick(_ said: String, _ lines: [String]) -> Int? {
        func words(_ s: String) -> [String] { s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'+&")).inverted).filter { !$0.isEmpty } }
        var w = words(said); let roles = ["button": ["button", "submit"], "link": ["link"], "tab": ["tab", "radiobutton"], "menu": ["menubutton", "popupbutton", "button"], "checkbox": ["checkbox"], "icon": ["button", "link"], "box": ["checkbox", "textbox", "search", "textfield", "input"], "field": ["textbox", "textfield", "input", "search"], "option": []]
        var kinds: [String] = []; if w.count > 1, let r = roles[w.last!] { kinds = r; w.removeLast() }
        guard !w.isEmpty else { return nil }
        let re = try! NSRegularExpression(pattern: "^\\[(\\d+)\\] (\\S+) (.*)$")
        var best: [Int: [(Int, String, String)]] = [:]
        for l in lines {
            guard let r = re.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)), !l.hasSuffix("(off limits)"), let n = Int((l as NSString).substring(with: r.range(at: 1))) else { continue }
            let kind = (l as NSString).substring(with: r.range(at: 2)).lowercased(), name = (l as NSString).substring(with: r.range(at: 3)).replacingOccurrences(of: " = \".*\"| \\(on\\)", with: "", options: .regularExpression), h = words(name)
            guard !h.isEmpty, kinds.isEmpty || kinds.contains(kind) else { continue }
            let level = h == w ? 3 : h.starts(with: w) && h.count <= w.count + 6 ? 2 : h.count <= 6 && (w.count > 1 || w[0].count > 3) && (0...max(0, h.count - w.count)).contains(where: { h.count >= w.count && Array(h[$0..<$0 + w.count]) == w }) ? 1 : 0
            if level > 0 { best[level, default: []].append((n, kind, name)) }
        }
        guard let top = best[3] ?? best[2] ?? best[1] else { return nil }
        // The same button twice, such as at the top and the bottom of a page, is still one choice
        return top.count == 1 || top.allSatisfy { $0.1 == top[0].1 && $0.2 == top[0].2 } ? top[0].0 : nil
    }

    // MARK: doing it

    private static func chord(_ code: Int, _ f: CGEventFlags = []) throws {
        guard AX.trusted(prompt: true) else { throw AX.needAccess }
        for down in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down); e?.flags = f; e?.post(tap: .cgSessionEventTap) }
    }
    /// The Mac's own screen, one step brighter or darker. Pretending to press the brightness keys doesn't do anything.
    private static func glow(_ by: Float) throws {
        typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32; typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
        var n: UInt32 = 0, ids = [CGDirectDisplayID](repeating: 0, count: 8); CGGetOnlineDisplayList(8, &ids, &n)
        guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY), let g = dlsym(h, "DisplayServicesGetBrightness"), let s = dlsym(h, "DisplayServicesSetBrightness"),
              let d = ids.prefix(Int(n)).first(where: { CGDisplayIsBuiltin($0) != 0 }) ?? ids.first else { throw Failure("I can't change the brightness of this screen.") }
        var was: Float = -1; guard unsafeBitCast(g, to: Get.self)(d, &was) == 0, was >= 0 else { throw Failure("I can't change the brightness of this screen.") }
        let want = min(1, max(0.05, was + by)); for i in 1...8 { _ = unsafeBitCast(s, to: Set.self)(d, was + (want - was) * Float(i) / 8); usleep(18_000) }
    }
    /// Off the main thread. Returns a word for the pill, or nil when what happened says it all.
    static func run(_ a: [String: Any]) throws -> String? {
        let what = a["action"] as? String ?? "", name = a["name"] as? String ?? ""
        #if TESTCLI
        print("MAC", what, name, a["dir"] ?? "", a["by"] ?? ""); return nil
        #endif
        let front = NSWorkspace.shared.frontmostApplication
        switch what {
        case "minimize": try AX.window(front) { AXUIElementSetAttributeValue($0, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success }
        case "close window": try AX.window(front) { w in AX.pressPart(w, kAXCloseButtonAttribute) }
        case "full screen": try AX.window(front) { w in AXUIElementSetAttributeValue(w, "AXFullScreen" as CFString, kCFBooleanTrue) == .success }
        case "hide": front?.hide()
        case "quit": guard let f = front, f.bundleIdentifier != "com.apple.finder", f != .current else { throw Failure("There's no app to quit.") }; f.terminate()
        case "new window": try chord(kVK_ANSI_N, .maskCommand)
        case "desktop", "all windows":
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control"); p.arguments = what == "desktop" ? ["1"] : []; try p.run()
        case "next tab": try chord(kVK_Tab, .maskControl)
        case "previous tab": try chord(kVK_Tab, [.maskControl, .maskShift])
        case "reopen tab": try chord(kVK_ANSI_T, [.maskCommand, .maskShift])
        case "screenshot":
            guard AX.canSee else { AX.askToSee(); throw Failure(Eyes.off) }
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd 'at' h.mm.ss a"; let u = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0].appendingPathComponent("Screenshot \(f.string(from: Date())).png")
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", u.path]; try p.run(); p.waitUntilExit()
            guard FileManager.default.fileExists(atPath: u.path) else { throw Failure("The screenshot didn't work.") }; return "On your desktop"
        case "lock": try chord(kVK_ANSI_Q, [.maskCommand, .maskControl])
        case "brighter": try glow(0.18)
        case "dimmer": try glow(-0.18)
        case "scroll":
            guard AX.trusted(prompt: true) else { throw AX.needAccess }
            let by = CGFloat((a["by"] as? NSNumber)?.doubleValue ?? 640), f = AX.windowFrame(front) ?? CGDisplayBounds(CGMainDisplayID())
            AX.wheel(CGPoint(x: f.midX, y: f.midY), right: 0, down: a["dir"] as? String == "up" ? -by : by)
        case "top": try chord(kVK_UpArrow, .maskCommand)
        case "bottom": try chord(kVK_DownArrow, .maskCommand)
        case "zoom in": try chord(kVK_ANSI_Equal, .maskCommand)
        case "zoom out": try chord(kVK_ANSI_Minus, .maskCommand)
        case "copy": try chord(kVK_ANSI_C, .maskCommand); return "Copied"
        case "paste": try chord(kVK_ANSI_V, .maskCommand)
        case "undo": try chord(kVK_ANSI_Z, .maskCommand)
        case "redo": try chord(kVK_ANSI_Z, [.maskCommand, .maskShift])
        case "select all": try chord(kVK_ANSI_A, .maskCommand)
        case "save": try chord(kVK_ANSI_S, .maskCommand)
        case "escape": try chord(kVK_Escape)
        case "space": try chord(kVK_Space)
        case "tab": try chord(kVK_Tab)
        case "up arrow": try chord(kVK_UpArrow)
        case "down arrow": try chord(kVK_DownArrow)
        case "left arrow": try chord(kVK_LeftArrow)
        case "right arrow": try chord(kVK_RightArrow)
        case "page up": try chord(kVK_PageUp)
        case "page down": try chord(kVK_PageDown)
        case "dark mode", "light mode":
            typealias Set = @convention(c) (Bool) -> Void; typealias Get = @convention(c) () -> Bool
            guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY), let s = dlsym(h, "SLSSetAppearanceThemeLegacy"), let g = dlsym(h, "SLSGetAppearanceThemeLegacy") else { throw Failure("That switch isn't there on this Mac.") }
            let dark = what == "dark mode"; unsafeBitCast(s, to: Set.self)(dark); guard unsafeBitCast(g, to: Get.self)() == dark else { throw Failure("The Mac didn't switch.") }
        case "folder":
            guard let d = folders[name], let u = FileManager.default.urls(for: d, in: name == "applications" ? .localDomainMask : .userDomainMask).first else { throw Failure("No such folder.") }; NSWorkspace.shared.open(u)
        case "settings": guard let p = panes[name], let u = URL(string: "x-apple.systempreferences:com.apple." + p) else { throw Failure("No such settings.") }; NSWorkspace.shared.open(u)
        default: throw Failure("I don't know how to do that.")
        }
        return nil
    }
    static func word(_ a: [String: Any]) -> String {
        ["minimize": "Minimizing", "hide": "Hiding", "close window": "Closing", "quit": "Closing", "scroll": "Scrolling", "top": "Scrolling", "bottom": "Scrolling", "zoom in": "Zooming", "zoom out": "Zooming", "copy": "Copying", "paste": "Pasting", "undo": "Undoing", "redo": "Redoing", "select all": "Selecting", "save": "Saving", "lock": "Locking",
         "screenshot": "Taking it", "brighter": "Adjusting", "dimmer": "Adjusting", "dark mode": "Switching", "light mode": "Switching", "next tab": "Switching", "previous tab": "Switching"][a["action"] as? String ?? ""] ?? (["escape", "space", "tab"].contains(a["action"] as? String ?? "") || (a["action"] as? String ?? "").hasSuffix("arrow") ? "Pressing" : "Opening")
    }
}

/// What Claude made of a simple command, so the same words run right away the next time. Only for opening, searching and playing:
/// things that can be done twice without harm, and mean the same every time they are said.
enum Habits {
    private static let store = UserDefaults.standard, most = 150
    private static var stamp: String { Memory.facts.joined(separator: "\n") }
    /// The last one that ran from here, for when it turns out to be wrong.
    static var last: (key: String, at: Date)?
    static func key(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " .,!?"))
            .replacingOccurrences(of: "^(?:(?:hey|alice|ok|okay|so|now|and|also|then|please|just|can you|could you|would you|will you|i want you to|i need you to|go ahead and|let's)[ ,]+)+|(?: (?:please|for me|real quick|right now))+$", with: "", options: .regularExpression)
    }
    private static let shifty = "\\b(?:it|that|this|there|here|again|same|ones?|next|previous|first|second|third|last|others?|another|them|him|her|he|she|they|those|these|more|back|instead|too|today|tonight|tomorrow|yesterday|latest|newest|recent|new|random|something|anything|else|not|didn't|doesn't|don't|isn't|wasn't|won't|can't|my|our|your|his|their|we|you|up youtube)\\b|^(?:what|who|why|how|when|where|which|is|are|do|does|did|was|were|should|would|i|i'm|my|no|yes)\\b"
    private static var all: [String: String] { get { store.string(forKey: "habitsFrom2") == stamp ? store.dictionary(forKey: "habits2") as? [String: String] ?? [:] : [:] } set { store.set(newValue, forKey: "habits2"); store.set(stamp, forKey: "habitsFrom2") } }
    static func fits(_ said: String, _ tool: String, _ input: [String: Any]) -> Bool {
        let k = key(said), act = (input["action"] as? String ?? "").lowercased()
        guard (2...12).contains(k.split(separator: " ").count), Live.verbs.contains(k.components(separatedBy: " ")[0]) || k.hasPrefix("put "), k.range(of: shifty, options: .regularExpression) == nil, !Memory.isSecret(k) else { return false }
        return tool == "open_app" || tool == "chrome" && act == "open" || tool == "site" && ["open", "search", "play", "likes"].contains(act) && input["text"] == nil && input["index"] == nil
    }
    static func learn(_ said: String, _ tool: String, _ input: [String: Any]) {
        guard fits(said, tool, input), let d = try? JSONSerialization.data(withJSONObject: ["tool": tool, "input": input]) else { return }
        var a = all; while a.count >= most, let k = a.keys.randomElement() { a[k] = nil }
        a[key(said)] = String(decoding: d, as: UTF8.self); all = a
    }
    static func find(_ said: String) -> Fast.Call? {
        guard let j = all[key(said)], let o = (try? JSONSerialization.jsonObject(with: Data(j.utf8))) as? [String: Any], let t = o["tool"] as? String, let i = o["input"] as? [String: Any], fits(said, t, i) else { return nil }
        return (t, i)
    }
    static func ran(_ said: String) { last = (key(said), Date()) }
    /// "No, not that" right after one ran: it is forgotten, and Claude gets the next try.
    static func doubt(_ said: String) {
        guard key(said).range(of: "^(?:no|nope|not that|wrong|that's not|that's wrong|i meant|i mean|i said|not what)\\b", options: .regularExpression) != nil else { return }
        Names.doubt()
        guard let l = last, Date().timeIntervalSince(l.at) < 25 else { return }
        var a = all; a[l.key] = nil; all = a; last = nil
    }
}
