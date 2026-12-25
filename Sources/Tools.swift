import AppKit

/// Runs tool calls from Claude or the fast matcher. Every send, post, delete or payment passes through confirm().
@MainActor
final class Tools {
    unowned let ui: Controller
    let pages = Pages(), ax = AX()
    private var timers: [DispatchSourceTimer] = []
    /// When text the user didn't say last came in: a page, an email, a chat or a window.
    private var readOutside = Date.distantPast
    /// One heads-up covers a whole batch, such as deleting ten things in a row.
    private var warned = Date.distantPast
    /// When the user last asked to be looked at. "How about now?" keeps working for a while.
    private var lookedAt = Date.distantPast
    init(_ c: Controller) { ui = c }

    private func off<T>(_ f: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { k in DispatchQueue.global(qos: .userInitiated).async { k.resume(with: Result { try f() }) } }
    }

    /// Shows the exact text and recipient. Returns nil when approved, otherwise what to tell Claude.
    private func confirm(_ verb: String, to: String, text: String, chat: Bool = false) async throws -> String? {
        // For a bare click the button's own name says what it does
        let act = verb == "Click" ? to.components(separatedBy: " in ")[0] : verb
        let go = Safety.go(on: ui.autoSend, label: act, place: to, text: text, chat: chat, said: ui.said)
        if go != .ask {
            try Task.checkCancellation()
            let kind = Status.gerund(act.lowercased().components(separatedBy: CharacterSet.letters.inverted).first ?? "") ?? "Doing"
            if case .after(let secs) = go, Date().timeIntervalSince(warned) > 45 {
                try await ui.headsUp("\(kind == "Doing" ? act : kind): \(to)", detail: text.isEmpty ? "Say stop to keep it." : text, secs: secs); warned = Date()
            } else if !text.isEmpty { ui.bubble.show("To \(to)\n\(text)", autoHide: 4) }
            Log.action("hands-free: \(verb) to \(to)")
            return nil
        }
        let head = verb.lowercased() == "send" ? "Send to \(to)" : "\(verb): \(to)"
        switch await ui.confirm(text.isEmpty ? head : "\(head)\n\n\(text)", ok: Safety.act(verb)) {
        case .approved: Log.action("approved: \(verb) to \(to)"); if verb == "Send" { ui.pill.say("Sending") }; return nil
        case .cancelled: Log.action("cancelled: \(verb) to \(to)"); if !Task.isCancelled { ui.pill.say("Cancelled") }; return "The user cancelled. Nothing was sent. Stop here."
        case .edit(let s): return "Not sent. The user said: \(s)"
        }
    }

    /// Photo Booth, right now. The camera is only used when the user asked for it.
    func lookAtUser() async throws -> [[String: Any]] {
        let d = try await ax.camera()
        lookedAt = Date(); readOutside = Date()
        return [["type": "text", "text": "Photo Booth right now. This is the user, live and mirrored:"], ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": d]]]
    }
    /// The picture that goes along with a question about the user or their screen. Nil when there is nothing to look at.
    func glance(for said: String) async throws -> [[String: Any]]? {
        switch Eyes.wanted(said) {
        case .me: Log.action("look at user"); return try await lookAtUser()
        case .screen:
            Log.action("look at screen"); let d = try await ax.screenshot(); readOutside = Date()
            return [["type": "text", "text": "The user's screen right now:"], ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": d]]]
        case nil: return nil
        }
    }

    /// What the screen looks like after a step, so Claude doesn't have to ask for it separately. Nil when the step didn't happen.
    func look(after name: String, _ did: Any) async -> [[String: Any]]? {
        guard let t = did as? String, ["Clicked.", "Drawn.", "Done."].contains(t) || t.hasPrefix("Dragged."), ["click_at", "drag", "draw", "app_act"].contains(name) else { return nil }
        await ax.settle()
        guard !Task.isCancelled else { return nil }
        let ax = ax
        if name == "app_act" {
            guard let r = try? await off({ try ax.read(nil, again: true) }) else { return nil }
            readOutside = Date()
            let front = NSWorkspace.shared.frontmostApplication, other = front != nil && front != ax.app && front != .current ? "\n(\(front?.localizedName ?? "Another app") is in front now.)" : ""
            return [["type": "text", "text": "\(t) Now:\n\(r)\(other)"]]
        }
        guard let d = try? await ax.screenshot() else { return nil }
        readOutside = Date()
        return [["type": "text", "text": "\(t) The screen now:"], ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": d]]]
    }

    /// `reads`: the caller wants to see what a page looks like after opening it.
    func run(_ name: String, _ a: [String: Any], reads: Bool = false) async throws -> Any {
        let s = { (k: String) in (a[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        let n = { (k: String) in (a[k] as? NSNumber)?.intValue }
        if name != "fail", ui.state == .working { ui.pill.now(Status.word(name, a)) }
        if name != "ask_user" && name != "fail" { Log.action("\(name) " + ["site", "action", "target", "query", "name", "person", "to", "url", "ref", "label", "onto", "level", "delta", "minutes"].compactMap { k in a[k].map { "\(k)=\($0)" } }.joined(separator: " ")) }
        defer {
            let quiet = name == "site" && ["send", "pause", "resume", "next", "previous", "play", "like", "likes", "skip", "fullscreen"].contains(s("action").lowercased())
            if ["page_read", "page_act", "app_read", "screenshot", "hand_over", "messages"].contains(name) && s("action") != "send" || name == "site" && !quiet && reads || name == "chrome" && reads { readOutside = Date() }
        }
        switch name {
        case "site" where s("site") == "x" && ["repost", "like", "bookmark", "unrepost", "unlike", "unbookmark"].contains(s("action").lowercased()):
            let what = s("action").lowercased()
            // Claude may only do this when the user asked. A page can't.
            if reads, !Safety.askedFor(what.hasPrefix("un") ? String(what.dropFirst(2)) : what, said: ui.said), let no = try await confirm(what.capitalized, to: "this post on X", text: "") { return no }
            let t = try await site("x", what, only(a, ["url"])) as? String ?? "Done"
            ui.pill.say(t); return t + "."
        case "site": return try await site(s("site"), s("action").lowercased(), only(a, ["query", "text", "url", "index", "to", "subject", "target", "server"]))
        case "chrome": return try await chrome(s("action"), s("target"), reads)
        case "hand_over": return try await handOver(s("what"))
        case "page_read":
            let full = ["full": a["full"] as? Bool ?? false], want = s("wait_for").components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            var r = try await ext("page.read", full)
            guard !want.isEmpty else { return r }
            // One long look instead of many short ones. Every extra look is another trip to Claude.
            let end = Date().addingTimeInterval(90)
            func there() -> Bool { let t = "\(r)"; return want.contains { t.localizedCaseInsensitiveContains($0) } }
            while !there(), Date() < end { try await Task.sleep(nanoseconds: 1_000_000_000); r = try await ext("page.read", full) }
            return there() ? r : "Waited 90 seconds and it still doesn't say that. The page now:\n\(r)"
        case "page_act": return try await ext("page.act", only(a, ["action", "ref", "text", "enter"]))
        case "open_app":
            guard let u = Mac.findApp(s("name")) else { throw Failure("No app named \(s("name")).") }
            try await Mac.open(u); if Bundle(url: u)?.bundleIdentifier == Mac.chromeID { try await readyChrome() }; return "Opened."
        case "quit_app":
            if s("name").lowercased() == "alice" { ui.turnOff(keepTask: true); return "The microphone is off." }
            try Mac.quit(s("name")); return "Quit."
        case "volume":
            if let m = a["mute"] as? Bool { try Mac.mute(m) }
            else if let l = n("level") { try Mac.setVolume(l) }
            else if let d = n("delta") { try Mac.setVolume((Mac.volume() ?? 50) + d) }
            let v = Mac.volume() ?? 0; ui.pill.say(a["mute"] as? Bool == true || v == 0 ? "Muted" : "Volume \(v)")
            return "Done."
        case "timer":
            guard let m = (a["minutes"] as? NSNumber)?.doubleValue, m > 0, m <= 1440 else { throw Failure("Timers can be up to 24 hours.") }
            timer(m * 60, s("label")); ui.pill.say("Timer set"); return "Timer started."
        case "mac_info": return try Answers.mac(s("what"))
        case "my_city":
            let p = try await Answers.place(s("city")); Answers.home = p
            return "Got it, you're in \(p.label)."
        case "weather":
            if !s("city").isEmpty { return try await Answers.weather(try await Answers.place(s("city")), day: s("day")) }
            if Answers.home == nil {
                guard let r = await ui.ask("What city are you in?"), !r.isEmpty else { return "The user didn't answer. Stop here." }
                let said = r.replacingOccurrences(of: "^(?:i'm in|i live in|i am in|it's|in) ", with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: CharacterSet(charactersIn: " .!?"))
                Answers.home = try await Answers.place(said)
            }
            return try await Answers.weather(Answers.home!, day: s("day"))
        case "note": try await Mac.note(s("text")); ui.pill.say("Note saved"); return "Saved."
        case "remember":
            if reads, !Memory.wasAsked(ui.said) { Log.action("not saved, nobody asked for it"); throw Failure("Not saved. Only save something when the user asks you to keep it.") }
            try Memory.add(s("fact")); ui.memory.reload(); ui.pill.say("Got it"); return "Saved."
        case "forget":
            if reads, ui.said.suffix(3).joined(separator: " ").range(of: "\\b(forget|remove|delete|erase|clear)\\b", options: [.regularExpression, .caseInsensitive]) == nil { throw Failure("Only take something out when the user asks.") }
            if s("about") == "everything" {
                guard !Memory.facts.isEmpty else { ui.pill.say("Nothing saved"); return "Nothing was saved." }
                if let no = try await confirm("Forget", to: "everything I remember about you", text: "") { return no }
                Memory.facts = []
            } else { try Memory.drop(s("about")) }
            ui.memory.reload(); ui.pill.say("Forgotten"); return "Forgotten."
        case "memory": ui.memory.show(); return "Opened."
        case "messages": return try await messages(s("action"), s("person"), s("text"))
        case "app_read":
            let ax = ax, app = s("app"); return try await off { try ax.read(app.isEmpty ? nil : app) }
        case "app_act" where s("action") == "drag":
            guard AX.trusted(prompt: true) else { throw AX.needAccess }
            let ax = ax, r = n("ref"), t = n("to")
            guard r != nil, t != nil else { throw Failure("ref and to are needed.") }
            let (p, q) = try await off { () -> (CGPoint, CGPoint) in ax.front(); usleep(150_000); return (try ax.center(r), try ax.center(t)) }
            return try await drag(p, q, what: "", onto: "")
        case "app_act": return try await appAct(s("action"), n("ref"), a["text"] as? String ?? "")
        case "look_at_user":
            guard ui.said.suffix(3).contains(where: { Eyes.wanted($0) == .me }) || Date().timeIntervalSince(lookedAt) < 240 else { throw Failure("Only look through the camera when the user asks you to look at them.") }
            return try await lookAtUser()
        case "screenshot":
            let d = try await ax.screenshot()
            return [["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": d]]]
        case "click_at":
            guard let x = n("x"), let y = n("y") else { throw Failure("x and y are needed.") }
            guard AX.trusted(prompt: true) else { throw AX.needAccess }
            let p = ax.point(x, y), real = AX.label(at: p)
            if Safety.isPersonCheck(real) || Safety.isPersonCheck(s("label")) { return try await handOver("Tick the box") }
            // Unlabelled targets can't be checked, so they always need a yes.
            if real.isEmpty || Safety.isRisky(real) || Safety.isRisky(s("label")) {
                if let no = try await confirm("Click", to: s("label") + (real.isEmpty || real == s("label") ? "" : " (\(real))"), text: "") { return no }
            }
            AX.mouseClick(p); return "Clicked."
        case "draw":
            guard let list = a["strokes"] as? [[String: Any]] else { throw Failure("strokes are needed.") }
            return try await draw(Draw.strokes(list, scale: 1 / ax.shotScale) { ax.point(Int($0.rounded()), Int($1.rounded())) }, what: s("label"))
        case "drag":
            guard let x = n("x"), let y = n("y"), let x2 = n("to_x"), let y2 = n("to_y") else { throw Failure("x, y, to_x and to_y are needed.") }
            return try await drag(ax.point(x, y), ax.point(x2, y2), what: s("label"), onto: s("onto"))
        case "ask_user":
            guard let r = await ui.ask(s("question")) else { return "The user didn't answer. Stop here." }
            return r
        case "fail": Log.action("failed: \(s("reason"))"); ui.bubble.fail(ui.caught(s("reason"), ui.sentence)); return "Shown."
        default: throw Failure("Unknown tool \(name).")
        }
    }

    // MARK: Chrome

    /// Claude's input is cut down to known fields, so it can never supply its own approval.
    private func only(_ a: [String: Any], _ keys: Set<String>) -> [String: Any] { a.filter { keys.contains($0.key) } }

    /// Runs a step inside a page and handles its requests for confirmation or a real key press.
    private func ext(_ cmd: String, _ args: [String: Any]) async throws -> Any {
        guard await pages.ready() else { throw Pages.off }
        var r = try await pages.call(cmd, args)
        var approved = false
        if let c = r["confirm"] as? [String: Any], let then = c["then"] as? [String: Any], let next = then["cmd"] as? String {
            let to = c["to"] as? String ?? "", text = c["text"] as? String ?? "", verb = c["verb"] as? String ?? "Send"
            // Nothing written goes out here, it can be undone, and they said it themselves
            if text.isEmpty, Safety.askedFor(verb, said: ui.said) { Log.action("asked for: \(verb)") }
            else if let no = try await confirm(c["verb"] as? String ?? "Send", to: to, text: text, chat: next == "discord.send") {
                // An unsent message shouldn't stay in the box
                if next == "discord.send" { _ = try? await pages.call("discord.clear", then["args"] as? [String: Any] ?? [:]) }
                return no
            }
            var na = then["args"] as? [String: Any] ?? [:]
            na["approved"] = ["to": to, "text": text]
            r = try await pages.call(next, na)
            approved = true
            if r["confirm"] != nil { throw Failure("It changed after you approved it, so nothing was sent.") }
        }
        if let h = r["human"] as? String { return try await person(h, tab: r["tab"]) }
        #if TESTCLI
        if let t = r["trusted"] { print("TRUSTED", t); r["trusted"] = nil }
        #endif
        if let t = r["trusted"] as? [String: Any] {
            guard AX.trusted(prompt: true) else { throw AX.needAccess }
            Mac.chromeFront(); try await Task.sleep(nanoseconds: 150_000_000)
            if let k = t["key"] as? String, k == "f" || (approved && k == "return") { try AX.key(k) }
            else if let x = t["x"] as? Double, let y = t["y"] as? Double { AX.mouseClick(CGPoint(x: x, y: y)) }
        }
        if r["front"] as? Bool == true { Mac.chromeFront() }
        if let l = r["servers"] as? [String], !l.isEmpty { Names.servers = l }
        return r["text"] as? String ?? "Done."
    }

    /// The site wants a real person. The user does that one step, and the task carries on by itself.
    private func person(_ what: String, tab: Any?) async throws -> Any {
        Mac.chromeFront()
        var last: [String: Any] = [:]
        let ok = await ui.handOver(what) { [pages] in
            var a: [String: Any] = [:]; if let tab { a["tab"] = tab }
            guard let r = try? await pages.call("page.view", a), r["human"] == nil, r["text"] != nil else { return false }
            last = r; return true
        }
        try Task.checkCancellation()
        guard ok else { return "The user didn't do it. Stop here." }
        if last.isEmpty { last = (try? await pages.call("page.view", [:])) ?? [:] }
        return "The user got past the site's check. Carry on with the task. The page now:\n" + (last["text"] as? String ?? "unknown, use page_read")
    }
    private func handOver(_ what: String) async throws -> Any {
        let short = what.isEmpty ? "Your turn" : String(what.prefix(28))
        guard await pages.ready(), let r = try? await pages.call("page.view", [:]) else {
            return await ui.handOver(short) { false } ? "The user did it. Carry on." : "The user didn't do it. Stop here."
        }
        if let h = r["human"] as? String { return try await person(h, tab: r["tab"]) }
        Mac.chromeFront()
        let before = (try? await pages.call("page.sign", [:]))?["text"] as? String
        let ok = await ui.handOver(short) { [pages] in ((try? await pages.call("page.sign", [:]))?["text"] as? String).map { $0 != before } ?? false }
        try Task.checkCancellation()
        guard ok else { return "The user didn't do it. Stop here." }
        let v = try await pages.call("page.view", [:])
        if let h = v["human"] as? String { return try await person(h, tab: v["tab"]) }
        return "The user did it. Carry on. The page now:\n" + (v["text"] as? String ?? "")
    }

    // MARK: Chrome profiles

    private var lastProfile: String? { get { UserDefaults.standard.string(forKey: "chromeProfile") } set { UserDefaults.standard.set(newValue, forKey: "chromeProfile") } }

    /// Makes sure Chrome shows a real window. After a fresh start it may be asking which profile to use: pick the last one, or ask once.
    private func readyChrome() async throws {
        #if !TESTCLI
        guard AX.trusted(prompt: false) else { return }
        if NSRunningApplication.runningApplications(withBundleIdentifier: Mac.chromeID).isEmpty {
            guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Mac.chromeID) else { throw Failure("Chrome isn't installed.") }
            try await Mac.open(u)
            for _ in 0..<30 { if try await off({ AX.chromeHasWindow() || !AX.profiles().isEmpty }) { break }; try await Task.sleep(nanoseconds: 150_000_000) }
            try await Task.sleep(nanoseconds: 500_000_000)      // a window from last time may still be coming
        }
        if try await off({ AX.chromeHasWindow() }) {     // the usual case: nothing to wait for
            Task { if let a = try? await off({ AX.profiles() }).first(where: \.active) { lastProfile = a.name } }
            return
        }
        let all = try await off { AX.profiles() }
        guard all.count > 1 else { return }
        if let l = lastProfile, let i = all.firstIndex(where: { $0.name == l }) { try await use(all[i]); return }
        guard let said = await ui.ask("Which Chrome profile?") else { throw Failure("No Chrome profile picked.") }
        guard let i = AX.pick(said, all.map(\.name)) else { throw Failure("No profile called \(said).") }
        try await use(all[i])
        #endif
    }
    private func use(_ p: AX.Profile) async throws {
        try await off { AX.press(p) }
        for _ in 0..<40 { try await Task.sleep(nanoseconds: 150_000_000); if try await off({ AX.profiles().contains { $0.active && $0.name == p.name } && AX.chromeHasWindow() }) { break } }
        lastProfile = p.name; Mac.chromeFront()
    }
    private func profile(_ said: String) async throws -> Any {
        guard AX.trusted(prompt: true) else { throw AX.needAccess }
        if NSRunningApplication.runningApplications(withBundleIdentifier: Mac.chromeID).isEmpty, let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Mac.chromeID) {
            try await Mac.open(u)
            for _ in 0..<30 { if try await off({ !AX.profiles().isEmpty }) { break }; try await Task.sleep(nanoseconds: 150_000_000) }
        }
        let all = try await off { AX.profiles() }
        guard let i = AX.pick(said, all.map(\.name)) else { throw Failure(all.isEmpty ? "I couldn't read Chrome's profiles." : "No profile called \(said). There's \(all.map(\.name).joined(separator: ", ")).") }
        try await use(all[i]); ui.pill.say(all[i].name); return "Now using the \(all[i].name) profile."
    }

    private func chrome(_ action: String, _ target: String, _ reads: Bool) async throws -> Any {
        if action == "profile" { return try await profile(target) }
        try await readyChrome()
        if action == "open" {
            guard let u = Mac.webURL(target), ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { throw Failure("That isn't a web address.") }
            let home = Mac.sites[target.lowercased()] != nil, stay = Mac.staysInTab(u)
            try await Mac.chromeOpen(u, reuse: home ? .switch : stay ? .here : .none)
            guard reads, await pages.ready(), let r = try? await pages.arrived(u) else { return "Opened." }
            try Task.checkCancellation()
            if let h = r["human"] as? String { return try await person(h, tab: r["tab"]) }
            return "Opened. The page now:\n" + (r["text"] as? String ?? "")
        }
        return try await Mac.chromeTab(action, ["x": "://x.com", "twitter": "://x.com", "gmail": "mail.google.com"][target.lowercased()] ?? target)
    }

    /// Looks a song up while the user is still finishing the sentence. Only reads YouTube's public search page; nothing opens or plays.
    private var ahead: [String: Task<String?, Never>] = [:]
    func headStart(_ c: Fast.Call) {
        guard c.tool == "site", c.input["site"] as? String == "youtube", c.input["action"] as? String == "play", let q = c.input["query"] as? String, q.count > 2 else { return }
        let u = Self.youtube(q); if ahead[u.absoluteString] != nil { return }
        if ahead.count > 4 { ahead = [:] }
        ahead[u.absoluteString] = Task { await self.fetch(u) }
    }
    private static func youtube(_ q: String) -> URL { URL(string: "https://www.youtube.com/results?search_query=" + (q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))! }
    private func page(_ u: URL) async -> String? {
        if let t = ahead.removeValue(forKey: u.absoluteString), let s = await t.value { return s }
        return await fetch(u)
    }
    private func fetch(_ u: URL) async -> String? {
        var r = URLRequest(url: u, timeoutInterval: 6)
        r.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        r.setValue("en-US", forHTTPHeaderField: "Accept-Language")
        do { return String(decoding: try await URLSession.shared.data(for: r).0, as: UTF8.self) } catch { Log.action("lookup failed: \(error.localizedDescription)"); return nil }
    }

    private func site(_ site: String, _ action: String, _ a: [String: Any]) async throws -> Any {
        try await readyChrome()
        if NSRunningApplication.runningApplications(withBundleIdentifier: Pages.app).isEmpty {
            try await Mac.chromeOpen(URL(string: Mac.sites[site] ?? "https://www.google.com")!)
            try await Task.sleep(nanoseconds: 1_200_000_000)
        }
        var a = a
        if site == "discord", let said = a["server"] as? String { a["server"] = Names.server(said) }
        let inside = await pages.ready()
        if inside, site == "discord" { return try await ext("site.discord.\(action)", a) }
        if site == "discord", let r = try await discordByKeyboard(action, a) { return r }
        if ["media", "youtube", "soundcloud"].contains(site), ["pause", "resume", "next", "previous"].contains(action) { return try Mac.mediaKey(action) }
        if site == "youtube", action == "fullscreen" {
            guard AX.trusted(prompt: true) else { throw AX.needAccess }
            try await Mac.chromeOpen(URL(string: "https://www.youtube.com/")!, reuse: .switch)
            try await Task.sleep(nanoseconds: 250_000_000)
            try AX.key("f"); return "Done."
        }
        let q = (a["query"] as? String ?? "").addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let url: String? = ["soundcloud.search": "https://soundcloud.com/search/sounds?q=\(q)", "soundcloud.play": "https://soundcloud.com/search/sounds?q=\(q)", "soundcloud.likes": "https://soundcloud.com/you/likes",
                            "youtube.search": "https://www.youtube.com/results?search_query=\(q)", "youtube.play": "https://www.youtube.com/results?search_query=\(q)", "x.notifications": "https://x.com/notifications",
                            "gmail.unread": "https://mail.google.com/mail/u/0/#search/is%3Aunread+in%3Ainbox", "gmail.latest": "https://mail.google.com/mail/u/0/#inbox", "gmail.search": "https://mail.google.com/mail/u/0/#search/\(q)"]["\(site).\(action)"]
        if site == "youtube", action == "search" { try await Mac.chromeOpen(URL(string: "https://www.youtube.com/results?search_query=\(q)")!, reuse: .any); return "Opened." }
        if inside, !(site == "youtube" && action == "play") { return try await ext("site.\(site).\(action)", a) }
        // YouTube plays a result by opening its page directly
        if site == "youtube", action == "play" && !q.isEmpty || action == "first" {
            var from = URL(string: "https://www.youtube.com/results?search_query=\(q)")
            if action == "first" {   // the search that is on screen
                let now = try await Mac.osa("tell application \"Google Chrome\" to get URL of active tab of front window", timeout: 5)
                guard now.hasPrefix("https://www.youtube.com/results") else { throw Failure("Search for something on YouTube first, then pick a result.") }
                from = URL(string: now)
            }
            let n = max(1, (a["index"] as? NSNumber)?.intValue ?? 1)
            if let from, let h = await page(from) {
                let re = try! NSRegularExpression(pattern: "\"videoRenderer\":\\{\"videoId\":\"([\\w-]{11})")
                let ids = re.matches(in: h, range: NSRange(h.startIndex..., in: h)).compactMap { Range($0.range(at: 1), in: h).map { String(h[$0]) } }
                if ids.count >= n, let v = URL(string: "https://www.youtube.com/watch?v=" + ids[n - 1]) {
                    try Task.checkCancellation(); try await Mac.chromeOpen(v, reuse: .any); return "Playing result \(n)."
                }
            }
            if action == "first" { throw Failure("I couldn't read the YouTube results.") }
        }
        if let url, let u = URL(string: url), ["search", "notifications", "unread", "latest"].contains(action) { try await Mac.chromeOpen(u, reuse: .any); return "Opened on screen. Its content can't be read here. Use app_read with the app Google Chrome." }
        if let url, let u = URL(string: url) { try await Mac.chromeOpen(u, reuse: .any); throw Pages.off }
        throw Pages.off
    }

    // MARK: Discord in Chrome by keyboard

    private func chromeTitle() async throws -> String { try await Mac.osa("tell application \"Google Chrome\" to get title of active tab of front window", timeout: 5) }

    /// Waits for a text field whose label starts with the given words. Nothing is typed anywhere else.
    private func field(_ label: String, _ secs: Double) async throws -> AX.Target? {
        let ax = ax, end = Date().addingTimeInterval(secs)
        repeat {
            let (t, front) = try await off { (try ax.target(nil), ax.isFront) }
            if front, t.label.lowercased().hasPrefix(label) { return t }
            try await Task.sleep(nanoseconds: 120_000_000)
        } while Date() < end
        return nil
    }

    private func discordByKeyboard(_ action: String, _ a: [String: Any]) async throws -> Any? {
        guard ["open", "send"].contains(action) else { return nil }
        guard AX.trusted(prompt: true) else { throw AX.needAccess }
        let ax = ax, s = { (k: String) in (a[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        try await Mac.chromeOpen(URL(string: "https://discord.com/channels/@me")!, reuse: .switch)
        for _ in 0..<60 { if try await chromeTitle().contains("Discord") { break }; try await Task.sleep(nanoseconds: 200_000_000) }
        try await off { try ax.use("Google Chrome"); ax.front() }

        if action == "open" {
            func jump(_ q: String, _ name: String) async throws {
                let was = try await chromeTitle()
                if try await field("quick switcher", 0) == nil { try AX.key("cmd+k") }
                guard try await field("quick switcher", 2.5) != nil else { throw Failure("I couldn't open Discord's search in Chrome.") }
                try AX.key("cmd+a"); AX.keys(q)
                try await Task.sleep(nanoseconds: 700_000_000)
                // Still in the search box, so Return can only open a result
                guard try await field("quick switcher", 0.3) != nil else { throw Failure("Discord's search closed by itself.") }
                try AX.key("return")
                for _ in 0..<15 {
                    try await Task.sleep(nanoseconds: 200_000_000)
                    let t = try await chromeTitle()
                    if t.lowercased().contains(name.lowercased()) || (t != was && Names.plain(t).count > 0 && Names.alike(t.components(separatedBy: "|").last ?? "", name) > 0.6) { return }
                }
                if try await field("quick switcher", 0) != nil { try AX.key("escape") }
                throw Failure("I couldn't find \(name) in Discord.")
            }
            if !s("server").isEmpty { try await jump("*" + s("server"), s("server")) }
            if !s("target").isEmpty { let t = s("target").replacingOccurrences(of: "#", with: "").replacingOccurrences(of: "@", with: ""); try await jump((s("server").isEmpty ? "" : "#") + t, t) }
            return "Opened: \(try await chromeTitle())"
        }

        let text = s("text")
        guard !text.isEmpty else { throw Failure("There's no text to send.") }
        if Safety.looksLikeCard(text) { throw Failure("I never type card numbers. Please enter it yourself.") }
        let title = try await chromeTitle()
        guard title.contains("Discord"), let box = try await field("message ", 2) else { throw Failure("Open a channel or DM first, so its message box is ready.") }
        try AX.key("cmd+a"); AX.keys(text)
        try await Task.sleep(nanoseconds: 350_000_000)
        let typed = try await off { ax.pendingText() }
        guard typed.contains(text.replacingOccurrences(of: "\n", with: " ").prefix(40)) else { throw Failure("I couldn't confirm the text went into the message box, so nothing was sent.") }
        if let no = try await confirm("Send", to: "\(box.label.dropFirst(8)) on Discord (\(title.components(separatedBy: "|").last?.trimmingCharacters(in: .whitespaces) ?? ""))", text: typed, chat: true) { return no }
        try await off { ax.front() }
        guard try await chromeTitle().hasSuffix(title.components(separatedBy: "|").last ?? title), let now = try await field("message ", 1.5), now.label == box.label, try await off({ ax.pendingText() }) == typed else { throw Failure("It changed after you approved it, so nothing was sent.") }
        try AX.key("return")
        return "Sent."
    }

    // MARK: native apps

    private func draw(_ strokes: [[CGPoint]], what: String) async throws -> Any {
        guard AX.trusted(prompt: true) else { throw AX.needAccess }
        let length = strokes.reduce(0) { $0 + $1.count }
        guard length <= 6000 else { throw Failure("That's too much to draw at once. Split it up.") }
        // Everything has to stay on one app's canvas, off its buttons
        let spots = strokes.flatMap { s in [s.first, s[s.count / 2], s.last].compactMap { $0 } }
        let (at, button) = try await off { (spots.map { AX.under($0) }, spots.contains { AX.isControl(at: $0) }) }
        if at.contains(where: { Safety.isPersonCheck($0.label) }) || Safety.isPersonCheck(what) { return try await handOver("Your turn") }
        guard let app = at.first?.app, at.allSatisfy({ $0.app == app }) else { throw Failure("Part of that is off the canvas. Take a new screenshot and keep every stroke inside it.") }
        if app.processIdentifier == NSRunningApplication.current.processIdentifier { throw Failure("Alice's own window is in the way there.") }
        if button { throw Failure("Part of that lands on a button. Keep every stroke on the canvas.") }
        if app.bundleIdentifier == Mac.chromeID, await pages.ready(), let r = try? await pages.call("page.view", [:]), let h = r["human"] as? String { return try await person(h, tab: r["tab"]) }
        // A signature is a promise, so that one is always asked about
        if Safety.isRisky(what) || what.range(of: "signature|initials|autograph", options: [.regularExpression, .caseInsensitive]) != nil {
            if let no = try await confirm("Draw", to: "\(what) in \(app.localizedName ?? "this app")", text: "") { return no }
            try await Task.sleep(nanoseconds: 300_000_000)
        }
        try Task.checkCancellation()
        let flag = Flag()
        ui.moving(Double(length) * 0.012 + Double(strokes.count) * 0.15 + 2); defer { ui.moving(0.6) }
        let ok = try await withTaskCancellationHandler { try await off { AX.mouseDraw(strokes) { flag.on } } } onCancel: { flag.on = true }
        try Task.checkCancellation()
        guard ok else { throw Failure("The drawing was stopped.") }
        return "Drawn."
    }

    /// Holds the mouse on one spot and lets go on another.
    private func drag(_ a: CGPoint, _ b: CGPoint, what: String, onto: String) async throws -> Any {
        guard AX.trusted(prompt: true) else { throw AX.needAccess }
        guard hypot(b.x - a.x, b.y - a.y) >= 8 else { throw Failure("That's too short to be a drag. Use a click.") }
        let (p, q) = try await off { (AX.under(a), AX.under(b)) }
        if [p.label, q.label, what, onto].contains(where: Safety.isPersonCheck) { return try await handOver("Slide it") }
        if p.app?.bundleIdentifier == Mac.chromeID, await pages.ready(), let r = try? await pages.call("page.view", [:]), let h = r["human"] as? String { return try await person(h, tab: r["tab"]) }
        let me = NSRunningApplication.current.processIdentifier
        func name(_ x: NSRunningApplication?) -> String? { x.map { $0.bundleIdentifier ?? "pid \($0.processIdentifier)" } }
        if p.app?.processIdentifier == me || q.app?.processIdentifier == me { throw Failure("Alice's own window is in the way there.") }
        if Safety.dragAsks(what: p.label + " " + what, onto: [q.label, onto], from: name(p.app), to: name(q.app)) {
            let thing = !p.label.isEmpty ? p.label : what.isEmpty ? "this" : what, place = !q.label.isEmpty ? q.label : onto.isEmpty ? "that spot" : onto
            let to = q.app?.localizedName ?? "", same = place.localizedCaseInsensitiveContains(to)
            if let no = try await confirm("Drag", to: "\(thing) to \(place)\(to.isEmpty || same ? "" : " in \(to)")", text: "") { return no }
            try await Task.sleep(nanoseconds: 300_000_000)      // the question fades out of the way first
            let (p2, q2) = try await off { (AX.under(a), AX.under(b)) }
            guard p2.label == p.label, q2.label == q.label, p2.app == p.app, q2.app == q.app else { throw Failure("It moved after you approved it, so nothing was dragged.") }
        }
        try Task.checkCancellation()
        let flag = Flag()
        ui.moving(2.5); defer { ui.moving(0.6) }
        let ok = try await withTaskCancellationHandler { try await off { AX.mouseDrag(a, b) { flag.on } } } onCancel: { flag.on = true }
        try Task.checkCancellation()
        guard ok else { throw Failure("The drag was stopped.") }
        return "Dragged. Look again if you need to be sure it landed."
    }

    private func appAct(_ action: String, _ ref: Int?, _ text: String) async throws -> Any {
        let ax = ax
        switch action {
        case "click":
            let t = try await off { try ax.target(ref) }
            if Safety.isPersonCheck(t.label) { return try await handOver("Tick the box") }
            if t.label.isEmpty || Safety.isRisky(t.label) {
                let (w, body) = try await off { (ax.windowTitle(), ax.pendingText()) }
                if let no = try await confirm("Click", to: "\(t.label.isEmpty ? "unlabeled button" : t.label) in \(w)", text: body) { return no }
                if try await off({ ax.pendingText() }) != body { throw Failure("It changed after you approved it, so nothing was clicked.") }
            }
            try await off { try ax.click(t) }
        case "type":
            try await off { try ax.type(text, into: ax.target(ref)) }
        case "key":
            let k = text.lowercased()
            if k == "return" || k == "enter" {
                let t = try await off { try ax.target(nil) }
                if !AX.isSearch(t) {
                    let (w, body) = try await off { (ax.windowTitle(), ax.pendingText()) }
                    if let no = try await confirm("Send", to: w, text: body) { return no }
                    if try await off({ ax.pendingText() }) != body { throw Failure("The text changed after you approved it, so nothing was sent.") }
                }
            }
            try await off { ax.front(); try AX.key(k) }
        default: throw Failure("Unknown action.")
        }
        return "Done."
    }

    private func messages(_ action: String, _ who: String, _ text: String) async throws -> Any {
        switch action {
        case "read": return try await Messages.read(who.isEmpty ? nil : who)
        case "open":
            let p = try await Messages.resolve(who).person
            guard let h = p.handle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed), let u = URL(string: "imessage://\(h)") else { throw Failure("Can't open that.") }
            NSWorkspace.shared.open(u); return "Opened."
        case "send":
            guard !text.isEmpty else { throw Failure("There's no text to send.") }
            let r = try await Messages.resolve(who)
            let to = r.person.name == r.person.handle ? r.person.name : "\(r.person.name) (\(r.person.handle))"
            if let no = try await confirm("Send", to: to, text: text, chat: r.person.name.localizedCaseInsensitiveContains(who) || r.person.handle == who) { return no }
            try await Messages.send(r.person, chat: r.chat, text)
            return "Sent."
        default: throw Failure("Unknown action.")
        }
    }

    private func timer(_ secs: Double, _ label: String) {
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + secs, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in MainActor.assumeIsolated {
            for i in 0..<3 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 1.2) { NSSound(named: "Glass")?.play() } }
            self?.ui.bubble.show(label.isEmpty ? "Time's up" : "\(label): time's up.", autoHide: 15)
            self?.timers.removeAll { $0 === t }
        } }
        timers.append(t); t.resume()
    }
}

/// Set from one thread, read from another.
private final class Flag: @unchecked Sendable {
    private let lock = NSLock(); private var v = false
    var on: Bool { get { lock.lock(); defer { lock.unlock() }; return v } set { lock.lock(); v = newValue; lock.unlock() } }
}
