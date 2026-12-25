import AppKit

private final class Sheet: Slab { override var isFlipped: Bool { true } }

/// "Report a bug": shows exactly what will be sent, and sends it only when the user presses Send.
/// Where it goes is set when the app is built (REPORT_URL in local.env) and is not in the source.
@MainActor
final class Report: NSObject, NSWindowDelegate, NSTextViewDelegate {
    private unowned let c: Controller
    private var window: NSWindow?, send: Chip!, sending = false
    private let text = NSTextView(), name = NSTextField(), words = Toggle(), detail = NSTextView(), status = NSTextField(labelWithString: "")
    private static var lastSent = Date.distantPast
    private static let W: CGFloat = 480, margin: CGFloat = 24

    static var address: URL? {
        #if TESTCLI
        return URL(string: "https://example.invalid/report")
        #else
        return (Bundle.main.object(forInfoDictionaryKey: "AliceReports") as? String).flatMap { URL(string: $0) }
        #endif
    }

    init(_ c: Controller) { self.c = c; super.init() }

    func show(_ start: String = "") {
        guard Self.address != nil else { NSWorkspace.shared.open(URL(string: "https://github.com/FeineCapital/alice/issues/new")!); return }
        if window == nil { build() }
        text.string = start; words.set(false); status.stringValue = ""; sending = false
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil); window?.orderFrontRegardless(); window?.makeFirstResponder(text)
    }

    @discardableResult
    func build(sample: String? = nil) -> NSView {
        let v = Sheet(); v.kind = .paper
        let left = Self.margin, w = Self.W - Self.margin * 2
        var y: CGFloat = 10
        func label(_ f: NSTextField, _ font: NSFont, _ color: NSColor, _ r: NSRect) { f.font = font; f.textColor = color; f.frame = r; v.addSubview(f) }
        func area(_ t: NSTextView, _ r: NSRect, _ font: NSFont, _ color: NSColor, edit: Bool) {
            let box = Slab(edit ? .card : .well, 10, r); v.addSubview(box)
            let s = NSScrollView(frame: NSRect(x: 2, y: 2, width: r.width - 4, height: r.height - 4)); s.drawsBackground = false; s.hasVerticalScroller = true; s.autohidesScrollers = true; s.borderType = .noBorder
            t.frame = NSRect(x: 0, y: 0, width: r.width - 4, height: r.height - 4); t.isVerticallyResizable = true; t.autoresizingMask = [.width]; t.textContainer?.widthTracksTextView = true
            t.drawsBackground = false; t.font = font; t.textColor = color; t.insertionPointColor = Style.clay; t.isRichText = false; t.isEditable = edit; t.textContainerInset = NSSize(width: 8, height: 9)
            s.documentView = t; box.addSubview(s)
        }
        label(NSTextField(labelWithString: "Report a bug"), Style.serif(25, .medium), Style.ink, NSRect(x: left - 2, y: y, width: w, height: 32)); y += 36
        label(NSTextField(labelWithString: "What did you ask for, and what happened instead?"), Style.sans(13), Style.soft, NSRect(x: left - 2, y: y, width: w, height: 18)); y += 28
        text.delegate = self; text.setAccessibilityLabel("What went wrong")
        area(text, NSRect(x: left, y: y, width: w, height: 104), Style.sans(14), Style.ink, edit: true); y += 116

        name.isBordered = false; name.drawsBackground = false; name.focusRingType = .none; name.font = Style.sans(14); name.textColor = Style.ink; name.delegate = nil
        name.placeholderAttributedString = NSAttributedString(string: "Your name, if you want a reply", attributes: [.foregroundColor: Style.soft, .font: Style.sans(14)])
        let box = Slab(.card, 10, NSRect(x: left, y: y, width: w, height: 36)); name.frame = NSRect(x: 12, y: 9, width: w - 24, height: 18); box.addSubview(name); v.addSubview(box); y += 50
        name.target = self; name.action = #selector(changed)

        label(NSTextField(labelWithString: "Include what I said to Alice"), Style.sans(13), Style.ink, NSRect(x: left - 2, y: y + 5, width: 300, height: 18))
        words.target = self; words.action = #selector(changed); words.setAccessibilityLabel("Include what I said to Alice"); words.frame = NSRect(x: Self.W - Self.margin + Toggle.inset - Toggle.size.width, y: y, width: Toggle.size.width, height: Toggle.size.height); v.addSubview(words); y += 40

        label(NSTextField(labelWithString: "Also sent"), Style.sans(12), Style.soft, NSRect(x: left - 2, y: y, width: w, height: 16)); y += 22
        area(detail, NSRect(x: left, y: y, width: w, height: 116), .monospacedSystemFont(ofSize: 11, weight: .regular), Style.soft, edit: false); y += 132

        label(status, Style.sans(13), Style.soft, NSRect(x: left - 2, y: y + 8, width: w - 110, height: 18))
        send = Chip("Send", self, #selector(go)); send.filled = true; send.frame = NSRect(x: Self.W - Self.margin + Chip.inset - 90, y: y, width: 90, height: Chip.height); v.addSubview(send); y += Chip.height + 18

        v.frame = NSRect(x: 0, y: 0, width: Self.W, height: y)
        let win = NSWindow(contentRect: v.frame, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        win.title = "Report a bug"; win.titlebarAppearsTransparent = true; win.titleVisibility = .hidden; win.backgroundColor = Style.paper; win.isReleasedWhenClosed = false; win.delegate = self
        win.level = .floating; win.collectionBehavior = [.moveToActiveSpace]; win.contentView = v; win.center(); window = win
        if let sample { text.string = sample; refresh() }
        return v
    }

    func textDidChange(_ n: Notification) { refresh() }
    @objc private func changed() { words.set(words.state == .on); refresh() }
    private func refresh() {
        detail.string = Self.details(said: words.state == .on)
        let ready = !sending && !text.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        send.isEnabled = ready; send.alphaValue = ready ? 1 : 0.35
    }

    /// Version, the last problem, and the last few steps. Steps carry no searches, names or messages unless the user adds what they said.
    static func details(said: Bool) -> String {
        let i = Bundle.main.infoDictionary ?? [:], o = ProcessInfo.processInfo.operatingSystemVersion
        var out = ["Alice \(i["CFBundleShortVersionString"] as? String ?? "test"), macOS \(o.majorVersion).\(o.minorVersion).\(o.patchVersion)"]
        out.append("Steps: " + (steps(Log.recent, said: said).suffix(said ? 14 : 10).joined(separator: "\n") as String).replacingOccurrences(of: "\n", with: "\n  "))
        return out.joined(separator: "\n")
    }
    static func steps(_ lines: [String], said: Bool) -> [String] {
        let l = lines.compactMap { line -> String? in
            let p = line.split(separator: " ", maxSplits: 2).map(String.init)
            guard p.count == 3 else { return nil }
            if said { return p[1] + " " + p[2] }
            if p[2].hasPrefix("heard") || p[2].hasPrefix("live") || p[2].hasPrefix("debug") || p[2].hasPrefix("answer") { return nil }
            // Only the kind of step, never what it was about
            let known: Set<String> = ["site", "chrome", "page_read", "page_act", "open_app", "quit_app", "volume", "timer", "note", "messages", "app_read", "app_act", "screenshot", "click_at", "weather", "mac_info", "hand_over", "microphone", "stopped", "conversation", "paused,"]
            let w = p[2].split(separator: " ").map(String.init)
            guard let first = w.first else { return nil }
            if first == "failed:" || first == "error:" { return p[1] + " a step failed" }
            guard known.contains(first) else { return nil }
            return ([p[1], first] + w.dropFirst().filter { $0.hasPrefix("site=") || $0.hasPrefix("action=") }).joined(separator: " ")
        }
        return l.isEmpty ? ["none yet"] : l
    }

    static func body(_ what: String, _ who: String, _ details: String) -> [String: Any] {
        func cut(_ s: String, _ n: Int) -> String { s.count > n ? String(s.prefix(n - 1)) + "\u{2026}" : s }
        var fields: [[String: Any]] = []
        if !who.isEmpty { fields.append(["name": "From", "value": cut(who, 100)]) }
        fields.append(["name": "Details", "value": "```\n" + cut(details.replacingOccurrences(of: "```", with: "'''"), 980) + "\n```"])
        // Nothing in a report can ping anyone
        return ["username": "Alice bugs", "allowed_mentions": ["parse": [String]()], "embeds": [["title": "Bug report", "description": cut(what, 3000), "color": 0xD97757, "fields": fields]]]
    }

    @objc private func go() {
        let what = text.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !what.isEmpty, !sending, let url = Self.address else { return }
        guard Date().timeIntervalSince(Self.lastSent) > 20 else { status.stringValue = "Just sent one. Try again in a moment."; return }
        sending = true; status.stringValue = "Sending..."; refresh()
        let data = try? JSONSerialization.data(withJSONObject: Self.body(what, name.stringValue.trimmingCharacters(in: .whitespaces), detail.string))
        Task {
            let ok = await Self.post(data, to: url)
            sending = false
            if ok { Self.lastSent = Date(); Log.action("bug report sent"); window?.close(); c.pill.say("Report sent") } else { status.stringValue = "That didn't send. Check your internet."; refresh() }
        }
    }
    static func post(_ data: Data?, to url: URL) async -> Bool {
        #if TESTCLI
        print("WOULD POST", String(decoding: data ?? Data(), as: UTF8.self)); return true
        #else
        guard let data else { return false }
        var r = URLRequest(url: url, timeoutInterval: 15); r.httpMethod = "POST"; r.httpBody = data; r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let (_, resp) = try? await URLSession.shared.data(for: r), let code = (resp as? HTTPURLResponse)?.statusCode else { return false }
        return (200..<300).contains(code)
        #endif
    }
}
