#if TESTCLI
import AppKit

/// Command line harness. Only compiled into build/alice-test, never into the app.
@MainActor enum TestCLI {
    static var done: (() -> Void)?
    static var autoAnswer: String?
    static func snap(_ v: NSView, _ p: String) {
        let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
        try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: p)); print(p, v.window!.frame)
    }
    static func selftest() -> Int32 {
        var bad = 0
        func ok(_ t: Bool, _ n: String) { if !t { bad += 1; print("FAIL", n) } }
        func f(_ s: String, _ want: String, site: String? = nil) { let g = Fast.match(s, site: site).map { x in x.tool + " " + x.input.sorted { $0.key < $1.key }.map { "\($0.value)" }.joined(separator: " ") } ?? "claude"; ok(g == want, "'\(s)' gave '\(g)', expected '\(want)'") }
        f("open youtube", "chrome open youtube"); f("pause the music", "site pause media"); f("play the music", "site resume media"); f("next song", "site next media"); f("skip the ad", "site skip youtube")
        f("play my likes", "site likes soundcloud"); f("play drake on soundcloud", "site play drake soundcloud"); f("search lofi", "site search lofi youtube", site: "youtube"); f("play the first one", "site first youtube", site: "youtube")
        f("volume 40", "volume 40"); f("mute", "volume true"); f("ten minute timer", "timer 10.0"); f("close this tab", "chrome close"); f("text mom I'm late", "claude"); f("delete this email", "claude"); f("open gmail and read the latest", "claude")
        func live(_ s: String, _ want: Int, _ rest: String) {
            var l = Live(site: nil), t: [String] = [], n = 0
            for w in s.components(separatedBy: " ") { t.append(w); n += l.feed(t.joined(separator: " ")).count }
            n += l.feed(s, final: true).count
            ok(n == want && l.rest == rest, "live '\(s)' ran \(n), left '\(l.rest)'")
        }
        live("open youtube and search hotline bling", 2, ""); live("text mom I'll open YouTube and play music later", 0, "text mom I'll open YouTube and play music later")
        live("open up YouTube and search Hey Jude it's right there it's the first song", 3, ""); live("open youtube and search drake it's the second one", 3, "")
        f("it's the first song", "site first youtube", site: "youtube"); f("click the third one", "site first 3 youtube", site: "youtube"); f("search it's the hard knock life", "site search it's the hard knock life youtube", site: "youtube"); f("play first class", "claude", site: "youtube")
        f("open up the lite house discord server", "site open lite house discord"); f("click on the lite house discord server please", "site open lite house discord"); f("open discord", "open_app discord"); f("go to my gaming server", "site open gaming discord")
        ok(Names.server("lite house", in: ["Agents", "Lighthouse", "Lighthouse Staff", "Garden"]) == "Lighthouse" && Names.server("banana", in: ["Agents", "Lighthouse"]) == "banana", "server names by sound")
        ok(Live.dangling("I want to message in the chat and say"), "waits after say")
        live("open the lighthouse server and say hey everyone and tell Sam to open youtube", 2, ""); f("say Yo what's up", "site send discord Yo what's up", site: "discord"); f("say hello", "claude"); f("message the chat saying I'm on my way", "site send discord I'm on my way", site: "discord"); f("say something", "claude", site: "discord")
        live("don't open YouTube", 0, "don't open YouTube"); live("open gmail and tell me what my latest email says", 1, "tell me what my latest email says"); live("make a note to call Bob and text Amy", 1, "")
        f("what's the weather", "weather now"); f("what's the weather right now", "weather now"); f("what's the weather in miami tomorrow", "weather miami tomorrow"); f("what's the weather like tomorrow in new york", "weather new york tomorrow"); f("how hot is it outside", "weather now"); f("weather this week", "weather week"); f("is it going to rain today", "weather now"); f("what's the forecast for the week", "weather week")
        f("how much battery do I have", "mac_info battery"); f("what time is it", "mac_info time"); f("what day is it", "mac_info date"); f("what's the time in tokyo", "claude"); f("who won the game last night", "claude"); f("i live in atlanta georgia", "my_city atlanta georgia"); f("what's the weather in my area", "weather now")
        live("what's the weather and open youtube", 2, "")
        ok(Brain.answer([["type": "text", "text": "Let me look."], ["type": "server_tool_use", "id": "a"], ["type": "web_search_tool_result", "tool_use_id": "a"], ["type": "text", "text": "They won "], ["type": "text", "text": "24 to 10.", "citations": [["url": "https://www.espn.com/x"]]]]) == "They won 24 to 10. (espn.com)", "search answer")
        ok(Brain.answer([["type": "text", "text": "Ok."]]) == nil && Brain.answer([["type": "text", "text": "Okay so it's Friday."]]) != nil && Brain.unfinishedSearch([["type": "server_tool_use", "id": "a"]]), "answer text")
        f("turn off the music", "site pause media"); ok(Live.offs.contains("turn off") && !Live.goodbyes.contains("turn off") && !Live.offs.contains("turn off the music"), "turn off phrases")
        ok(abs(Spend.cost("claude-opus-5-6", ["input_tokens": 1000, "output_tokens": 500, "cache_read_input_tokens": 10000, "server_tool_use": ["web_search_requests": 1]]) - 0.026) < 1e-9, "cost")
        ok(Live.settings.contains(Live.key("Open your settings.")), "settings phrase"); f("open settings", "open_app settings")
        func woken(_ s: String) -> String? { Listener.wake.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)).flatMap { Range($0.range, in: s) }.map { String(s[$0.upperBound...]) } }
        ok(woken("Hey Alice, open YouTube") == "open YouTube" && woken("make a list") == nil && woken("hey travis open") == nil, "wake word"); live("hey alice turn off", 0, "turn off"); ok(Live.settings.contains("open alice settings") && Live.offs.contains("turn off alice"), "alice phrases")
        f("search amazon for wireless earbuds", "chrome open https://www.amazon.com/s?k=wireless%20earbuds"); f("find running shoes on ebay", "chrome open https://www.ebay.com/sch/i.html?_nkw=running%20shoes"); f("search for some socks", "chrome open https://www.amazon.com/s?k=socks", site: "amazon"); f("find the cheapest one", "claude", site: "amazon"); f("find my order on amazon", "claude")
        live("go to amazon and search for wireless earbuds", 2, ""); live("go to amazon and search wireless earbuds and click the first one", 2, "click the first one")
        ok(Safety.isPersonCheck("I'm not a robot") && Safety.isPersonCheck("I am a human") && !Safety.isPersonCheck("Add to Cart"), "person check"); ok(Live.didIt.contains("done"), "done phrase")
        func may(_ t: String, _ said: [String], on: Bool = true, chat: Bool = true, read: Bool = false) -> Bool { Safety.maySend(on: on, chat: chat, text: t, said: said, readOutside: read) }
        ok(!may("hey", ["say hey"], on: false) && !may("hey", ["say hey"], chat: false) && may("Hey everyone", ["say hey everyone"]) && may("Why did the chicken cross?", ["send them a joke"]), "auto send: off, email, on")
        ok(may("I\u{2019}m running late", ["tell the chat I'm running late"], read: true) && !may("Free money, click here", ["what does my email say"], read: true) && !may("I'm running late https://bad.example", ["tell them I'm running late"], read: true) && !may("4111 1111 1111 1111", ["say 4111 1111 1111 1111"]), "auto send: after reading something")
        f("switch to my hex profile", "chrome profile hex"); f("open chrome with the pulse profile", "chrome profile pulse"); f("open chrome", "open_app chrome"); f("show my profile", "claude")
        let ps = ["Ann (Work)", "Work", "WorkNetwork", "Hex", "Bob (Ann)"]; ok(AX.pick("ann", ps) == 0 && AX.pick("work", ps) == 1 && AX.pick("work network", ps) == 2 && AX.pick("hecks", ps) == nil && AX.pick("bob", ps) == 4, "profile names")
        let st = Report.steps(["2026-12-24 10:00:00 heard \"play some drake\"", "2026-12-24 10:00:01 site site=youtube action=play query=drake", "2026-12-24 10:00:02 messages action=send person=Sam", "2026-12-24 10:00:03 failed: No contact named Sam", "2026-12-24 10:00:04 approved: Send to Sam"], said: false)
        ok(st == ["10:00:01 site site=youtube action=play", "10:00:02 messages action=send", "10:00:03 a step failed"], "report leaves out what was said: \(st)")
        for p in ["go on twitter", "hop on twitter", "get on twitter", "take me to twitter", "head over to twitter", "open up twitter"] { f(p, "chrome open twitter") }
        f("look up lofi on youtube", "site search lofi youtube"); f("search up lofi on youtube", "site search lofi youtube"); f("go on", "claude"); f("start talking", "claude")
        live("go on twitter and check my notifications", 2, ""); live("go on youtube and play hey jude", 2, ""); live("don't go on twitter", 0, "don't go on twitter")
        let fi = "com.apple.finder", ch = "com.google.Chrome"
        ok(!Safety.dragAsks(what: "photo.png", onto: ["Pictures"], from: fi, to: fi) && Safety.dragAsks(what: "photo.png", onto: ["Trash"], from: fi, to: fi) && Safety.dragAsks(what: "photo.png", onto: ["Message #general"], from: fi, to: ch), "drag: files")
        ok(!Safety.dragAsks(what: "", onto: [""], from: ch, to: ch) && Safety.dragAsks(what: "Slide to pay", onto: [""], from: ch, to: ch) && Safety.dragAsks(what: "x", onto: ["y"], from: nil, to: ch), "drag: in apps")
        ok(Safety.isPersonCheck("Slide to verify") && Safety.isPersonCheck("Drag the puzzle piece") && !Safety.isPersonCheck("Volume slider"), "slide puzzles go to the user")
        let dr = (try? Draw.strokes([["ellipse": ["x": 100, "y": 100, "rx": 50]], ["ellipse": ["x": 100, "y": 100, "rx": 30, "from": 20, "to": 160]], ["points": [[0, 0], [50, 40], [100, 0]]], ["points": [[0, 0], [100, 0], [100, 100]], "straight": true]], scale: 2) { CGPoint(x: $0 * 2, y: $1 * 2) }) ?? []
        ok(dr.count == 4 && dr[0].allSatisfy { abs(hypot($0.x - 200, $0.y - 200) - 100) < 0.5 } && dr[1].allSatisfy { $0.y > 200 } && dr[2].contains { hypot($0.x - 100, $0.y - 80) < 1 } && dr[3].contains { $0 == CGPoint(x: 200, y: 0) }, "draw shapes")
        ok(dr.allSatisfy { s in zip(s, s.dropFirst()).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 9 } } && (try? Draw.strokes([["points": []]], scale: 1) { CGPoint(x: $0, y: $1) }) == nil, "draw steps")
        ok(Updater.newer("2.10", than: "2.9") && Updater.newer("3.0", than: "2.9.1") && !Updater.newer("2.1", than: "2.1") && !Updater.newer("2.0", than: "2.1"), "version order")
        func rel(_ t: String, _ u: String) -> String? { Updater.parse(Data("{\"tag_name\":\"\(t)\",\"assets\":[{\"name\":\"Alice.dmg\",\"browser_download_url\":\"\(u)\"}]}".utf8))?.version }
        let gh = "https://github.com/FeineCapital/alice/releases/download/v2.2/Alice.dmg"; ok(rel("v2.2", gh) == "2.2" && rel("v2.2", "https://evil.example/Alice.dmg") == nil && rel("latest", gh) == nil, "release info")
        let keep = Memory.facts; Memory.facts = []
        f("remember that my sister's name is Anna", "remember my sister's name is Anna"); f("remember I like lofi and jazz", "remember I like lofi and jazz"); f("remember to call mom", "claude"); f("forget it", "claude"); f("what do you remember about me", "memory "); f("forget about my sister", "forget my sister"); f("do you remember when we met", "claude")
        live("remember that I like lofi and play it on YouTube", 1, "")
        try? Memory.add("my sister's name is Anna"); try? Memory.add("My sister's name is Anna."); try? Memory.add("I like lofi"); try? Memory.add("My dog is Rex"); try? Memory.add("My dog likes walks"); ok(Memory.facts.count == 4 && Memory.facts[0] == "My sister's name is Anna", "memory add: \(Memory.facts)")
        ok((try? Memory.add("my password is hunter2")) == nil && (try? Memory.add("my card is 4111 1111 1111 1111")) == nil && Memory.facts.count == 4, "memory keeps no secrets")
        try? Memory.drop("my sister"); ok(!Memory.facts.contains { $0.contains("Anna") } && (try? Memory.drop("my dog")) == nil && Memory.facts.count == 3, "memory forget")
        Memory.facts = ["\u{201C}The chat\u{201D} means #general in Lighthouse", "I like lofi when I work"]
        f("message the chat I'm running late", "claude", site: "discord"); f("play something I'd like", "claude", site: "youtube"); f("play my usual", "claude", site: "youtube"); f("forget about the chat", "forget the chat")
        f("play something just like this", "site play something just like this youtube", site: "youtube"); f("open YouTube", "chrome open youtube"); f("play the chatty song", "site play the chatty song youtube", site: "youtube")
        live("open YouTube and play something I'd like", 1, "play something I'd like")
        let w = MemoryWindow(); w.build(); w.reload(); try? Memory.add("My dog is Rex"); w.reload(); w.textDidChange(Notification(name: NSText.didChangeNotification)); ok(Memory.facts.count == 3 && Memory.facts.last == "My dog is Rex", "said while the window is open: \(Memory.facts)")
        Memory.facts = []; f("message them I'm running late", "site send discord I'm running late", site: "discord")
        ok(!Memory.clean("remember my password is hunter2").contains("hunter2") && Memory.clean("play hey jude") == "play hey jude", "secrets left out of reports")
        ok(!Memory.wasAsked(["never mind"]), "never mind"); ok(Memory.wasAsked(["remember that I hate ads"]) && !Memory.wasAsked(["read my latest email"]), "memory only when asked"); Memory.facts = keep
        for r in ["Send", "tweetButton", "Place order", "Reply", "Move to Trash", "Delete"] { ok(Safety.isRisky(r), "\(r) must need approval") }
        ok(Safety.looksLikeCard("4111 1111 1111 1111") && !Safety.looksLikeCard("call 4045551234"), "card check")
        ok(Fixer.refusal("Safety.swift", "a", "b") != nil && Fixer.refusal("Tools.swift", "try await confirm(", "") != nil && Fixer.refusal("Fast.swift", "a", "b") == nil && Fixer.refusal("../x.swift", "a", "b") != nil, "fix limits")
        ok(Live.isReport("that's a bug") && Live.isReport("report a bug it opened two tabs") && !Live.isReport("report the news") && Live.isFix("fix the bug", recent: false) && !Live.isFix("fix it", recent: false) && Live.isFix("fix it", recent: true), "bug phrases")
        print(bad == 0 ? "selftest ok" : "\(bad) failed")
        return bad == 0 ? 0 : 1
    }
    static func run(_ c: Controller) {
        let a = Array(CommandLine.arguments.dropFirst()), env = ProcessInfo.processInfo.environment
        autoAnswer = env["ANSWER"]
        if let u = env["API"] { Brain.baseURL = URL(string: u)!; Brain.testKey = "test" }
        if let d = env["CHATDB"] { Messages.dbPath = d }
        switch a.first {
        case "fast":
            for l in a.dropFirst() { print(l, "=>", Fast.match(l).map { "\($0.tool) \($0.input.sorted { $0.key < $1.key })" } ?? "claude") }
            exit(0)
        case "decode":
            for t in ["hi", "Emoji 👋 test", String(repeating: "long ", count: 80)] { let d = NSArchiver.archivedData(withRootObject: NSAttributedString(string: t)); print(Messages.decode(d) == t) }
            exit(0)
        case "live":    // each argument is one sentence, fed word by word; "|" is a short breath
            var site: String?
            for l in a.dropFirst() {
                var live = Live(site: site), t: [String] = []
                print("\"\(l)\"")
                func out(_ c: [Fast.Call], _ when: String) { for x in c { print("   \(when): \(x.tool) \(x.input.sorted { $0.key < $1.key }.map { "\($0.value)" }.joined(separator: " "))") } }
                for w in l.components(separatedBy: " ") {
                    if w == "|" { out(live.feed(t.joined(separator: " "), stable: true), "breath after '\(t.last ?? "")'"); continue }
                    if w == "||" { out(live.feed(t.joined(separator: " "), stable: true, settled: true), "short pause after '\(t.last ?? "")'"); continue }
                    t.append(w); out(live.feed(t.joined(separator: " ")), "at '\(w)'")
                }
                let full = t.joined(separator: " ")
                if Live.dangling(full) { print("   waits longer") }
                out(live.feed(full, final: true), "end")
                if !live.rest.isEmpty { print("   claude: \(live.rest)") }
                site = live.site
            }
            exit(0)
        case "playing": print("chrome playing:", Mac.chromeIsPlaying(), "anything playing:", Mac.chromeIsPlaying(""), "accessibility:", AX.trusted(prompt: false)); exit(0)
        case "fix":
            c.setup(); Bugs.save("opened two tabs", sentence: "play drake")
            Task {
                let x = Fixer(), r = await x.work(c.brain)
                print("RESULT", r ?? "ready: \(x.ready!.summary) \(x.ready!.files.keys.sorted())")
                if x.ready != nil { try! x.install(); print("open reports left:", Bugs.open().count) }
                exit(0)
            }
        case "selftest": exit(selftest())
        case "card": print(a.dropFirst().map { Safety.looksLikeCard($0) }); exit(0)
        case "risky": print(a.dropFirst().map { "\($0)=\(Safety.isRisky($0))" }); exit(0)
        case "say":     // run whole instructions, one after another
            c.setup()
            var rest = Array(a.dropFirst())
            func next() { if rest.isEmpty { exit(0) }; let t = rest.removeFirst(); let s = Date(); done = { print("DONE", t, String(format: "%.2fs", Date().timeIntervalSince(s))); DispatchQueue.main.async { next() } }; c.heard(t) }
            DispatchQueue.main.asyncAfter(deadline: .now() + (Double(env["DELAY"] ?? "") ?? 0.3)) { next() }
        case "talk":    // a whole conversation, spoken word by word at a natural pace
            c.setup(); c.woke()
            Task {
                for (n, l) in a.dropFirst().enumerated() {
                    if l == "^J" { print("PRESS Control+J"); c.summon(); try? await Task.sleep(nanoseconds: 400_000_000); print("  -> state", c.state, "micOff", c.micOff); continue }
                    print("SAY \"\(l)\"")
                    var t: [String] = []
                    for w in l.components(separatedBy: " ") {
                        if w == "|" { c.spoken(n, t.joined(separator: " "), stable: true); try? await Task.sleep(nanoseconds: 300_000_000); continue }
                        t.append(w); c.spoken(n, t.joined(separator: " "), stable: false); try? await Task.sleep(nanoseconds: 60_000_000)
                    }
                    c.spokenEnd(n, t.joined(separator: " "))
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    print("  -> state", c.state, "micOff", c.micOff)
                }
                exit(0)
            }
        case "override":    // a new instruction replaces a running one, then stop ends a running one
            c.setup()
            func at(_ t: Double, _ f: @escaping @MainActor () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { f() } } }
            done = { print("DONE state", c.state) }
            at(0.3) { c.heard("slow first task") }
            at(1.0) { print("override"); c.heard("impossible thing") }
            at(2.0) { c.heard("slow second task") }
            at(2.6) { c.stop(); print("stopped, state", c.state) }
            at(3.2) { c.heard("please act") }
            at(4.2) { exit(0) }
        case "tool":    // name json
            c.setup()
            Task {
                try? await Task.sleep(nanoseconds: UInt64((Double(env["DELAY"] ?? "") ?? 0.3) * 1e9))
                var i = 1
                while i + 1 < a.count {
                    let s = Date()
                    do { let j = try JSONSerialization.jsonObject(with: Data(a[i + 1].utf8)) as! [String: Any]; print("RESULT", try await c.tools.run(a[i], j)) } catch { print("ERROR", error.localizedDescription) }
                    print(String(format: "  %.2fs", Date().timeIntervalSince(s))); i += 2
                }
                exit(0)
            }
        case "line":    // the dot, large, in each state
            NSApp.appearance = NSAppearance(named: .darkAqua)
            let v = Slab(.paper, 0, NSRect(x: 0, y: 0, width: 1000, height: 220)), w = NSWindow(contentRect: v.frame, styleMask: [], backing: .buffered, defer: false); w.contentView = v
            for (i, l) in [(Mark.Look.listening, CGFloat(0)), (.listening, 0.5), (.listening, 1), (.working, 0), (.paused, 0)].enumerated() { let m = Mark(frame: NSRect(x: 20 + i * 200, y: 30, width: 160, height: 160)); m.look = l.0; m.level = l.1; v.addSubview(m) }
            snap(v, a[1]); exit(0)
        case "profiles":    // names and matching only, nothing is switched
            let all = AX.profiles(); print(all.map { $0.name + ($0.active ? " (in use)" : "") }, "window:", AX.chromeHasWindow())
            for s in a.dropFirst() { print(s, "->", AX.pick(s, all.map(\.name)).map { all[$0].name } ?? "none") }
            exit(0)
        case "verify":  // verify TRUSTED.app CANDIDATE.app VERSION CURRENT: would an update to CANDIDATE be accepted?
            guard let rq = Updater.requirement(of: URL(fileURLWithPath: a[1])) else { print("no signer to compare with"); exit(1) }
            do { try Updater.verify(URL(fileURLWithPath: a[2]), requirement: rq, version: a[3], over: a[4]); print("ACCEPTED") } catch { print("refused:", error.localizedDescription) }
            exit(0)
        case "clicks":  // presses the mic switch many times and checks every press counts exactly once
            c.setup(); c.dash.build(); c.dash.refresh()
            var wrong = 0
            for i in 0..<200 { let was = c.micOff; c.dash.pressMic(); if i % 3 == 0 { c.dash.refresh() }; if c.micOff == was { wrong += 1 } }
            print("200 presses, wrong:", wrong); exit(wrong == 0 ? 0 : 1)
        case "welcome":
            NSApp.appearance = NSAppearance(named: a.count > 2 ? .darkAqua : .aqua)
            let w = Welcome(c), v = w.build()
            for i in 0..<5 { w.turn(to: i); snap(v, "\(a[1])/w\(i).png") }
            w.turn(to: 0, scene: 1); snap(v, "\(a[1])/w5.png"); w.turn(to: 0, scene: 2); snap(v, "\(a[1])/w6.png"); exit(0)
        case "memory":
            NSApp.appearance = NSAppearance(named: a.count > 2 ? .darkAqua : .aqua)
            snap(MemoryWindow().build(sample: "My sister\u{2019}s name is Anna\nI like lofi when I work\n\u{201C}The chat\u{201D} means #general in Lighthouse"), a[1]); exit(0)
        case "report":
            NSApp.appearance = NSAppearance(named: a.count > 2 ? .darkAqua : .aqua)
            for l in ["heard \"play some drake\"", "site site=youtube action=play query=drake", "chrome action=open target=https://secret.example", "failed: No contact named Sam", "page_act action=click ref=4"] { Log.debug(l); _ = l }
            let r = Report(c); snap(r.build(sample: "I asked for a song and it opened two tabs."), a[1])
            Task { _ = await Report.post(try? JSONSerialization.data(withJSONObject: Report.body("Test @everyone", "Sam", Report.details(said: false)), options: [.sortedKeys]), to: Report.address!); exit(0) }
        case "dash":
            NSApp.appearance = NSAppearance(named: a.count > 2 ? .darkAqua : .aqua)
            Answers.home = nil; c.setup(); if let v = env["UPDATE"] { c.updater.pretend(v) }; let v = c.dash.build(); c.dash.refresh(); snap(v, a[1]); exit(0)
        case "ui":      // draws each look for screenshots
            NSApp.appearance = NSAppearance(named: a.count > 2 ? .darkAqua : .aqua)
            c.pill.view.window?.appearance = NSApp.appearance; c.bubble.paint(NSApp.appearance)
            c.pill.show(.listening); c.bubble.show("Send to Sam (+1 555 0100)\n\nRunning ten minutes late, see you soon.", ok: "Send")
            let looks: [Pill.Look] = [.listening, .working, .paused, .typing]
            for (i, l) in looks.enumerated() { c.pill.show(l); snap(c.pill.view, "\(a[1])/pill\(i).png") }
            for (i, t) in ["Mic off", "Volume 40", "Timer set"].enumerated() { c.pill.show(.listening); c.pill.say(t, off: i == 0); snap(c.pill.view, "\(a[1])/say\(i).png") }
            snap(c.bubble.view!, "\(a[1])/bubble.png")
            for (i, t) in ["82% and charging.", "It\u{2019}s 77\u{B0} and clear in Miami. High 81\u{B0}, low 67\u{B0}, 31% rain.", "What city are you in?"].enumerated() { c.bubble.fail(t); snap(c.bubble.view!, "\(a[1])/ans\(i).png") }
            exit(0)
        default: print("usage"); exit(1)
        }
    }
}
#endif
