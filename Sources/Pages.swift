import AppKit

/// Reads and drives pages in Chrome through Chrome's own Apple Events, with nothing installed in the browser.
/// Needs one Chrome menu option: View > Developer > Allow JavaScript from Apple Events.
@MainActor
final class Pages {
    struct Tab { let win: String, id: String, url: String; var host: String { URL(string: url)?.host ?? "" } }
    static let off = Failure("To work inside pages I need one Chrome option: in Chrome's menu bar choose View, Developer, Allow JavaScript from Apple Events.")
    static var app: String {
        #if TESTCLI
        return ProcessInfo.processInfo.environment["CHROME_ID"] ?? Mac.chromeID
        #else
        return Mac.chromeID
        #endif
    }
    #if TESTCLI
    static let xHosts = ["x.com", "twitter.com", "127.0.0.1"]
    #else
    static let xHosts = ["x.com", "twitter.com"]
    #endif
    private(set) var on = false
    /// False when what a step leads to doesn't have to be read, because it was the last one and she is done.
    var wanted: (() async -> Bool)?
    /// The highest number a control has had, so that no two pages share one.
    private var top = 0
    private func counted(_ r: [String: Any]) { if let n = (r["top"] as? NSNumber)?.intValue { top = n > 2000 ? 0 : max(top, n) } }
    /// Tests are locked to one window of their own.
    private var front: String {
        #if TESTCLI
        if let w = ProcessInfo.processInfo.environment["TESTWIN"] { return "window id \(w)" }
        #endif
        return "front window"
    }
    private let code: String = ["page", "pagesites"].map { f in
        #if TESTCLI
        return (try? String(contentsOfFile: "page/\(f).js", encoding: .utf8)) ?? ""
        #else
        return (Bundle.main.url(forResource: f, withExtension: "js", subdirectory: "page")).flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        #endif
    }.joined(separator: "\n;\n")

    // MARK: AppleScript building blocks

    private func script(_ body: String, _ args: [String] = [], timeout: Double = 15) async throws -> String {
        do {
            return try await Mac.osa("""
            on run argv
            tell application id "\(Self.app)"
            \(body)
            end tell
            end run
            """, args, timeout: timeout)
        } catch let e as Failure where e.msg.localizedCaseInsensitiveContains("JavaScript through AppleScript is turned off") { on = false; throw Self.off }
    }
    /// Finds the tab again by its id each time, because tabs can move.
    private static let locate = """
    set t to missing value
    repeat with w in windows
      set ids to id of tabs of w
      repeat with i from 1 to count of ids
        if ((item i of ids) as text) is (item 1 of argv) then set t to tab i of w
      end repeat
    end repeat
    if t is missing value then error "That tab was closed."
    """

    /// True once Chrome allows it. Checked again each time while it is off, so turning it on works right away.
    func ready() async -> Bool {
        if on { return true }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Self.app).isEmpty else { return false }
        do { on = try await script("if (count of windows) is 0 then return \"\"\nreturn execute active tab of \(front) javascript \"'y'\"", timeout: 4) == "y" } catch { on = false }
        return on
    }

    func tabs() async throws -> [Tab] {
        try await script("""
        set out to ""
        repeat with w in windows
          set ids to id of tabs of w
          set us to URL of tabs of w
          set a to active tab index of w
          set out to out & (id of w) & tab & (item a of ids) & tab & (item a of us) & linefeed
          repeat with i from 1 to count of ids
            if i is not a then set out to out & (id of w) & tab & (item i of ids) & tab & (item i of us) & linefeed
          end repeat
        end repeat
        return out
        """.replacingOccurrences(of: " tab & ", with: " (ASCII character 9) & ")).components(separatedBy: "\n").compactMap { l in
            let p = l.components(separatedBy: "\t")
            #if TESTCLI
            if let w = ProcessInfo.processInfo.environment["TESTWIN"], p[0] != w { return nil }
            #endif
            return p.count == 3 ? Tab(win: p[0], id: p[1], url: p[2]) : nil
        }
    }
    /// The page in front: its name and address without anything after the question mark, and which other sites are open.
    func whereabouts() async -> (title: String, at: String, host: String, others: [String])? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Self.app).isEmpty else { return nil }
        async let name = try? script("if (count of windows) is 0 then return \"\"\nreturn title of active tab of \(front)", timeout: 3)
        guard let all = try? await tabs(), let t = all.first, let u = URL(string: t.url) else { return nil }
        var seen = Set([t.host]); let others = all.dropFirst().map(\.host).filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(8)
        return ((await name ?? "").trimmingCharacters(in: .whitespacesAndNewlines), (u.host ?? "") + u.path, t.host, Array(others))
    }
    /// What the page in front says right now, without waiting for anything. Its numbers work with page_act.
    func glance() async -> String? {
        guard on, let t = try? await active(), let r = try? await page(t, "read", [false, top], secs: 2) as? [String: Any] else { return nil }
        counted(r)
        return r["text"] as? String
    }
    private func active() async throws -> Tab { guard let t = try await tabs().first else { throw Failure("Chrome has no open window.") }; return t }
    private func find(_ hosts: [String]) async throws -> Tab? { try await tabs().first { hosts.contains($0.host) } }
    private func must(_ hosts: [String], _ name: String) async throws -> Tab { guard let t = try await find(hosts) else { throw Failure("\(name) isn't open.") }; return t }

    private func show(_ t: Tab) async throws {
        _ = try await script("""
        repeat with w in windows
          set ids to id of tabs of w
          repeat with i from 1 to count of ids
            if ((item i of ids) as text) is (item 1 of argv) then
              if active tab index of w is not i then set active tab index of w to i
              set index of w to 1
              return ""
            end if
          end repeat
        end repeat
        """, [t.id])
    }

    /// Opens a page in the site's own tab, or a new one, and waits until it can be read.
    private func visit(_ url: String, _ hosts: [String]?) async throws -> Tab {
        var t: Tab?
        if let hosts { t = try await find(hosts) }
        if t == nil {
            let r = try await script("if (count of windows) is 0 then make new window\ntell \(front)\nset x to make new tab with properties {URL:\"about:blank\"}\nreturn ((id of it) as text) & \" \" & ((id of x) as text)\nend tell").components(separatedBy: " ")
            guard r.count == 2 else { throw Failure("Chrome didn't open a tab.") }
            t = Tab(win: r[0], id: r[1], url: url)
        }
        try await show(t!)
        // The old page is marked, so a fresh page is one without the mark
        _ = try await script(Self.locate + """

        try
          execute t javascript "window.__aliceOld=1"
        end try
        set URL of t to (item 2 of argv)
        set misses to 0
        repeat 240 times
          delay 0.05
          try
            if (execute t javascript "(window.__aliceOld||location.href==='about:blank'||document.readyState==='loading')?'':'y'") is "y" then return ""
          on error
            set misses to misses + 1
            if misses > 30 then error "That tab was closed."
          end try
        end repeat
        """, [t!.id, url], timeout: 20)
        return Tab(win: t!.win, id: t!.id, url: url)
    }

    /// Calls a helper from page.js inside the page and waits for its answer.
    @discardableResult
    private func page(_ t: Tab, _ name: String, _ args: [Any] = [], secs: Double = 20) async throws -> Any? {
        let key = UUID().uuidString, a = String(decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self)
        let start = code + "\n;(()=>{const R=window.__jr=window.__jr||{};(async()=>{try{R['\(key)']=JSON.stringify({ok:(await __alice['\(name)'](...\(a)))??null})}catch(e){R['\(key)']=JSON.stringify({err:String(e&&e.message||e)})}})();return ''})()"
        let poll = "(()=>{const R=window.__jr;if(!R)return '{\"gone\":1}';const v=R['\(key)'];if(v)delete R['\(key)'];return v||''})()"
        let r = try await script(Self.locate + """

        execute t javascript (item 2 of argv)
        repeat \(Int(secs * 20)) times
          set r to execute t javascript (item 3 of argv)
          if r is not missing value and r is not "" then return r
          delay 0.05
        end repeat
        return ""
        """, [t.id, start, poll], timeout: secs + 5)
        guard !r.isEmpty, let j = (try? JSONSerialization.jsonObject(with: Data(r.utf8))) as? [String: Any] else { throw Failure("The page took too long.") }
        if j["gone"] != nil { return ["text": "Done, the page changed."] }
        if let e = j["err"] as? String { throw Failure(e) }
        return j["ok"] is NSNull ? nil : j["ok"]
    }
    private func dict(_ v: Any?) -> [String: Any] { v as? [String: Any] ?? [:] }

    /// The page once it has settled. A page that is still changing under us is simply looked at again.
    private func view(_ t: Tab, _ full: Bool, fresh: Bool = false) async throws -> [String: Any] {
        for _ in 0..<5 {
            try Task.checkCancellation()
            if let r = try? await page(t, "view", [full, top, fresh], secs: 9) as? [String: Any], r["view"] != nil || r["human"] != nil { counted(r); var r = r; r["tab"] = t.id; return r }
            try await Task.sleep(nanoseconds: 300_000_000)
        }
        throw Failure("The page didn't finish loading.")
    }
    /// Waits for a page that was just opened to be the one in front, then reads it.
    func arrived(_ u: URL) async throws -> [String: Any] {
        for _ in 0..<20 { if let t = try? await active(), t.host == u.host || t.host.hasSuffix("." + (u.host ?? "-")) { break }; try await Task.sleep(nanoseconds: 125_000_000) }
        let t = try await active()
        // In a tab that was used again, the page before this one can still be there for a moment
        _ = try? await script(Self.locate + """

        repeat 120 times
          try
            if (execute t javascript "(window.__aliceOld||location.href==='about:blank')?'':'y'") is "y" then return ""
          end try
          delay 0.05
        end repeat
        """, [t.id], timeout: 8)
        return try await view(t, false, fresh: true)
    }
    /// The pointer goes over the page while Claude thinks, so it can be seen that she is on it.
    private var strolling = false, drifting = false
    func stroll() {
        guard on, !drifting, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.app else { return }
        strolling = true; Task { if let t = try? await active(), strolling { _ = try? await page(t, "stroll", secs: 2) } }
    }
    /// A site she just opened: the pointer is already on its way to the search field.
    func begin() { if on { Task { if let t = try? await active() { _ = try? await page(t, "ready", secs: 2) } } } }
    /// "Stop": the page stands still.
    func halt() { strolling = false; if on { Task { if let t = try? await active() { _ = try? await page(t, "halt", secs: 2) } } } }
    func rest() {
        guard strolling else { return }
        strolling = false; Task { if let t = try? await active() { _ = try? await page(t, "rest", secs: 2) } }
    }

    // MARK: site actions

    private func play(_ t: Tab, _ r: Any?) async throws -> [String: Any] {
        guard let r = r as? [String: Any] else { throw Failure("Nothing to play was found.") }
        var out: [String: Any] = ["text": "Playing \(r["title"] as? String ?? "")", "front": true]
        // Playback sometimes needs a real click
        if r["playing"] as? Bool != true, let s = r["sel"] as? String { out["trusted"] = try await page(t, "whereSel", [s]) }
        return out
    }
    private func ctl(_ t: Tab, _ site: String, _ a: String) async throws -> [String: Any] {
        let r = dict(try await page(t, site, [a]))
        guard let c = r["click"] as? String else { return r }
        try await show(t)
        return ["front": true, "trusted": try await page(t, "whereSel", [c]) as Any]
    }
    /// The draft is on the page. The app shows it and asks; sending repeats the check.
    private func draft(_ t: Tab, _ name: String, _ send: String) async throws -> [String: Any] {
        var r = dict(try await page(t, name))
        if var c = r["confirm"] as? [String: Any] { c["then"] = ["cmd": send, "args": ["tab": t.id]]; r["confirm"] = c }
        r["front"] = true
        return r
    }
    private func read(_ t: Tab, _ name: String, _ args: [Any] = []) async throws -> [String: Any] { var r = dict(try await page(t, name, args)); r["front"] = true; return r }
    private func gmail(_ hash: String) async throws -> [String: Any] {
        let t: Tab
        if let g = try await tabs().first(where: { $0.host == Self.gm[0] && !$0.url.contains("view=cm") }) { t = g; try await show(t); try await page(t, "gmGo", [hash]) }
        else { t = try await visit("https://mail.google.com/mail/u/0/" + hash, nil) }
        return try await read(t, "gmList")
    }
    static let sc = ["soundcloud.com"], yt = ["www.youtube.com"], xx = xHosts, gm = ["mail.google.com"], dc = ["discord.com"]

    func call(_ cmd: String, _ a: [String: Any]) async throws -> [String: Any] {
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
        func need(_ k: String) throws -> String { guard let s = a[k] as? String, !s.isEmpty else { throw Failure("\(k) is needed.") }; return s }
        func tab() async throws -> Tab? { guard let id = a["tab"] as? String else { return nil }; guard let t = try await tabs().first(where: { $0.id == id }) else { throw Failure("That tab was closed.") }; return t }
        let n = (a["index"] as? NSNumber)?.intValue ?? 1, ok = a["approved"] ?? NSNull()

        switch cmd {
        case "page.read", "page.view":
            var t = try await tab(); if t == nil { t = try await active() }
            return try await view(t!, a["full"] as? Bool ?? false)
        case "page.sign": let t = try await active(); return ["text": t.url]
        case "page.act":
            var t = try await tab(); if t == nil { t = try await active() }
            var a = a
            // By name: found first, then pressed by its number, so a page that changes in between can't pass for a press
            if a["ref"] == nil, let name = a["name"] as? String, !name.isEmpty {
                for _ in 0..<4 {
                    do {
                        let f = try await page(t!, "has", [name, a["action"] as? String == "type", top])
                        if let n = f as? NSNumber { a["ref"] = n } else if f != nil { continue }
                        break
                    } catch is CancellationError { throw CancellationError() } catch { try await Task.sleep(nanoseconds: 300_000_000) }
                }
                if a["ref"] == nil {
                    let v = try await view(t!, false); if v["human"] != nil { return v }
                    return ["text": "Not done: nothing here is called \"\(name)\". The page now:\n" + (v["text"] as? String ?? "")]
                }
            }
            a["name"] = nil
            // A slow scroll for them to look at goes on after the job, so nothing else moves the page
            drifting = a["action"] as? String == "scroll" && (a["text"] as? String ?? "").lowercased().contains("slow"); if drifting { strolling = false }
            var r = dict(try await page(t!, "act", [a.filter { $0.key != "tab" }]))
            // Approval stays tied to this tab
            if var c = r["confirm"] as? [String: Any], var then = c["then"] as? [String: Any], var args = then["args"] as? [String: Any] { args["tab"] = t!.id; then["args"] = args; c["then"] = then; r["confirm"] = c }
            if r["human"] != nil { r["tab"] = t!.id; return r }
            // Anything that can change the page comes back with the new page, so nobody has to ask again
            if r["confirm"] != nil || (a["action"] as? String == "type" && a["enter"] as? Bool != true) { return r }
            if let w = wanted, await !w() { return ["text": "Done."] }
            try await Task.sleep(nanoseconds: 120_000_000)
            // Some sites open what was clicked in a new tab. That is where the work goes on.
            if a["action"] as? String == "click", a["tab"] == nil, let n = try? await active(), n.id != t!.id { t = n }
            var v = try await view(t!, false)
            if let s = v["text"] as? String { v["text"] = "Done. The page now:\n" + s }
            return v

        case "site.soundcloud.search": _ = try await visit("https://soundcloud.com/search/sounds?q=" + enc(try need("query")), Self.sc); return ["front": true]
        case "site.soundcloud.play": let t = try await visit("https://soundcloud.com/search/sounds?q=" + enc(try need("query")), Self.sc); return try await play(t, page(t, "scFirst"))
        case "site.soundcloud.likes": let t = try await visit("https://soundcloud.com/you/likes", Self.sc); return try await play(t, page(t, "scFirst"))
        case "site.soundcloud.first": let t = try await must(Self.sc, "SoundCloud"); try await show(t); return try await play(t, page(t, "scFirst", [n]))
        case "site.soundcloud.like": return try await ctl(must(Self.sc, "SoundCloud"), "sc", "like")

        case "site.youtube.first":
            let t = try await must(Self.yt, "YouTube")
            guard let u = try await page(t, "ytFirst", [n]) as? String else { throw Failure("No video found.") }
            let v = try await visit(u, Self.yt); return try await play(v, page(v, "ytStart"))
        case "site.youtube.skip": return try await ctl(must(Self.yt, "YouTube"), "yt", "next")

        case "site.x.notifications": return try await read(visit("https://x.com/notifications", Self.xx), "xRead", ["notifications"])
        case "site.x.replies": return try await read(visit("https://x.com/notifications/mentions", Self.xx), "xRead", ["replies"])
        case "site.x.post": return try await draft(visit("https://x.com/intent/post?text=" + enc(try need("text")), nil), "xSend", "x.send")
        case "site.x.repost", "site.x.like", "site.x.bookmark", "site.x.unrepost", "site.x.unlike", "site.x.unbookmark":
            let what = String(cmd.dropFirst(7)), url = a["url"] as? String ?? ""
            if url.range(of: "status/\\d+", options: .regularExpression) != nil { return try await dict(page(visit(url, Self.xx), "xAct", [what, url])) }
            // Only what is in front of the user, never a tab they can't see
            let t = try await active()
            guard Self.xx.contains(t.host) else { throw Failure("X isn't in front.") }
            return dict(try await page(t, "xAct", [what]))
        case "site.x.reply":
            var url = a["url"] as? String ?? ""; if url.isEmpty { url = try await active().url }
            guard let r = url.range(of: "status/\\d+", options: .regularExpression) else { throw Failure("Which post? Open it or pass its url.") }
            return try await draft(visit("https://x.com/intent/post?in_reply_to=\(url[r].dropFirst(7))&text=" + enc(try need("text")), nil), "xSend", "x.send")

        case "site.gmail.latest": return try await gmail("#inbox")
        case "site.gmail.unread": return try await gmail("#search/is%3Aunread+in%3Ainbox")
        case "site.gmail.search": return try await gmail("#search/" + enc(try need("query")))
        case "site.gmail.open": let t = try await must(Self.gm, "Gmail"); try await show(t); return try await read(t, "gmOpen", [n])
        case "site.gmail.compose":
            return try await draft(visit("https://mail.google.com/mail/?view=cm&fs=1&tf=1&to=\(enc(try need("to")))&su=\(enc(a["subject"] as? String ?? ""))&body=\(enc(try need("text")))", nil), "gmSend", "gmail.send")
        case "site.gmail.reply": let t = try await must(Self.gm, "Gmail"); try await show(t); try await page(t, "gmReply", [try need("text")]); return try await draft(t, "gmSend", "gmail.send")

        case "site.discord.open":
            let who = a["target"] as? String ?? "", server = a["server"] as? String ?? ""
            guard !who.isEmpty || !server.isEmpty else { throw Failure("Which server or person?") }
            var t = try await find(Self.dc); if t == nil { t = try await visit("https://discord.com/channels/@me", nil) }
            try await show(t!); return try await read(t!, "dcOpen", [who, server])
        case "site.discord.read": return dict(try await page(must(Self.dc, "Discord"), "dcRead"))
        case "site.discord.send": let t = try await must(Self.dc, "Discord"); try await show(t); try await page(t, "dcDraft", [try need("text")]); return try await draft(t, "dcSend", "discord.send")

        case "discord.clear": if let t = try await tab() { try await page(t, "dcClear") }; return [:]
        case "x.send", "gmail.send", "discord.send":
            guard let t = try await tab() else { throw Failure("The draft's tab is gone.") }
            return dict(try await page(t, ["x.send": "xSend", "gmail.send": "gmSend", "discord.send": "dcSend"][cmd]!, [ok]))
        default: throw Failure("\(cmd.replacingOccurrences(of: "site.", with: "")) isn't supported.")
        }
    }
}
